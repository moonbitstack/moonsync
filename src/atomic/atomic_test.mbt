// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "AtomicInt, AtomicBool, TaggedPtr ABA protection, cpu_count, and Futex" {
  @test.assert_eq(@atomic.cpu_count() >= 1, true)
  @atomic.spin_hint()

  let b = @atomic.AtomicBool::new(false)
  @test.assert_eq(b.swap(true), false)
  @test.assert_eq(b.compare_exchange(true, false), Ok(true))

  let ai = @atomic.AtomicInt::new(10)
  @test.assert_eq(ai.fetch_add(5, ord=AcqRel), 10)
  @test.assert_eq(ai.fetch_sub(3), 15)
  @test.assert_eq(ai.load(ord=Acquire), 12)
  @atomic.fence(ord=SeqCst)

  let tp = @atomic.AtomicTaggedPtr::new(7)
  let v0 = tp.load()
  @test.assert_eq(v0.ptr, 7)
  @test.assert_eq(v0.tag, 0U)
  let v1 = tp.compare_exchange(v0, 42).unwrap()
  @test.assert_eq(v1.ptr, 42)
  @test.assert_eq(v1.tag, 1U)
  // Stale v0 (ABA) must fail even if ptr returns to 7.
  let _ = tp.compare_exchange(v1, 7).unwrap()
  @test.assert_eq(tp.compare_exchange(v0, 99) is Err(_), true)

  let fx = @atomic.Futex::new(init=1)
  fx.wait_timeout(0, 0L)
  let timed_out = try {
    fx.wait_timeout(1, 0L)
    false
  } catch {
    @sync.SyncError::Timeout => true
    _ => false
  }
  @test.assert_eq(timed_out, true)
  fx.store(2)
  fx.wake_one()
  @test.assert_eq(@atomic.Futex::wait_many([(fx, 2), (fx, 1)][:]), Some(1))
}
