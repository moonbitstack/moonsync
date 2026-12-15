// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn lcg_next(state : Ref[Int32]) -> Int32 {
  let x = (state.val * 1103515245 + 12345) & 0x7fffffff
  state.val = x
  x
}

///|
test "difftest: Spsc vs sequential FIFO RefModel across capacities" {
  let rng : Ref[Int32] = { val: 42, }
  for cap in [2, 4, 16] {
    let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity=cap)
    let model : Array[Int32] = []
    for step in 0..<200 {
      let op = lcg_next(rng) % 4
      if op == 0 || op == 1 {
        let v = step
        let ok = ch.try_send(v)
        if model.length() < ch.capacity() {
          @test.assert_eq(ok, true)
          model.push(v)
        } else {
          @test.assert_eq(ok, false)
        }
      } else if op == 2 {
        let got = ch.try_recv()
        let exp = if model.is_empty() { None } else { Some(model.remove(0)) }
        @test.assert_eq(got, exp)
      } else {
        let batch = ch.recv_batch(3)
        let exp_b : Array[Int32] = []
        for _ in 0..<3 {
          if !model.is_empty() {
            exp_b.push(model.remove(0))
          }
        }
        @test.assert_eq(batch, exp_b)
      }
      @test.assert_eq(ch.len(), model.length())
    }
    ch.close()
    @test.assert_eq(ch.is_closed(), true)
    @test.assert_eq(ch.try_send(999), false)
  }
}

///|
test "difftest: Mpmc & bounded_bytes vs sequential RefModel" {
  let rng : Ref[Int32] = { val: 1337, }
  let ch : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=8)
  let model : Array[Int32] = []
  for step in 0..<500 {
    let op = lcg_next(rng) % 3
    if op == 0 {
      let ok = ch.try_send(step)
      if model.length() < 8 {
        @test.assert_eq(ok, true)
        model.push(step)
      } else {
        @test.assert_eq(ok, false)
      }
    } else if op == 1 {
      let got = ch.try_recv()
      let exp = if model.is_empty() { None } else { Some(model.remove(0)) }
      @test.assert_eq(got, exp)
    } else {
      let s = ch.send_batch([step, step + 1][:])
      let mut pushed = 0
      for x in [step, step + 1] {
        if model.length() < 8 {
          model.push(x)
          pushed += 1
        }
      }
      @test.assert_eq(s, pushed)
    }
    @test.assert_eq(ch.len(), model.length())
  }
  let bch : @chan.Mpmc[Bytes] = @chan.Mpmc::bounded_bytes(10, fn(b) {
    b.length()
  })
  @test.assert_eq(bch.try_send(b"123456"), true)
  @test.assert_eq(bch.buffered_bytes(), 6)
  @test.assert_eq(bch.try_send(b"12345"), false)
  @test.assert_eq(bch.try_recv(), Some(b"123456"))
  @test.assert_eq(bch.buffered_bytes(), 0)
  bch.close()
  let send_closed : Result[Unit, @sync.SyncError] = Ok(bch.send_sync(b"a")) catch {
    e => Err(e)
  }
  @test.assert_eq(send_closed, Err(@sync.SyncError::Closed))
}

///|
test "difftest: ConcMap vs Map RefModel across shard counts" {
  let rng : Ref[Int32] = { val: 9001, }
  for shards in [1, 4, 8] {
    let cm : @conc.ConcMap[Int32, Int32] = @conc.ConcMap::new(shards~)
    let ref_m : Map[Int32, Int32] = Map([])
    for step in 0..<200 {
      let k = lcg_next(rng) % 32
      let op = lcg_next(rng) % 4
      if op == 0 {
        let prev = cm.insert(k, step)
        let exp = ref_m.get(k)
        ref_m[k] = step
        @test.assert_eq(prev, exp)
      } else if op == 1 {
        @test.assert_eq(cm.get(k), ref_m.get(k))
        @test.assert_eq(cm.contains(k), ref_m.contains(k))
      } else if op == 2 {
        let rm = cm.remove(k)
        let exp = ref_m.get(k)
        ref_m.remove(k)
        @test.assert_eq(rm, exp)
      } else {
        let got = cm.get_or_insert_with(k, fn() { step * 3 })
        let exp = match ref_m.get(k) {
          Some(v) => v
          None => {
            ref_m[k] = step * 3
            step * 3
          }
        }
        @test.assert_eq(got, exp)
      }
      @test.assert_eq(cm.len(), ref_m.length())
    }
  }
}

