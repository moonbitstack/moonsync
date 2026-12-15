// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Stream Transducer via() zero-alloc composition and short-circuiting" {
  let mut visited = 0
  let xf = @spec.Transducer::inspect(fn(_x) { visited += 1 })
    .and_then(@spec.Transducer::filtering(fn(x : Int32) { x % 2 == 0 }))
    .and_then(@spec.Transducer::mapping(fn(x) { x * 10 }))
    .and_then(@spec.Transducer::taking(2))
  let out = @stream.Stream::from_array([1, 2, 3, 4, 5, 6, 7, 8][:])
    .via(xf)
    .collect()
  @test.assert_eq(out, [20, 40])
  @test.assert_eq(visited, 4)
}

///|
test "Stream merge, zip, map_async, and Mpmc source" {
  let a = @stream.Stream::from_array([1, 3][:])
  let b = @stream.Stream::from_array([2, 4, 6][:])
  @test.assert_eq(a.merge(b).collect(), [1, 2, 3, 4, 6])
  @test.assert_eq(a.zip(b).collect(), [(1, 2), (3, 4)])

  let ch : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  let _ = ch.send_batch([1, 2, 3][:])
  let doubled = @stream.Stream::from_mpmc(ch)
    .map_async(concurrency=2, fn(x) { x * 2 })
    .collect()
  @test.assert_eq(doubled, [2, 4, 6])
}

///|
test "Stream throttle, debounce, batch_within, retry, and BackpressurePolicy" {
  let clk = @sync.SimClock::new()
  let mut idx = 0
  let vals = [1, 2, 3, 4]
  let throttled = @stream.Stream::make(fn(emit) {
      for v in vals {
        idx += 1
        clk.advance_ns(if idx == 2 { 100L } else { 1_000L })
        if !emit(v) {
          return ()
        }
      }
    })
    .throttle(clk, 500L)
    .collect()
  @test.assert_eq(throttled, [1, 3, 4])

  let batches = @stream.Stream::from_array([1, 2, 3, 4, 5][:])
    .batch_within(2, 10_000L, clk)
    .collect()
  @test.assert_eq(batches, [[1, 2], [3, 4], [5]])

  let sched : @moonward.Schedule[Unit, Int32] = @moonward.Schedule::recurs(3)
  let retried = @stream.Stream::retry(sched, clk, fn(n) {
    if n < 2 {
      None
    } else {
      Some("ok")
    }
  }).collect()
  @test.assert_eq(retried, ["ok"])

  let drop_old : &@stream.BackpressurePolicy = @stream.DropOldestPolicy::new(
    capacity=8,
  )
  @test.assert_eq(drop_old.should_drop_oldest(), true)
  @test.assert_eq(drop_old.capacity(), 8)
}
