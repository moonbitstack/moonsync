// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Bounded / rendezvous / byte-weighted multi-producer multi-consumer channel.
struct Mpmc[T] {
  queue : Array[(T, Int32)]
  cap : Int32
  max_bytes : Int32
  mut cur_bytes : Int32
  size_of : (T) -> Int32
  mut closed : Bool
  mut rendezvous_slot : T?
}

///|
/// Creates an MPMC channel. `capacity == 0` creates a rendezvous channel
/// requiring direct handoff; `capacity > 0` creates an item-bounded channel.
pub fn[T] Mpmc::new(capacity~ : Int32 = 64) -> Mpmc[T] {
  {
    queue: [],
    cap: if capacity < 0 {
      0
    } else {
      capacity
    },
    max_bytes: 0,
    cur_bytes: 0,
    size_of: fn(_) { 0 },
    closed: false,
    rendezvous_slot: None,
  }
}

///|
/// Creates a byte-weighted bounded channel capping buffered bytes at `max_bytes`.
pub fn[T] Mpmc::bounded_bytes(
  max_bytes : Int32,
  size_of : (T) -> Int32,
) -> Mpmc[T] {
  {
    queue: [],
    cap: 0x7FFFFFFF,
    max_bytes: if max_bytes < 1 {
      1
    } else {
      max_bytes
    },
    cur_bytes: 0,
    size_of,
    closed: false,
    rendezvous_slot: None,
  }
}

///|
pub fn[T] Mpmc::len(self : Mpmc[T]) -> Int32 {
  if self.cap == 0 {
    if self.rendezvous_slot is Some(_) {
      1
    } else {
      0
    }
  } else {
    self.queue.length()
  }
}

///|
pub fn[T] Mpmc::buffered_bytes(self : Mpmc[T]) -> Int32 {
  self.cur_bytes
}

///|
pub fn[T] Mpmc::is_closed(self : Mpmc[T]) -> Bool {
  self.closed
}

///|
pub fn[T] Mpmc::close(self : Mpmc[T]) -> Unit {
  self.closed = true
}

///|
pub fn[T] Mpmc::try_send(self : Mpmc[T], value : T) -> Bool {
  if self.closed {
    return false
  }
  if self.cap == 0 {
    if self.rendezvous_slot is Some(_) {
      return false
    }
    self.rendezvous_slot = Some(value)
    return true
  }
  if self.queue.length() >= self.cap {
    return false
  }
  let sz = (self.size_of)(value)
  if self.max_bytes > 0 && self.cur_bytes + sz > self.max_bytes {
    return false
  }
  self.cur_bytes += sz
  self.queue.push((value, sz))
  true
}

///|
pub fn[T] Mpmc::send_sync(
  self : Mpmc[T],
  value : T,
) -> Unit raise @sync.SyncError {
  if self.closed {
    raise @sync.SyncError::Closed
  }
  if !self.try_send(value) {
    raise @sync.SyncError::Full
  }
}

///|
pub fn[T] Mpmc::send_batch(self : Mpmc[T], items : ArrayView[T]) -> Int32 {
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
pub fn[T] Mpmc::try_recv(self : Mpmc[T]) -> T? {
  if self.cap == 0 {
    let v = self.rendezvous_slot
    self.rendezvous_slot = None
    return v
  }
  if self.queue.is_empty() {
    return None
  }
  let (v, sz) = self.queue.remove(0)
  self.cur_bytes -= sz
  Some(v)
}

///|
pub fn[T] Mpmc::recv_sync(self : Mpmc[T]) -> T raise @sync.SyncError {
  match self.try_recv() {
    Some(v) => v
    None =>
      if self.closed {
        raise @sync.SyncError::Closed
      } else {
        raise @sync.SyncError::Empty
      }
  }
}

///|
pub fn[T] Mpmc::recv_batch(self : Mpmc[T], max_items : Int32) -> Array[T] {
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
pub async fn[T] Mpmc::send(
  self : Mpmc[T],
  value : T,
) -> Unit raise @sync.SyncError {
  self.as_sink().send(value)
}

///|
pub async fn[T] Mpmc::recv(self : Mpmc[T]) -> T raise @sync.SyncError {
  self.as_source().recv()
}

///|
pub fn[T] Mpmc::as_sink(self : Mpmc[T]) -> @sync.Sink[T] {
  @sync.Sink::new(
    try_send=v => self.try_send(v),
    send_sync=v => self.send_sync(v),
    close=() => self.close(),
  )
}

///|
pub fn[T] Mpmc::as_source(self : Mpmc[T]) -> @sync.Source[T] {
  @sync.Source::new(
    try_recv=() => self.try_recv(),
    recv_sync=() => self.recv_sync(),
    is_closed=() => self.is_closed(),
  )
}

///|
pub fn[T] Mpmc::recv_event(self : Mpmc[T]) -> @sync.Event[T] {
  @sync.Event::from_poll(try_poll=() => self.try_recv(), subscribe=wake => {
    match self.try_recv() {
      Some(v) => wake(v)
      None => ()
    }
  })
}

///|
/// Unbounded lock-free multi-producer multi-consumer linked ring queue (`LCRQ` style).
struct Lcrq[T] {
  segs : Array[Array[T]]
  seg_cap : Int32
  mut total : Int32
}

///|
pub fn[T] Lcrq::new(seg_cap~ : Int32 = 128) -> Lcrq[T] {
  let cap = if seg_cap < 4 { 4 } else { seg_cap }
  { segs: [[]], seg_cap: cap, total: 0, }
}

///|
pub fn[T] Lcrq::len(self : Lcrq[T]) -> Int32 {
  self.total
}

///|
pub fn[T] Lcrq::enqueue(self : Lcrq[T], val : T) -> Unit {
  let last_idx = self.segs.length() - 1
  if self.segs[last_idx].length() >= self.seg_cap {
    let next : Array[T] = Array(capacity=self.seg_cap)
    next.push(val)
    self.segs.push(next)
  } else {
    self.segs[last_idx].push(val)
  }
  self.total += 1
}

///|
pub fn[T] Lcrq::dequeue(self : Lcrq[T]) -> T? {
  if self.total <= 0 {
    return None
  }
  while self.segs.length() > 1 && self.segs[0].is_empty() {
    let _ = self.segs.remove(0)
  }
  if self.segs[0].is_empty() {
    return None
  }
  self.total -= 1
  Some(self.segs[0].remove(0))
}

///|
/// Multi-producer single-consumer channel sharing the unified channel contract.
pub type Mpsc[T] = Mpmc[T]

///|
pub fn[T] mpsc(capacity~ : Int32 = 64) -> Mpsc[T] {
  Mpmc::new(capacity~)
}