///|
fn lex_lt(a : String, b : String) -> Bool {
  let la = a.length()
  let lb = b.length()
  let n = if la < lb { la } else { lb }
  for i in 0..<n {
    if a[i] != b[i] {
      return a[i] < b[i]
    }
  }
  la < lb
}

///|
fn lex_le(a : String, b : String) -> Bool {
  a == b || lex_lt(a, b)
}

///|
test "difftest: ConcArt vs sorted Map RefModel with prefix/range_scan" {
  let keys = [
    "a", "ab", "abc", "car", "cart", "cat", "dog", "door", "dot", "zebra",
  ]
  let rng : Ref[Int32] = { val: 777, }
  let art : @conc.ConcArt[Int32] = @conc.ConcArt::new()
  let ref_m : Map[String, Int32] = Map([])
  for step in 0..<300 {
    let k = keys[lcg_next(rng) % keys.length()]
    let op = lcg_next(rng) % 3
    if op == 0 {
      let prev = art.insert(k, step)
      let exp = ref_m.get(k)
      ref_m[k] = step
      @test.assert_eq(prev, exp)
    } else if op == 1 {
      @test.assert_eq(art.get(k), ref_m.get(k))
    } else {
      let rm = art.remove(k)
      let exp = ref_m.get(k)
      ref_m.remove(k)
      @test.assert_eq(rm, exp)
    }
    @test.assert_eq(art.len(), ref_m.length())
  }
  let p_got = art.prefix_scan("ca")
  let p_exp : Array[(String, Int32)] = []
  for k in keys {
    if k.has_prefix("ca") {
      match ref_m.get(k) {
        Some(v) => p_exp.push((k, v))
        None => ()
      }
    }
  }
  @test.assert_eq(p_got, p_exp)
  let r_got = art.range_scan("car", "cat")
  let r_exp : Array[(String, Int32)] = []
  for k in keys {
    if lex_le("car", k) && lex_le(k, "cat") {
      match ref_m.get(k) {
        Some(v) => r_exp.push((k, v))
        None => ()
      }
    }
  }
  @test.assert_eq(r_got, r_exp)
}

///|
test "difftest: WorkStealingDeque & TreiberStack vs reference models" {
  let rng : Ref[Int32] = { val: 2026, }
  let dq : @conc.WorkStealingDeque[Int32] = @conc.WorkStealingDeque::new(
    capacity=64,
  )
  let model : Array[Int32] = []
  for step in 0..<400 {
    let op = lcg_next(rng) % 3
    if op == 0 && model.length() < 60 {
      dq.push_bottom(step)
      model.push(step)
    } else if op == 1 {
      let got = dq.pop_bottom()
      let exp = model.pop()
      @test.assert_eq(got, exp)
    } else {
      let got = dq.steal_top()
      let exp = if model.is_empty() { None } else { Some(model.remove(0)) }
      @test.assert_eq(got, exp)
    }
    @test.assert_eq(dq.len(), model.length())
  }
  let st : @conc.TreiberStack[Int32] = @conc.TreiberStack::new()
  let sm : Array[Int32] = []
  let v0 = st.version()
  for i in 0..<100 {
    st.push(i)
    sm.push(i)
  }
  assert_true(st.version() > v0)
  for _ in 0..<100 {
    @test.assert_eq(st.pop(), sm.pop())
  }
  @test.assert_eq(st.is_empty(), true)
}

