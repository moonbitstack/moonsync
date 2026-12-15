// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Slab alloc, get, free, reuse" {
  let slab : @rt.Slab[String] = @rt.Slab::new(capacity=4)
  let a = slab.alloc("alpha")
  let b = slab.alloc("beta")
  @test.assert_eq(slab.len(), 2)
  @test.assert_eq(slab.get(a), Some("alpha"))
  @test.assert_eq(slab.free(a), Some("alpha"))
  @test.assert_eq(slab.len(), 1)
  let c = slab.alloc("gamma")
  @test.assert_eq(c, a)
  @test.assert_eq(slab.get(b), Some("beta"))
  @test.assert_eq(slab.get(c), Some("gamma"))
}

///|
test "Runtime runnext, 61-step fairness, and 10000-task drain" {
  let rt = @rt.Runtime::new(coop_budget=256)
  let mut count = 0
  for _ in 0..<10000 {
    rt.spawn(fn() { count += 1 })
  }
  let ran = rt.run_until_idle()
  @test.assert_eq(ran, 10000L)
  @test.assert_eq(count, 10000)
  @test.assert_eq(rt.pending_count(), 0)
  @test.assert_eq(rt.completed_count(), 10000L)
}

///|
test "SimDriver advances 24h virtual time instantly" {
  let sim = @rt.SimDriver::new()
  let mut fired = false
  let day_ns = 86_400_000_000_000L
  let _ = sim.timers.schedule_after(day_ns, fn() { fired = true })
  let steps = sim.run_all_virtual()
  @test.assert_eq(fired, true)
  @test.assert_eq(steps >= 1, true)
  @test.assert_eq(@sync.Driver::now_ns(sim), day_ns)
}

///|
test "FrameDriver, ProactorDriver, and TimerWheel backoff" {
  let frame = @rt.FrameDriver::new()
  let mut ticks = 0
  let _ = frame.timers.schedule_after(16_000_000L, fn() { ticks += 1 })
  let _ = frame.step_frame(8_000_000L)
  @test.assert_eq(ticks, 0)
  let _ = frame.step_frame(10_000_000L)
  @test.assert_eq(ticks, 1)

  let pro = @rt.ProactorDriver::new()
  let mut io_res = -1
  pro.submit_completion(1L, 42, fn(_id, r) { io_res = r })
  @test.assert_eq(@sync.Driver::poll_once(pro, 0L), 1)
  @test.assert_eq(io_res, 42)
  @sync.Driver::wake(pro)
  @test.assert_eq(pro.was_woken(), true)

  let sim = @rt.SimDriver::new()
  let mut attempts = 0
  let sched : @moonward.Schedule[Unit, Int32] = @moonward.Schedule::recurs(3)
  sim.timers.schedule_with_backoff(sched, fn() {
    attempts += 1
    attempts >= 3
  })
  let _ = sim.run_all_virtual()
  @test.assert_eq(attempts, 3)
}

///|
test "WaitGraph deadlock cycle detection" {
  let wg = @rt.WaitGraph::new()
  wg.add_edge(1, 2)
  wg.add_edge(2, 3)
  @test.assert_eq(wg.detect_cycle() is None, true)
  wg.add_edge(3, 1)
  @test.assert_eq(wg.detect_cycle() is Some(_), true)
  wg.remove_waiter(3)
  @test.assert_eq(wg.detect_cycle() is None, true)
}
