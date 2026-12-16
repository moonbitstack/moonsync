// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Abstract concurrent memory operation for DPOR interleaving exploration.
pub(all) enum Op {
  Load(var_id~ : Int32, reg~ : Int32)
  Store(var_id~ : Int32, val~ : Int32)
  StoreReg(var_id~ : Int32, reg~ : Int32)
  AddReg(var_id~ : Int32, reg~ : Int32, delta~ : Int32)
  Cas(var_id~ : Int32, expected~ : Int32, desired~ : Int32, reg~ : Int32)
  Fence
}

///|
#derive(Eq, @debug.Debug)
pub struct LoomConfig {
  max_schedules : Int32
  tso_store_buffer : Bool
}

///|
pub let loom_config : LoomConfig = {
  max_schedules: 4096,
  tso_store_buffer: false,
}

///|
pub fn LoomConfig::new(
  max_schedules~ : Int32 = 4096,
  tso_store_buffer~ : Bool = false,
) -> LoomConfig {
  { max_schedules, tso_store_buffer, }
}

///|
/// Resolve `LoomConfig` against flat overrides via `@moonknob.Merge`.
#callsite(autofill(loc))
pub fn LoomConfig::resolve(
  config~ : LoomConfig = loom_config,
  max_schedules? : Int32,
  tso_store_buffer? : Bool,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[LoomConfig] = Ignore,
  loc~ : SourceLoc,
) -> LoomConfig {
  let merge = @moonknob.Merge::new(wins)
  let merged : LoomConfig = {
    max_schedules: merge.pick(
      "max_schedules",
      config.max_schedules,
      max_schedules,
    ),
    tso_store_buffer: merge.pick(
      "tso_store_buffer",
      config.tso_store_buffer,
      tso_store_buffer,
    ),
  }
  merge.settle(
    clash,
    config,
    merged,
    "LoomConfig::resolve: config and arguments",
    loc~,
  )
}

///|
pub(all) struct TraceStep {
  tid : Int32
  pc : Int32
  op_desc : String
}

///|
pub struct LoomReport {
  explored : Int32
  pruned : Int32
  passed : Bool
  counterexample : Array[TraceStep]?
}

///|
fn op_var(op : Op) -> Int32? {
  match op {
    Load(var_id~, ..) => Some(var_id)
    Store(var_id~, ..) => Some(var_id)
    StoreReg(var_id~, ..) => Some(var_id)
    AddReg(var_id~, ..) => Some(var_id)
    Cas(var_id~, ..) => Some(var_id)
    Fence => None
  }
}

///|
fn op_is_write(op : Op) -> Bool {
  match op {
    Store(..) | StoreReg(..) | Cas(..) => true
    _ => false
  }
}

///|
fn op_desc(op : Op) -> String {
  match op {
    Load(var_id~, reg~) =>
      "Load(v" + var_id.to_string() + "->r" + reg.to_string() + ")"
    Store(var_id~, val~) =>
      "Store(v" + var_id.to_string() + "=" + val.to_string() + ")"
    StoreReg(var_id~, reg~) =>
      "StoreReg(v" + var_id.to_string() + "=r" + reg.to_string() + ")"
    AddReg(var_id~, reg~, delta~) =>
      "AddReg(v" +
      var_id.to_string() +
      ",r" +
      reg.to_string() +
      "+" +
      delta.to_string() +
      ")"
    Cas(var_id~, expected~, desired~, ..) =>
      "Cas(v" +
      var_id.to_string() +
      ":" +
      expected.to_string() +
      "->" +
      desired.to_string() +
      ")"
    Fence => "Fence"
  }
}

///|
fn clone_map(m : Map[Int32, Int32]) -> Map[Int32, Int32] {
  let out : Map[Int32, Int32] = Map([])
  for e in m {
    out.set(e.0, e.1)
  }
  out
}

///|
fn clone_buffers(
  bufs : Array[Array[(Int32, Int32)]],
) -> Array[Array[(Int32, Int32)]] {
  let out : Array[Array[(Int32, Int32)]] = Array(capacity=bufs.length())
  for b in bufs {
    out.push(b.copy())
  }
  out
}

///|
fn read_visible(
  mem : Map[Int32, Int32],
  buf : Array[(Int32, Int32)],
  var_id : Int32,
) -> Int32 {
  let mut i = buf.length() - 1
  while i >= 0 {
    if buf[i].0 == var_id {
      return buf[i].1
    }
    i -= 1
  }
  mem.get(var_id).unwrap_or(0)
}

///|
fn flush_buffer(mem : Map[Int32, Int32], buf : Array[(Int32, Int32)]) -> Unit {
  for pair in buf {
    mem.set(pair.0, pair.1)
  }
  buf.clear()
}