///|
test "stm: nested or_else write-shadowing regression & 100-transfer invariant" {
  // Regression: outer tx writes `a = 10`; inner `left` writes `a = 20` then retries.
  // Outer staged write `10` MUST be preserved on `right` and at commit!
  let a = @lock.TVar::new(1)
  let res = @lock.atomically(tx => {
    tx.write(a, 10)
    let branch = @lock.or_else(
      tx,
      inner => {
        inner.write(a, 20)
        inner.retry()
      },
      fallback => fallback.read(a),
    )
    branch
  })
  @test.assert_eq(res, 10)
  let final_a = @lock.atomically(fn(tx) { tx.read(a) })
  @test.assert_eq(final_a, 10)

  // 100 multi-account transfers with intermittent Conflict retries
  let accts : Array[@lock.TVar[Int32]] = Array::makei(5, fn(_) {
    @lock.TVar::new(100)
  })
  for i in 0..<100 {
    let from = i % 5
    let to = (i + 2) % 5
    let mut bumped = false
    let ok = @lock.atomically(tx => {
      let f_bal = tx.read(accts[from])
      let t_bal = tx.read(accts[to])
      if i % 7 == 0 && !bumped {
        bumped = true
        tx.abort_conflict()
      }
      if f_bal >= 10 {
        tx.write(accts[from], f_bal - 10)
        tx.write(accts[to], t_bal + 10)
        true
      } else {
        false
      }
    })
    @test.assert_eq(ok, true)
  }
  let total = @lock.atomically(fn(tx) {
    let mut sum = 0
    for acct in accts {
      sum += tx.read(acct)
    }
    sum
  })
  @test.assert_eq(total, 500)
}

///|
test "shm: slot exhaustion, dead-owner sentinel, clone-after-release, bounds" {
  let arena = @shm.ShmArena::new(slot_count=3, slot_bytes=32)
  let l1 = arena.loan(owner_pid=1001)
  let _l2 = arena.loan(owner_pid=9999)
  let l3 = arena.loan(owner_pid=1002)
  @test.assert_eq(arena.free_slots(), 0)
  let full_res : Result[@shm.ShmLoan, @sync.SyncError] = Ok(arena.loan()) catch {
    e => Err(e)
  }
  assert_true(full_res is Err(@sync.SyncError::Full))

  // Oversize write raises InvalidArg
  let over_res : Result[Unit, @sync.SyncError] = Ok(
    l1.write_bytes(Bytes::make(40, b'\x01')[:]),
  ) catch {
    e => Err(e)
  }
  assert_true(over_res is Err(@sync.SyncError::InvalidArg(_)))

  // Crash sentinel reclaims only dead owner 9999
  let reclaimed = arena.reclaim_dead_owners(is_alive=fn(pid) { pid != 9999 })
  @test.assert_eq(reclaimed, 1)
  @test.assert_eq(arena.free_slots(), 1)

  l1.write_bytes(b"hello-shm"[:])
  let s1 = arena.publish(l1)
  // Double publish raises InvalidArg
  let dup_pub : Result[@shm.ShmSample, @sync.SyncError] = Ok(arena.publish(l1)) catch {
    e => Err(e)
  }
  assert_true(dup_pub is Err(@sync.SyncError::InvalidArg(_)))

  let s2 = s1.clone_ref()
  @test.assert_eq(s2.read_bytes(), b"hello-shm")
  s1.release()
  // Cloning a released handle must return a released handle without corrupting refcount
  let s1_dead = s1.clone_ref()
  let dead_read : Result[Bytes, @sync.SyncError] = Ok(s1_dead.read_bytes()) catch {
    e => Err(e)
  }
  @test.assert_eq(dead_read, Err(@sync.SyncError::Closed))
  s1_dead.release()
  @test.assert_eq(s2.read_bytes(), b"hello-shm")
  s2.release()
  let s3 = arena.publish(l3)
  s3.release()
  @test.assert_eq(arena.free_slots(), 3)
}

