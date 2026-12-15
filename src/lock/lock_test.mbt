// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Mutex and RwLock with WaitPolicy" {
  let m = @lock.Mutex::new(10, policy=@lock.ParkingLot::new(spins=8))
  let sum = m.with_lock_mut(fn(v) { (v + 5, v + 5) })
  @test.assert_eq(sum, 15)
  @test.assert_eq(m.is_locked(), false)
  @test.assert_eq(m.with_lock(fn(v) { v }), 15)

  let rw = @lock.RwLock::new(100)
  let r1 = rw.read_sync()
  let r2 = rw.read_sync()
  @test.assert_eq(rw.reader_count(), 2)
  @test.assert_eq(rw.try_write() is None, true)
  r1.release()
  r2.release()
  let _ = rw.with_write(fn(v) { (v * 2, ()) })
  @test.assert_eq(rw.with_read(fn(v) { v }), 200)
}

///|
test "Semaphore, Barrier on_phase_complete, WaitGroup, Latch, Drain" {
  let sem = @lock.Semaphore::new(2)
  @test.assert_eq(sem.try_acquire(n=2), true)
  @test.assert_eq(sem.try_acquire(), false)
  sem.release()
  @test.assert_eq(sem.available(), 1)

  let mut phases = 0
  let bar = @lock.Barrier::new(2, on_phase_complete=Some(fn() { phases += 1 }))
  @test.assert_eq(bar.arrive_and_wait_sync(), false)
  @test.assert_eq(bar.arrive_and_wait_sync(), true)
  @test.assert_eq(phases, 1)
  @test.assert_eq(bar.generation(), 1L)

  let wg = @lock.WaitGroup::new()
  wg.add(2)
  wg.done()
  @test.assert_eq(wg.is_zero(), false)
  wg.done()
  wg.wait_sync()

  let latch = @lock.Latch::new(2)
  latch.count_down(n=2)
  @test.assert_eq(latch.try_wait(), true)

  let drain = @lock.Drain::new()
  @test.assert_eq(drain.enter(), true)
  drain.close()
  @test.assert_eq(drain.enter(), false)
  @test.assert_eq(drain.is_drained(), false)
  drain.leave()
  @test.assert_eq(drain.is_drained(), true)
}

///|
test "OnceCell, LazyLock, FlightGroup, BatchGather" {
  let cell : @lock.OnceCell[Int32] = @lock.OnceCell::new()
  @test.assert_eq(cell.set(7), true)
  @test.assert_eq(cell.set(9), false)
  @test.assert_eq(cell.get(), Some(7))

  let lz = @lock.LazyLock::new(fn() { 42 })
  @test.assert_eq(lz.is_initialized(), false)
  @test.assert_eq(lz.get(), 42)
  @test.assert_eq(lz.is_initialized(), true)

  let fg : @lock.FlightGroup[String, Int32] = @lock.FlightGroup::new()
  let mut calls = 0
  let (v1, shared1) = fg.do_sync("k", fn() {
    calls += 1
    99
  })
  let (v2, shared2) = fg.do_sync("k", fn() {
    calls += 1
    100
  })
  @test.assert_eq((v1, shared1, v2, shared2, calls), (99, false, 99, true, 1))

  let bg : @lock.BatchGather[Int32, Int32] = @lock.BatchGather::new(2, fn(xs) {
    let out : Array[Int32] = []
    for x in xs {
      out.push(x * 10)
    }
    out
  })
  let _ = bg.enqueue(1)
  let _ = bg.enqueue(2)
  let _ = bg.enqueue(3)
  @test.assert_eq(bg.flush(), [10, 20, 30])
}

///|
test "SeqLock, TripleBuffer, RcuCell" {
  let sl = @lock.SeqLock::new(1)
  sl.write(55)
  @test.assert_eq(sl.read_consistent(), 55)
  @test.assert_eq(sl.version(), 2L)

  let tb = @lock.TripleBuffer::new(0)
  tb.publish(10)
  @test.assert_eq(tb.has_update(), true)
  @test.assert_eq(tb.read(), 10)
  @test.assert_eq(tb.has_update(), false)

  let rcu = @lock.RcuCell::new(5)
  let gen = rcu.update(fn(x) { x + 3 })
  @test.assert_eq(gen, 1L)
  @test.assert_eq(rcu.read(), 8)
}

///|
test "STM atomically, conflict retry, and or_else" {
  let a = @lock.TVar::new(100)
  let b = @lock.TVar::new(50)
  @lock.atomically(fn(tx) {
    let va = tx.read(a)
    let vb = tx.read(b)
    tx.write(a, va - 20)
    tx.write(b, vb + 20)
  })
  let pair = @lock.atomically(fn(tx) { (tx.read(a), tx.read(b)) })
  @test.assert_eq(pair, (80, 70))

  // Simulate concurrent conflict on first attempt -> retries & succeeds on 2nd
  let c = @lock.TVar::new(0)
  let mut attempts = 0
  let final_c = @lock.atomically(fn(tx) {
    attempts += 1
    let v = tx.read(c)
    if attempts == 1 {
      tx.bump_version(c)
    }
    tx.write(c, v + 1)
    tx.read(c)
  })
  @test.assert_eq(attempts, 2)
  @test.assert_eq(final_c, 1)

  // or_else falls back cleanly when left retries
  let d = @lock.TVar::new(10)
  let res = @lock.atomically(tx => {
    @lock.or_else(
      tx,
      t => {
        t.write(d, 999)
        t.retry()
      },
      t => t.read(d),
    )
  })
  @test.assert_eq(res, 10)
}
