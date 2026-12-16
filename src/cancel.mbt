// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async fn[X] capture_cancel(
  f : async () -> X noraise,
  handler~ : async () -> X noraise + nocancel,
) -> X noraise + nocancel = "%async.capture_cancellation"

///|
/// Hierarchical cancellation token (cancelling a parent cancels all children).
pub struct CancelToken {
  priv mut cancelled : Bool
  priv children : Array[CancelToken]
  priv callbacks : Array[() -> Unit]
}

///|
pub fn CancelToken::new() -> CancelToken {
  { cancelled: false, children: [], callbacks: [], }
}

///|
pub fn CancelToken::is_cancelled(self : CancelToken) -> Bool {
  self.cancelled
}

///|
/// Creates a linked child token; if `self` is already cancelled, the child
/// starts cancelled.
pub fn CancelToken::child(self : CancelToken) -> CancelToken {
  let c : CancelToken = {
    cancelled: self.cancelled,
    children: [],
    callbacks: [],
  }
  if !self.cancelled {
    self.children.push(c)
  }
  c
}

///|
/// Registers a callback invoked immediately if already cancelled, or upon first
/// `cancel()`.
pub fn CancelToken::on_cancel(self : CancelToken, cb : () -> Unit) -> Unit {
  if self.cancelled {
    cb()
  } else {
    self.callbacks.push(cb)
  }
}

///|
/// Idempotently cancels `self`, notifies callbacks, and propagates to children.
pub fn CancelToken::cancel(self : CancelToken) -> Unit {
  if self.cancelled {
    return
  }
  self.cancelled = true
  let cbs = self.callbacks.copy()
  self.callbacks.clear()
  for cb in cbs {
    cb()
  }
  let kids = self.children.copy()
  self.children.clear()
  for kid in kids {
    kid.cancel()
  }
}

///|
/// Raises `SyncError::Cancelled` if `self` has been cancelled.
pub fn CancelToken::check(self : CancelToken) -> Unit raise SyncError {
  if self.cancelled {
    raise SyncError::Cancelled
  }
}

///|
/// Runs `body` shielded from external async cancellation signals.
pub async fn[T] uncancelable(
  body : async () -> T noraise,
  fallback~ : () -> T,
) -> T noraise + nocancel {
  capture_cancel(body, handler=fn() { fallback() })
}

///|
/// Resource-safe bracket (`acquire` -> `use_` -> `release`), guaranteeing
/// `release` runs even if `use_` raises or is cancelled.
pub async fn[R, T] bracket(
  acquire~ : async () -> R,
  release~ : async (R) -> Unit,
  use_~ : async (R) -> T,
) -> T {
  let res = acquire()
  errdefer {
    let _ = capture_cancel(
      async fn() noraise { release(res) catch { _ => () } },
      handler=fn() { () },
    )
  }
  let out = use_(res)
  let _ = capture_cancel(
    async fn() noraise { release(res) catch { _ => () } },
    handler=fn() { () },
  )
  out
}

///|
/// Synchronous resource-safe bracket.
pub fn[R, T] bracket_sync(
  acquire~ : () -> R raise,
  release~ : (R) -> Unit,
  use_~ : (R) -> T raise,
) -> T raise {
  let res = acquire()
  errdefer release(res)
  let out = use_(res)
  release(res)
  out
}

///|
/// Synchronous RAII scope helper (`with res:` / `Drop` guard) backed by MoonBit `defer`.
pub fn[R : Closable, T] with_resource(
  res : R,
  body : (R) -> T raise,
) -> T raise {
  defer res.close_sync()
  body(res)
}

///|
/// Asynchronous RAII scope helper (`async with res:`) guaranteeing
/// `close_async` runs on normal exit, raised error, or cancellation.
pub async fn[R : AsyncClosable, T] with_resource_async(
  res : R,
  body : async (R) -> T,
) -> T {
  errdefer {
    let _ = capture_cancel(
      async fn() noraise { res.close_async() catch { _ => () } },
      handler=fn() { () },
    )
  }
  let out = body(res)
  let _ = capture_cancel(
    async fn() noraise { res.close_async() catch { _ => () } },
    handler=fn() { () },
  )
  out
}
