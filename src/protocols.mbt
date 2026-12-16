// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// LIFO-managed closeable resource for `Scope::manage` and `bracket`.
pub(open) trait Closable {
  fn close_sync(Self) -> Unit
}

///|
/// Asynchronous LIFO-managed closeable resource for `Scope::manage_async` and `using_async`.
pub(open) trait AsyncClosable {
  async fn close_async(Self) -> Unit
}

///|
/// Idempotent RAII drop guard (`Drop` / `scopeguard` equivalent) that runs
/// `on_drop` once on `close_sync` unless `disarm()`ed.
pub struct DropGuard {
  priv on_drop : () -> Unit
  priv mut armed : Bool
}

///|
pub fn DropGuard::new(on_drop : () -> Unit) -> DropGuard {
  { on_drop, armed: true, }
}

///|
pub fn DropGuard::disarm(self : DropGuard) -> Unit {
  self.armed = false
}

///|
pub fn DropGuard::is_armed(self : DropGuard) -> Bool {
  self.armed
}

///|
pub impl Closable for DropGuard with fn close_sync(self) {
  if self.armed {
    self.armed = false
    (self.on_drop)()
  }
}

///|
/// Unified task submission seam implemented by `rt.Runtime`, `par.Pool`, and `isolate.Pool`.
pub(open) trait Executor {
  fn submit(Self, () -> Unit) -> Unit
  fn concurrency(Self) -> Int32
}

///|
/// Pluggable event-loop / simulation / frame driver seam.
pub(open) trait Driver {
  fn poll_once(Self, Int64) -> Int32
  fn wake(Self) -> Unit
  fn now_ns(Self) -> Int64
}

///|
/// Structured scheduler observability hook.
pub(open) trait TraceHook {
  fn on_spawn(Self, Int32) -> Unit
  fn on_park(Self, Int32) -> Unit
  fn on_wake(Self, Int32) -> Unit
  fn on_complete(Self, Int32) -> Unit
}

///|
/// Horizontal Sink protocol decoupling producers from concrete channel/ring types.
pub struct Sink[T] {
  priv try_send_fn : (T) -> Bool
  priv send_sync_fn : (T) -> Unit raise SyncError
  priv close_fn : () -> Unit
}

///|
pub fn[T] Sink::new(
  try_send~ : (T) -> Bool,
  send_sync~ : (T) -> Unit raise SyncError,
  close~ : () -> Unit,
) -> Sink[T] {
  { try_send_fn: try_send, send_sync_fn: send_sync, close_fn: close, }
}

///|
pub fn[T] Sink::try_send(self : Sink[T], val : T) -> Bool {
  (self.try_send_fn)(val)
}

///|
pub fn[T] Sink::send_sync(self : Sink[T], val : T) -> Unit raise SyncError {
  (self.send_sync_fn)(val)
}

///|
pub fn[T] Sink::close(self : Sink[T]) -> Unit {
  (self.close_fn)()
}

///|
/// Horizontal Source protocol decoupling consumers from concrete channel/ring types.
pub struct Source[T] {
  priv try_recv_fn : () -> T?
  priv recv_sync_fn : () -> T raise SyncError
  priv is_closed_fn : () -> Bool
}

///|
pub fn[T] Source::new(
  try_recv~ : () -> T?,
  recv_sync~ : () -> T raise SyncError,
  is_closed~ : () -> Bool,
) -> Source[T] {
  { try_recv_fn: try_recv, recv_sync_fn: recv_sync, is_closed_fn: is_closed, }
}

///|
pub fn[T] Source::try_recv(self : Source[T]) -> T? {
  (self.try_recv_fn)()
}

///|
pub fn[T] Source::recv_sync(self : Source[T]) -> T raise SyncError {
  (self.recv_sync_fn)()
}

///|
pub fn[T] Source::is_closed(self : Source[T]) -> Bool {
  (self.is_closed_fn)()
}

///|
/// Horizontal EventSource wrapper projecting any waitable into `Event[T]`.
pub struct EventSource[T] {
  priv to_event_fn : () -> Event[T]
}

///|
pub fn[T] EventSource::new(to_event~ : () -> Event[T]) -> EventSource[T] {
  { to_event_fn: to_event, }
}

///|
pub fn[T] EventSource::to_event(self : EventSource[T]) -> Event[T] {
  (self.to_event_fn)()
}
