// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn pow2_cap(n : Int32) -> Int32 {
  let mut p = 2
  while p < n {
    p = p * 2
  }
  p
}

///|
/// Cache-padded single-producer / single-consumer lock-free ring channel.
pub struct Spsc[T] {
  priv buf : Array[T?]
  priv mask : Int32
  priv head : @atomic.CachePadded[@atomic.AtomicInt64]
  priv tail : @atomic.CachePadded[@atomic.AtomicInt64]
  priv closed : @atomic.AtomicBool
}

///|
pub fn[T] Spsc::new(capacity~ : Int32 = 64) -> Spsc[T] {
  let cap = pow2_cap(if capacity < 2 { 2 } else { capacity })
  {
    buf: Array::make(cap, None),
    mask: cap - 1,
    head: @atomic.CachePadded::new(@atomic.AtomicInt64::new(0L)),
    tail: @atomic.CachePadded::new(@atomic.AtomicInt64::new(0L)),
    closed: @atomic.AtomicBool::new(false),
  }
}

///|
pub fn[T] Spsc::capacity(self : Spsc[T]) -> Int32 {
  self.buf.length()
}

///|
pub fn[T] Spsc::len(self : Spsc[T]) -> Int32 {
  let d = self.tail.get().load() - self.head.get().load()
  if d < 0L {
    0
  } else {
    d.to_int()
  }
}

///|
pub fn[T] Spsc::is_closed(self : Spsc[T]) -> Bool {
  self.closed.load()
}

///|
pub fn[T] Spsc::close(self : Spsc[T]) -> Unit {
  self.closed.store(true)
}

///|
pub fn[T] Spsc::try_send(self : Spsc[T], value : T) -> Bool {
  if self.closed.load() {
    return false
  }
  let t = self.tail.get().load()
  let h = self.head.get().load(ord=Acquire)
  if t - h >= self.buf.length().to_int64() {
    return false
  }
  self.buf[(t & self.mask.to_int64()).to_int()] = Some(value)
  self.tail.get().store(t + 1L, ord=Release)
  true
}

///|
pub fn[T] Spsc::send_sync(
  self : Spsc[T],
  value : T,
) -> Unit raise @sync.SyncError {
  if self.closed.load() {
    raise @sync.SyncError::Closed
  }
  if !self.try_send(value) {
    raise @sync.SyncError::Full
  }
}

///|
pub fn[T] Spsc::try_recv(self : Spsc[T]) -> T? {
  let h = self.head.get().load()
  let t = self.tail.get().load(ord=Acquire)
  if h >= t {
    return None
  }
  let idx = (h & self.mask.to_int64()).to_int()
  let val = self.buf[idx]
  self.buf[idx] = None
  self.head.get().store(h + 1L, ord=Release)
  val
}

///|
pub fn[T] Spsc::send_batch(self : Spsc[T], items : ArrayView[T]) -> Int32 {
  let mut sent = 0
  for item in items {
    if self.try_send(item) {
      sent += 1
    } else {
      break
    }
  }
  sent
}

///|
pub fn[T] Spsc::recv_batch(self : Spsc[T], max_items : Int32) -> Array[T] {
  let out : Array[T] = []
  for _ in 0..<max_items {
    match self.try_recv() {
      Some(v) => out.push(v)
      None => break
    }
  }
  out
}

///|
pub fn[T] Spsc::as_sink(self : Spsc[T]) -> @sync.Sink[T] {
  @sync.Sink::new(
    try_send=v => self.try_send(v),
    send_sync=v => self.send_sync(v),
    close=() => self.close(),
  )
}

///|
pub fn[T] Spsc::as_source(self : Spsc[T]) -> @sync.Source[T] {
  @sync.Source::new(
    try_recv=() => self.try_recv(),
    recv_sync=() => {
      match self.try_recv() {
        Some(v) => v
        None =>
          if self.is_closed() {
            raise @sync.SyncError::Closed
          } else {
            raise @sync.SyncError::Empty
          }
      }
    },
    is_closed=() => self.is_closed(),
  )
}

///|
pub fn[T] Spsc::recv_event(self : Spsc[T]) -> @sync.Event[T] {
  @sync.Event::from_poll(try_poll=() => self.try_recv(), subscribe=wake => {
    match self.try_recv() {
      Some(v) => wake(v)
      None => ()
    }
  })
}
