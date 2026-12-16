// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Cross-process zero-copy byte ring backed by `ShmArena` slots.
pub struct ShmRing {
  priv arena : ShmArena
  priv queue : Array[ShmSample]
  priv mut closed : Bool
}

///|
pub fn ShmRing::new(
  capacity~ : Int32 = 32,
  slot_bytes~ : Int32 = 4096,
) -> ShmRing raise @sync.SyncError {
  let arena = ShmArena::new(slot_count=capacity, slot_bytes~)
  { arena, queue: [], closed: false, }
}

///|
pub fn ShmRing::close(self : ShmRing) -> Unit {
  self.closed = true
}

///|
pub impl @sync.Closable for ShmRing with fn close_sync(self) {
  self.close()
}

///|
pub fn ShmRing::is_closed(self : ShmRing) -> Bool {
  self.closed
}

///|
pub fn ShmRing::len(self : ShmRing) -> Int32 {
  self.queue.length()
}

///|
pub fn ShmRing::try_push(self : ShmRing, data : BytesView) -> Bool {
  if self.closed {
    return false
  }
  try {
    let loan = self.arena.loan()
    loan.write_bytes(data)
    let sample = self.arena.publish(loan)
    self.queue.push(sample)
    true
  } catch {
    _ => false
  }
}

///|
pub fn ShmRing::try_pop(self : ShmRing) -> Bytes? {
  if self.queue.is_empty() {
    return None
  }
  let sample = self.queue.remove(0)
  let bytes = sample.read_bytes() catch { _ => b"" }
  sample.release()
  Some(bytes)
}

///|
pub fn ShmRing::as_sink(self : ShmRing) -> @sync.Sink[Bytes] {
  @sync.Sink::new(
    try_send=b => self.try_push(b[:]),
    send_sync=b => {
      if self.closed {
        raise @sync.SyncError::Closed
      }
      if !self.try_push(b[:]) {
        raise @sync.SyncError::Full
      }
    },
    close=() => self.close(),
  )
}

///|
pub fn ShmRing::as_source(self : ShmRing) -> @sync.Source[Bytes] {
  @sync.Source::new(
    try_recv=() => self.try_pop(),
    recv_sync=() => {
      match self.try_pop() {
        Some(b) => b
        None =>
          if self.closed {
            raise @sync.SyncError::Closed
          } else {
            raise @sync.SyncError::Empty
          }
      }
    },
    is_closed=() => self.closed,
  )
}

///|
/// Shared-state blackboard publishing latest typed snapshot across contexts.
pub struct Blackboard[T] {
  priv mut value : T
  priv gen : @atomic.AtomicInt64
}

///|
pub fn[T] Blackboard::new(init : T) -> Blackboard[T] {
  { value: init, gen: @atomic.AtomicInt64::new(0L), }
}

///|
pub fn[T] Blackboard::write(self : Blackboard[T], value : T) -> Int64 {
  self.value = value
  self.gen.fetch_add(1L) + 1L
}

///|
pub fn[T] Blackboard::read(self : Blackboard[T]) -> T {
  self.value
}

///|
pub fn[T] Blackboard::generation(self : Blackboard[T]) -> Int64 {
  self.gen.load()
}
