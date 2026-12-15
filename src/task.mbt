// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Execution carrier kind for a `Task[T]`.
#derive(Eq, Debug)
pub(all) enum CarrierKind {
  Coro
  Fiber
  Thread
  Process
}

///|
pub extend CarrierKind with Eq::{equal, not_equal}

///|
pub extend CarrierKind with Debug::{to_repr}

///|
/// Structured task outcome.
#derive(Eq, Debug)
pub(all) enum Outcome[T] {
  Ok(T)
  Err(SyncError)
  Cancelled
}

///|
pub extend Outcome with Eq::{equal, not_equal}

///|
pub extend Outcome with Debug::{to_repr}

///|
/// Unified four-carrier task handle (`Coro`, `Fiber`, `Thread`, `Process`).
pub struct Task[T] {
  priv carrier_kind : CarrierKind
  priv cancel_tok : CancelToken
  priv mut outcome : Outcome[T]?
  priv waiters : Array[(Outcome[T]) -> Unit]
}

///|
pub fn[T] Task::new(
  carrier~ : CarrierKind = Coro,
  cancel_token~ : CancelToken = CancelToken::new(),
) -> Task[T] {
  {
    carrier_kind: carrier,
    cancel_tok: cancel_token,
    outcome: None,
    waiters: [],
  }
}

///|
pub fn[T] Task::carrier(self : Task[T]) -> CarrierKind {
  self.carrier_kind
}

///|
pub fn[T] Task::is_done(self : Task[T]) -> Bool {
  self.outcome is Some(_)
}

///|
pub fn[T] Task::complete(self : Task[T], out : Outcome[T]) -> Unit {
  if self.outcome is Some(_) {
    return
  }
  self.outcome = Some(out)
  let ws = self.waiters.copy()
  self.waiters.clear()
  for w in ws {
    w(out)
  }
}

///|
pub fn[T] Task::cancel(self : Task[T]) -> Unit {
  self.cancel_tok.cancel()
  self.complete(Cancelled)
}

///|
pub fn[T] Task::try_join(self : Task[T]) -> T? {
  match self.outcome {
    Some(Ok(v)) => Some(v)
    _ => None
  }
}

///|
pub fn[T] Task::join_sync(self : Task[T]) -> T raise SyncError {
  match self.outcome {
    Some(Ok(v)) => v
    Some(Err(e)) => raise e
    Some(Cancelled) => raise SyncError::Cancelled
    None => raise SyncError::Empty
  }
}

///|
pub fn[T] Task::on_done(self : Task[T]) -> Event[Outcome[T]] {
  Event::from_poll(try_poll=fn() { self.outcome }, subscribe=fn(wake) {
    match self.outcome {
      Some(out) => wake(out)
      None => self.waiters.push(wake)
    }
  })
}

///|
pub async fn[T] Task::join(self : Task[T]) -> T raise SyncError {
  match self.on_done().wait() {
    Ok(v) => v
    Err(e) => raise e
    Cancelled => raise SyncError::Cancelled
  }
}