///|
/// Explores thread interleavings with DPOR independence pruning and optional
/// TSO store-buffer modeling, returning the first failing counterexample trace.
pub fn explore(
  threads : Array[Array[Op]],
  check : (Map[Int32, Int32], Map[Int32, Int32]) -> Bool,
  config~ : LoomConfig = LoomConfig::new(),
) -> LoomReport {
  let mut explored = 0
  let mut pruned = 0
  let mut cex : Array[TraceStep]? = None
  let n_threads = threads.length()
  let init_pcs : Array[Int32] = Array::make(n_threads, 0)
  let init_bufs : Array[Array[(Int32, Int32)]] = Array(capacity=n_threads)
  for _ in 0..<n_threads {
    init_bufs.push([])
  }

  fn dfs(
    pcs : Array[Int32],
    mem : Map[Int32, Int32],
    regs : Map[Int32, Int32],
    bufs : Array[Array[(Int32, Int32)]],
    trace : Array[TraceStep],
    last_tid : Int32,
    last_op : Op?,
  ) -> Bool {
    if explored >= config.max_schedules {
      return true
    }
    let mut all_done = true
    for t in 0..<n_threads {
      if pcs[t] < threads[t].length() || !bufs[t].is_empty() {
        all_done = false
        break
      }
    }
    if all_done {
      explored += 1
      if !check(mem, regs) {
        cex = Some(trace.copy())
        return false
      }
      return true
    }

    // Option A: step a thread's next instruction
    for t in 0..<n_threads {
      let pc = pcs[t]
      if pc < threads[t].length() {
        let op = threads[t][pc]
        // DPOR independence prune: if previous step was by a higher tid on a
        // strictly disjoint variable (and neither is Fence / buffer drain), skip
        // symmetric reorder when no conflict exists.
        let can_prune = match last_op {
          Some(prev_op) =>
            if !config.tso_store_buffer && last_tid > t {
              match (op_var(prev_op), op_var(op)) {
                (Some(v1), Some(v2)) =>
                  v1 != v2 && !(op_is_write(prev_op) && op_is_write(op))
                _ => false
              }
            } else {
              false
            }
          None => false
        }
        if can_prune {
          pruned += 1
          continue
        }
        let next_pcs = pcs.copy()
        next_pcs[t] = pc + 1
        let next_mem = clone_map(mem)
        let next_regs = clone_map(regs)
        let next_bufs = clone_buffers(bufs)
        match op {
          Load(var_id~, reg~) =>
            next_regs.set(reg, read_visible(next_mem, next_bufs[t], var_id))
          Store(var_id~, val~) =>
            if config.tso_store_buffer {
              next_bufs[t].push((var_id, val))
            } else {
              next_mem.set(var_id, val)
            }
          StoreReg(var_id~, reg~) => {
            let val = next_regs.get(reg).unwrap_or(0)
            if config.tso_store_buffer {
              next_bufs[t].push((var_id, val))
            } else {
              next_mem.set(var_id, val)
            }
          }
          AddReg(var_id~, reg~, delta~) => {
            let _ = var_id
            let cur = next_regs.get(reg).unwrap_or(0)
            next_regs.set(reg, cur + delta)
          }
          Cas(var_id~, expected~, desired~, reg~) => {
            flush_buffer(next_mem, next_bufs[t])
            let cur = next_mem.get(var_id).unwrap_or(0)
            if cur == expected {
              next_mem.set(var_id, desired)
              next_regs.set(reg, 1)
            } else {
              next_regs.set(reg, 0)
            }
          }
          Fence => {
            @atomic.fence()
            flush_buffer(next_mem, next_bufs[t])
          }
        }
        trace.push({ tid: t, pc, op_desc: op_desc(op), })
        let ok = dfs(
          next_pcs,
          next_mem,
          next_regs,
          next_bufs,
          trace,
          t,
          Some(op),
        )
        let _ = trace.pop()
        if !ok {
          return false
        }
      }
      // Option B (TSO): drain head of thread's store buffer
      if config.tso_store_buffer && !bufs[t].is_empty() {
        let next_mem = clone_map(mem)
        let next_bufs = clone_buffers(bufs)
        let (vid, val) = next_bufs[t].remove(0)
        next_mem.set(vid, val)
        trace.push({
          tid: t,
          pc: pcs[t],
          op_desc: "TsoDrain(v" + vid.to_string() + "=" + val.to_string() + ")",
        })
        let ok = dfs(
          pcs.copy(),
          next_mem,
          clone_map(regs),
          next_bufs,
          trace,
          t,
          None,
        )
        let _ = trace.pop()
        if !ok {
          return false
        }
      }
    }
    true
  }

  let ok = dfs(init_pcs, Map([]), Map([]), init_bufs, [], -1, None)
  { explored, pruned, passed: ok, counterexample: cex, }
}

///|
/// Linearizability history operation record (`Porcupine` pattern).
pub(all) struct HistoryOp {
  call_t : Int64
  ret_t : Int64
  op_name : String
  arg : Int32
  res : Int32
}

///|
/// Verifies whether `history` admits at least one valid sequential execution
/// of `step(state, op_name, arg) -> (next_state, expected_res)` respecting
/// real-time happens-before order (`a.ret_t < b.call_t`).
pub fn[S] check_linearizable(
  init_state : S,
  history : ArrayView[HistoryOp],
  step : (S, String, Int32) -> (S, Int32),
) -> Bool {
  let n = history.length()
  let used : Array[Bool] = Array::make(n, false)

  fn search(state : S, done : Int32) -> Bool {
    if done == n {
      return true
    }
    for i in 0..<n {
      if used[i] {
        continue
      }
      let cand = history[i]
      // Cannot linearize `cand` if an unlinearized op finished strictly before `cand` started.
      let mut blocked = false
      for j in 0..<n {
        if !used[j] && j != i && history[j].ret_t < cand.call_t {
          blocked = true
          break
        }
      }
      if blocked {
        continue
      }
      let (next_state, exp_res) = step(state, cand.op_name, cand.arg)
      if exp_res == cand.res {
        used[i] = true
        if search(next_state, done + 1) {
          return true
        }
        used[i] = false
      }
    }
    false
  }

  search(init_state, 0)
}

///|
/// Reference `@sync.SyncError` check to keep root package imported cleanly.
pub fn loom_error(msg : String) -> @sync.SyncError {
  @sync.SyncError::Deadlock(msg)
}
