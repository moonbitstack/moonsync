// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Adapts `moonbitlang/async`'s monotonic clock (`@async.now()`) to `@sync.Clock`.
pub struct AsyncClock {
  dummy : Unit
}

///|
pub fn AsyncClock::new() -> AsyncClock {
  { dummy: (), }
}

///|
pub impl @sync.Clock for AsyncClock with fn now_ns(_self) {
  @async.now() * 1_000_000L
}

///|
pub impl @sync.Clock for AsyncClock with fn sleep_sync(_self, _ns) {
  ()
}

///|
/// Wraps a `moonbitlang/async` bounded/unbounded `Queue[T]` as a `@sync.Sink[T]`.
pub fn[T] queue_as_sink(q : @async.Queue[T]) -> @sync.Sink[T] {
  @sync.Sink::new(
    try_send=v => q.try_put(v) catch { _ => false },
    send_sync=v => {
      let ok = q.try_put(v) catch { _ => raise @sync.SyncError::Closed }
      if !ok {
        raise @sync.SyncError::Full
      }
    },
    close=() => q.close(),
  )
}

///|
/// Wraps a `moonbitlang/async` `Queue[T]` as a `@sync.Source[T]`.
pub fn[T] queue_as_source(q : @async.Queue[T]) -> @sync.Source[T] {
  @sync.Source::new(
    try_recv=() => q.try_get() catch { _ => None },
    recv_sync=() => {
      let got = q.try_get() catch { _ => raise @sync.SyncError::Closed }
      match got {
        Some(v) => v
        None => raise @sync.SyncError::Empty
      }
    },
    is_closed=() => false,
  )
}

///|
/// Maps `moonbitlang/async` errors into `@sync.SyncError`.
pub fn classify_async_error(err : Error) -> @sync.SyncError {
  match err {
    @async.TimeoutError => @sync.SyncError::Timeout
    @async.WaitedTaskAlreadyCancelled => @sync.SyncError::Cancelled
    _ => @sync.SyncError::IpcFault(err.to_string())
  }
}