///|
test "loom: linearizability positive & negative + TSO Dekker" {
  // Valid sequential register history
  let good : Array[@loom.HistoryOp] = [
    { call_t: 0L, ret_t: 1L, op_name: "write", arg: 5, res: 0, },
    { call_t: 2L, ret_t: 3L, op_name: "read", arg: 0, res: 5, },
  ]
  @test.assert_eq(
    @loom.check_linearizable(0, good[:], fn(st, op, arg) {
      if op == "write" {
        (arg, 0)
      } else {
        (st, st)
      }
    }),
    true,
  )
  // Stale read after write completed -> NOT linearizable
  let bad : Array[@loom.HistoryOp] = [
    { call_t: 0L, ret_t: 1L, op_name: "write", arg: 5, res: 0, },
    { call_t: 2L, ret_t: 3L, op_name: "read", arg: 0, res: 0, },
  ]
  @test.assert_eq(
    @loom.check_linearizable(0, bad[:], fn(st, op, arg) {
      if op == "write" {
        (arg, 0)
      } else {
        (st, st)
      }
    }),
    false,
  )
  // TSO store-buffer litmus: unfenced fails, fenced passes
  let t0_un = [
    @loom.Op::Store(var_id=0, val=1),
    @loom.Op::Load(var_id=1, reg=1),
  ]
  let t1_un = [
    @loom.Op::Store(var_id=1, val=1),
    @loom.Op::Load(var_id=0, reg=2),
  ]
  let rep_un = @loom.explore(
    [t0_un, t1_un],
    fn(_mem, regs) { !(regs.get(1) == Some(0) && regs.get(2) == Some(0)) },
    config=@loom.LoomConfig::new(max_schedules=128, tso_store_buffer=true),
  )
  @test.assert_eq(rep_un.passed, false)
  let t0_fn = [
    @loom.Op::Store(var_id=0, val=1),
    @loom.Op::Fence,
    @loom.Op::Load(var_id=1, reg=1),
  ]
  let t1_fn = [
    @loom.Op::Store(var_id=1, val=1),
    @loom.Op::Fence,
    @loom.Op::Load(var_id=0, reg=2),
  ]
  let rep_fn = @loom.explore(
    [t0_fn, t1_fn],
    fn(_mem, regs) { !(regs.get(1) == Some(0) && regs.get(2) == Some(0)) },
    config=@loom.LoomConfig::new(max_schedules=128, tso_store_buffer=true),
  )
  @test.assert_eq(rep_fn.passed, true)
}

///|
test "metamorphic: SimDriver vs FrameDriver 24h virtual clock parity" {
  let sim = @rt.SimDriver::new()
  let frm = @rt.FrameDriver::new()
  let sim_log : Array[Int32] = []
  let frm_log : Array[Int32] = []
  let sim_ids : Array[Int64] = []
  let frm_ids : Array[Int64] = []
  let day_ns = 86_400_000_000_000L
  for i in 0..<80 {
    let delay = ((i.to_int64() * 97L + 13L) % 1000L + 1L) * (day_ns / 1000L)
    sim_ids.push(sim.timers.schedule_after(delay, fn() { sim_log.push(i) }))
    frm_ids.push(frm.timers.schedule_after(delay, fn() { frm_log.push(i) }))
  }
  for i in 0..<25 {
    let idx = i * 3
    @test.assert_eq(sim.timers.cancel(sim_ids[idx]), true)
    @test.assert_eq(frm.timers.cancel(frm_ids[idx]), true)
  }
  let sim_fired = sim.run_all_virtual()
  let frm_fired = frm.step_frame(day_ns + 1_000_000L)
  @test.assert_eq(sim_fired, 55)
  @test.assert_eq(frm_fired, 55)
  @test.assert_eq(sim_log, frm_log)
}

///|
test "metamorphic: par schedules & TaskGraph cycle detection" {
  let xs : Array[Int32] = Array::makei(128, fn(i) { i + 1 })
  let expected_map : Array[Int32] = xs.map(fn(x) { x * 3 - 1 })
  for
    sched in [
      @par.ParSchedule::Static,
      @par.ParSchedule::Guided,
      @par.ParSchedule::WorkStealing,
      @par.ParSchedule::Affinity,
    ] {
    @test.assert_eq(
      @par.par_map(xs[:], schedule=sched, fn(x) { x * 3 - 1 }),
      expected_map,
    )
  }
  @test.assert_eq(@par.par_scan([1, 2, 3, 4, 5][:], 0, fn(a, b) { a + b }), [
    1, 3, 6, 10, 15,
  ])
  let arr = [9, 1, 5, 3, 8, 2, 7, 4, 6, 0]
  @par.par_sort(arr)
  @test.assert_eq(arr, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])

  let cyc = @par.TaskGraph::new()
  let n0 = cyc.add_node("a", fn() { () })
  let n1 = cyc.add_node("b", fn() { () })
  cyc.add_edge(n0, n1)
  cyc.add_edge(n1, n0)
  @test.assert_eq(cyc.validate_acyclic(), false)
  let cyc_res : Result[Array[Int32], @sync.SyncError] = Ok(cyc.execute()) catch {
    e => Err(e)
  }
  assert_true(cyc_res is Err(@sync.SyncError::Deadlock(_)))
}
