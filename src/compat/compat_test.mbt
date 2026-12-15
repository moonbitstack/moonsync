// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "compat bridges moonbitlang/async Queue, Clock, and errors" {
  let clk = @compat.AsyncClock::new()
  @test.assert_eq(@sync.Clock::now_ns(clk) >= 0L, true)

  let q : @async.Queue[Int32] = @async.Queue::Queue(kind=Unbounded)
  let sink = @compat.queue_as_sink(q)
  let src = @compat.queue_as_source(q)
  sink.send_sync(11)
  sink.send_sync(22)
  @test.assert_eq(src.recv_sync(), 11)
  @test.assert_eq(src.try_recv(), Some(22))
  @test.assert_eq(
    @compat.classify_async_error(Failure::Failure("boom")),
    @sync.SyncError::IpcFault("Failure: boom"),
  )
}
