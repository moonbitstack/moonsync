// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Loom catches non-atomic load-add-store race and verifies atomic CAS" {
  // Buggy RMW: Load -> AddReg -> StoreReg across 2 threads
  let buggy : Array[Array[@loom.Op]] = [
    [
      @loom.Load(var_id=0, reg=1),
      @loom.AddReg(var_id=0, reg=1, delta=1),
      @loom.StoreReg(var_id=0, reg=1),
    ],
    [
      @loom.Load(var_id=0, reg=2),
      @loom.AddReg(var_id=0, reg=2, delta=1),
      @loom.StoreReg(var_id=0, reg=2),
    ],
  ]
  let rep_bad = @loom.explore(buggy, fn(mem, _regs) {
    mem.get(0).unwrap_or(0) == 2
  })
  @test.assert_eq(rep_bad.passed, false)
  @test.assert_eq(rep_bad.counterexample is Some(_), true)

  // Atomic CAS: only one thread can win CAS(0 -> 1)
  let atomic_prog : Array[Array[@loom.Op]] = [
    [@loom.Cas(var_id=0, expected=0, desired=1, reg=1)],
    [@loom.Cas(var_id=0, expected=0, desired=1, reg=2)],
  ]
  let rep_ok = @loom.explore(atomic_prog, fn(mem, regs) {
    mem.get(0).unwrap_or(0) == 1 &&
    regs.get(1).unwrap_or(0) + regs.get(2).unwrap_or(0) == 1
  })
  @test.assert_eq(rep_ok.passed, true)
  @test.assert_eq(rep_ok.counterexample is None, true)
}

///|
test "Loom TSO store-buffer detects missing Fence in Dekker litmus" {
  // Thread 0: Store(x=1); [Fence]; Load(y -> r1)
  // Thread 1: Store(y=1); [Fence]; Load(x -> r2)
  let no_fence : Array[Array[@loom.Op]] = [
    [@loom.Store(var_id=0, val=1), @loom.Load(var_id=1, reg=1)],
    [@loom.Store(var_id=1, val=1), @loom.Load(var_id=0, reg=2)],
  ]
  let dekker_ok = fn(_mem : Map[Int32, Int32], regs : Map[Int32, Int32]) {
    !(regs.get(1).unwrap_or(0) == 0 && regs.get(2).unwrap_or(0) == 0)
  }
  let r_no = @loom.explore(
    no_fence,
    dekker_ok,
    config=@loom.LoomConfig::new(tso_store_buffer=true),
  )
  @test.assert_eq(r_no.passed, false)

  let with_fence : Array[Array[@loom.Op]] = [
    [@loom.Store(var_id=0, val=1), @loom.Fence, @loom.Load(var_id=1, reg=1)],
    [@loom.Store(var_id=1, val=1), @loom.Fence, @loom.Load(var_id=0, reg=2)],
  ]
  let r_yes = @loom.explore(
    with_fence,
    dekker_ok,
    config=@loom.LoomConfig::new(tso_store_buffer=true),
  )
  @test.assert_eq(r_yes.passed, true)
}

///|
test "Porcupine-style LinearizabilityChecker accepts valid and rejects invalid FIFO history" {
  let step = fn(q : Array[Int32], op : String, arg : Int32) {
    let next = q.copy()
    if op == "push" {
      next.push(arg)
      (next, 1)
    } else if next.is_empty() {
      (next, -1)
    } else {
      let v = next.remove(0)
      (next, v)
    }
  }
  let valid : Array[@loom.HistoryOp] = [
    { call_t: 0L, ret_t: 2L, op_name: "push", arg: 10, res: 1, },
    { call_t: 1L, ret_t: 3L, op_name: "push", arg: 20, res: 1, },
    { call_t: 4L, ret_t: 5L, op_name: "pop", arg: 0, res: 10, },
    { call_t: 6L, ret_t: 7L, op_name: "pop", arg: 0, res: 20, },
  ]
  @test.assert_eq(@loom.check_linearizable([], valid[:], step), true)

  let invalid : Array[@loom.HistoryOp] = [
    { call_t: 0L, ret_t: 1L, op_name: "push", arg: 10, res: 1, },
    { call_t: 2L, ret_t: 3L, op_name: "push", arg: 20, res: 1, },
    { call_t: 4L, ret_t: 5L, op_name: "pop", arg: 0, res: 20, },
  ]
  @test.assert_eq(@loom.check_linearizable([], invalid[:], step), false)
}

///|
test "explore_wmm detects missing Fence on Armv8 and passes with Fence" {
  let no_fence : Array[Array[@loom.Op]] = [
    [@loom.Store(var_id=0, val=1), @loom.Load(var_id=1, reg=0)],
    [@loom.Store(var_id=1, val=1), @loom.Load(var_id=0, reg=0)],
  ]
  let inv = fn(_mem : ArrayView[Int32], regs : ArrayView[Array[Int32]]) {
    !(regs[0][0] == 0 && regs[1][0] == 0)
  }
  let bad = @loom.explore_wmm(2, 1, no_fence, model=Armv8, inv)
  @test.assert_eq(bad.passed, false)
  @test.assert_eq(bad.counterexample is Some(_), true)

  let with_fence : Array[Array[@loom.Op]] = [
    [@loom.Store(var_id=0, val=1), @loom.Fence, @loom.Load(var_id=1, reg=0)],
    [@loom.Store(var_id=1, val=1), @loom.Fence, @loom.Load(var_id=0, reg=0)],
  ]
  let ok = @loom.explore_wmm(2, 1, with_fence, model=Rvwmo, inv)
  @test.assert_eq(ok.passed, true)
  @test.assert_eq(ok.sleep_pruned >= 0, true)
}
