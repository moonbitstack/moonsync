// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Single-shot value handoff channel (`OneshotTx` / `OneshotRx`).
priv struct OneshotState[T] {
  mut value : T?
  mut closed : Bool
}

///|
pub struct OneshotTx[T] {
  priv state : OneshotState[T]
  priv mut sent : Bool
}

///|
pub struct OneshotRx[T] {
  priv state : OneshotState[T]
}

///|
pub fn[T] oneshot() -> (OneshotTx[T], OneshotRx[T]) {
  let state : OneshotState[T] = { value: None, closed: false, }
  ({ state, sent: false, }, { state, })
}

///|
pub fn[T] OneshotTx::send(self : OneshotTx[T], value : T) -> Bool {
  if self.sent || self.state.closed {
    return false
  }
  self.sent = true
  self.state.value = Some(value)
  true
}

///|
pub fn[T] OneshotTx::close(self : OneshotTx[T]) -> Unit {
  self.state.closed = true
}

///|
pub fn[T] OneshotRx::try_recv(self : OneshotRx[T]) -> T? {
  let v = self.state.value
  self.state.value = None
  v
}

///|
pub fn[T] OneshotRx::recv_sync(self : OneshotRx[T]) -> T raise @sync.SyncError {
  match self.try_recv() {
    Some(v) => v
    None =>
      if self.state.closed {
        raise @sync.SyncError::Closed
      } else {
        raise @sync.SyncError::Empty
      }
  }
}

///|
pub fn[T] OneshotRx::to_event(self : OneshotRx[T]) -> @sync.Event[T] {
  @sync.Event::from_poll(try_poll=() => self.try_recv(), subscribe=wake => {
    match self.try_recv() {
      Some(v) => wake(v)
      None => ()
    }
  })
}

///|
/// Latest-value broadcast state (`Watch`), where subscribers track version bumps.
pub struct Watch[T] {
  priv mut value : T
  priv mut ver : Int64
}

///|
pub struct WatchRx[T] {
  priv src : Watch[T]
  priv mut seen_ver : Int64
}

///|
pub fn[T] Watch::new(init : T) -> Watch[T] {
  { value: init, ver: 0L, }
}

///|
pub fn[T] Watch::version(self : Watch[T]) -> Int64 {
  self.ver
}

///|
pub fn[T] Watch::borrow(self : Watch[T]) -> T {
  self.value
}

///|
pub fn[T] Watch::send(self : Watch[T], value : T) -> Unit {
  self.value = value
  self.ver += 1L
}

///|
pub fn[T] Watch::subscribe(self : Watch[T]) -> WatchRx[T] {
  { src: self, seen_ver: self.ver, }
}

///|
pub fn[T] WatchRx::borrow(self : WatchRx[T]) -> T {
  self.src.value
}

///|
pub fn[T] WatchRx::has_changed(self : WatchRx[T]) -> Bool {
  self.src.ver != self.seen_ver
}

///|
pub fn[T] WatchRx::changed(self : WatchRx[T]) -> T? {
  if self.src.ver != self.seen_ver {
    self.seen_ver = self.src.ver
    Some(self.src.value)
  } else {
    None
  }
}

///|
/// Multi-subscriber bounded broadcast bus with configurable `replay` history.
pub struct Broadcast[T] {
  priv items : Array[(Int64, T)]
  priv cap : Int32
  priv replay : Int32
  priv mut next_seq : Int64
  priv mut closed : Bool
}

///|
pub struct BroadcastRx[T] {
  priv bus : Broadcast[T]
  priv mut cursor : Int64
}

///|
pub fn[T] Broadcast::new(capacity : Int32, replay~ : Int32 = 0) -> Broadcast[T] {
  let cap = if capacity < 1 { 1 } else { capacity }
  let rep = if replay < 0 { 0 } else if replay > cap { cap } else { replay }
  { items: [], cap, replay: rep, next_seq: 0L, closed: false, }
}

///|
pub fn[T] Broadcast::close(self : Broadcast[T]) -> Unit {
  self.closed = true
}

///|
pub fn[T] Broadcast::send(self : Broadcast[T], value : T) -> Int64 {
  if self.closed {
    return -1L
  }
  let seq = self.next_seq
  self.next_seq += 1L
  if self.items.length() >= self.cap {
    let _ = self.items.remove(0)
  }
  self.items.push((seq, value))
  seq
}

///|
pub fn[T] Broadcast::subscribe(self : Broadcast[T]) -> BroadcastRx[T] {
  let start = self.next_seq - self.replay.to_int64()
  { bus: self, cursor: if start < 0L { 0L } else { start }, }
}

///|
/// Receives the next unseen item, or raises `SyncError::Empty` / `Closed` /
/// `IpcFault("lagged")` if older items were evicted before this subscriber read.
pub fn[T] BroadcastRx::try_recv(self : BroadcastRx[T]) -> T? {
  if self.bus.items.is_empty() {
    return None
  }
  let oldest_seq = self.bus.items[0].0
  if self.cursor < oldest_seq {
    self.cursor = oldest_seq
  }
  for pair in self.bus.items {
    if pair.0 == self.cursor {
      self.cursor += 1L
      return Some(pair.1)
    }
  }
  None
}

///|
pub fn[T] BroadcastRx::lagged(self : BroadcastRx[T]) -> Int64 {
  if self.bus.items.is_empty() {
    return 0L
  }
  let oldest_seq = self.bus.items[0].0
  if self.cursor < oldest_seq {
    oldest_seq - self.cursor
  } else {
    0L
  }
}
