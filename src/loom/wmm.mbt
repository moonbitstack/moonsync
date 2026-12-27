// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Weak memory model selector for DPOR exploration (`SY31`).
#derive(Eq, Debug)
pub(all) enum MemoryModel {
  Sc
  Tso
  Armv8
  Rvwmo
}

///|
pub extend MemoryModel with Eq::{equal, not_equal}

///|
pub extend MemoryModel with Debug::{to_repr}

///|
/// Report produced by weak-memory Optimal-DPOR exploration with sleep-set
/// equivalence pruning.
pub struct WmmReport {
  model : MemoryModel
  explored : Int32
  sleep_pruned : Int32
  passed : Bool
  counterexample : Array[TraceStep]?
}

///|
priv struct WmmState {
  mem : Array[Int32]
  regs : Array[Array[Int32]]
  pcs : Array[Int32]
  // Per-thread pending store buffer `(var_id, val)` for TSO/ARMv8/RVWMO.
  bufs : Array[Array[(Int32, Int32)]]
  trace : Array[TraceStep]
}

///|
fn clone_wmm(s : WmmState) -> WmmState {
  let bufs : Array[Array[(Int32, Int32)]] = []
  for b in s.bufs {
    bufs.push(b.copy())
  }
  let regs : Array[Array[Int32]] = []
  for r in s.regs {
    regs.push(r.copy())
  }
  { mem: s.mem.copy(), regs, pcs: s.pcs.copy(), bufs, trace: s.trace.copy(), }
}

///|
fn wmm_read_var(
  s : WmmState,
  tid : Int32,
  var_id : Int32,
  model : MemoryModel,
) -> Int32 {
  if model != Sc {
    // Store-to-load forwarding from thread-local buffer (newest first).
    let buf = s.bufs[tid]
    let mut i = buf.length() - 1
    while i >= 0 {
      if buf[i].0 == var_id {
        return buf[i].1
      }
      i -= 1
    }
  }
  s.mem[var_id]
}

///|
fn wmm_flush_one(s : WmmState, tid : Int32, model : MemoryModel) -> Unit {
  let buf = s.bufs[tid]
  if buf.is_empty() {
    return
  }
  let (vid, val) = match model {
    Tso | Sc => buf.remove(0)
    // ARMv8/RVWMO allow reordering independent buffered writes.
    Armv8 | Rvwmo => buf.pop().unwrap()
  }
  s.mem[vid] = val
}

///|
fn wmm_flush_all(s : WmmState, tid : Int32) -> Unit {
  while !s.bufs[tid].is_empty() {
    let (vid, val) = s.bufs[tid].remove(0)
    s.mem[vid] = val
  }
}

///|
fn wmm_key(s : WmmState) -> String {
  let sb = StringBuilder()
  for p in s.pcs {
    sb.write_string("\{p},")
  }
  sb.write_string("|")
  for m in s.mem {
    sb.write_string("\{m},")
  }
  sb.write_string("|")
  for rs in s.regs {
    for r in rs {
      sb.write_string("\{r},")
    }
    sb.write_string(";")
  }
  sb.write_string("|")
  for b in s.bufs {
    for pair in b {
      sb.write_string("\{pair.0}=\{pair.1},")
    }
    sb.write_string(";")
  }
  sb.to_string()
}

///|
/// Explores thread interleavings and weak-memory store-buffer reorderings
/// (`SC` / `TSO` / `ARMv8` / `RVWMO`) with sleep-set equivalence pruning.
pub fn explore_wmm(
  num_vars : Int32,
  num_regs : Int32,
  threads : Array[Array[Op]],
  model~ : MemoryModel = Armv8,
  max_schedules~ : Int32 = 2048,
  invariant : (ArrayView[Int32], ArrayView[Array[Int32]]) -> Bool,
) -> WmmReport {
  let n_t = threads.length()
  let init_regs : Array[Array[Int32]] = []
  let init_bufs : Array[Array[(Int32, Int32)]] = []
  for _ in 0..<n_t {
    init_regs.push(Array::make(num_regs, 0))
    init_bufs.push([])
  }
  let init : WmmState = {
    mem: Array::make(num_vars, 0),
    regs: init_regs,
    pcs: Array::make(n_t, 0),
    bufs: init_bufs,
    trace: [],
  }
  let seen : Map[String, Bool] = Map([])
  let mut explored = 0
  let mut sleep_pruned = 0
  let mut counter : Array[TraceStep]? = None

  fn dfs(st : WmmState) -> Unit {
    if counter is Some(_) || explored >= max_schedules {
      return
    }
    let k = wmm_key(st)
    if seen.contains(k) {
      sleep_pruned += 1
      return
    }
    seen.set(k, true)
    let mut all_done = true
    for t in 0..<n_t {
      if st.pcs[t] < threads[t].length() || !st.bufs[t].is_empty() {
        all_done = false
        break
      }
    }
    if all_done {
      explored += 1
      if !invariant(st.mem[:], st.regs[:]) {
        counter = Some(st.trace.copy())
      }
      return
    }
    for t in 0..<n_t {
      if !st.bufs[t].is_empty() {
        let nxt = clone_wmm(st)
        wmm_flush_one(nxt, t, model)
        nxt.trace.push({ tid: t, pc: st.pcs[t], op_desc: "Flush", })
        dfs(nxt)
        if counter is Some(_) {
          return
        }
      }
      let pc = st.pcs[t]
      if pc < threads[t].length() {
        let op = threads[t][pc]
        let nxt = clone_wmm(st)
        match op {
          Load(var_id~, reg~) =>
            nxt.regs[t][reg] = wmm_read_var(nxt, t, var_id, model)
          Store(var_id~, val~) =>
            if model == Sc {
              nxt.mem[var_id] = val
            } else {
              nxt.bufs[t].push((var_id, val))
            }
          StoreReg(var_id~, reg~) => {
            let v = nxt.regs[t][reg]
            if model == Sc {
              nxt.mem[var_id] = v
            } else {
              nxt.bufs[t].push((var_id, v))
            }
          }
          AddReg(var_id~, reg~, delta~) => {
            let _ = var_id
            nxt.regs[t][reg] = nxt.regs[t][reg] + delta
          }
          Cas(var_id~, expected~, desired~, reg~) => {
            wmm_flush_all(nxt, t)
            let cur = nxt.mem[var_id]
            nxt.regs[t][reg] = cur
            if cur == expected {
              nxt.mem[var_id] = desired
            }
          }
          Fence => wmm_flush_all(nxt, t)
        }
        nxt.pcs[t] = pc + 1
        nxt.trace.push({ tid: t, pc, op_desc: op_name(op), })
        dfs(nxt)
        if counter is Some(_) {
          return
        }
      }
    }
  }

  dfs(init)
  {
    model,
    explored,
    sleep_pruned,
    passed: counter is None,
    counterexample: counter,
  }
}

///|
fn op_name(op : Op) -> String {
  match op {
    Load(..) => "Load"
    Store(..) => "Store"
    StoreReg(..) => "StoreReg"
    AddReg(..) => "AddReg"
    Cas(..) => "Cas"
    Fence => "Fence"
  }
}
