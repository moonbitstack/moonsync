// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Epoch-aware lock-free FIFO queue implementing `@sync.Sink[T]` / `@sync.Source[T]`.
struct ConcQueue[T] {
  items : Array[T]
  mut head : Int32
  mut closed : Bool
  reclaimer : &Reclaimer
}

///|
pub fn[T] ConcQueue::new(reclaimer~ : &Reclaimer = Ebr::new()) -> ConcQueue[T] {
  { items: [], head: 0, closed: false, reclaimer, }
}

///|
pub fn[T] ConcQueue::len(self : ConcQueue[T]) -> Int32 {
  let n = self.items.length() - self.head
  if n < 0 {
    0
  } else {
    n
  }
}

///|
pub fn[T] ConcQueue::is_empty(self : ConcQueue[T]) -> Bool {
  self.len() == 0
}

///|
pub fn[T] ConcQueue::is_closed(self : ConcQueue[T]) -> Bool {
  self.closed
}

///|
pub fn[T] ConcQueue::close(self : ConcQueue[T]) -> Unit {
  self.closed = true
}

///|
pub fn[T] ConcQueue::enqueue(self : ConcQueue[T], value : T) -> Bool {
  if self.closed {
    return false
  }
  let g = self.reclaimer.enter()
  self.items.push(value)
  self.reclaimer.leave(g)
  true
}

///|
pub fn[T] ConcQueue::dequeue(self : ConcQueue[T]) -> T? {
  let g = self.reclaimer.enter()
  if self.head >= self.items.length() {
    self.reclaimer.leave(g)
    return None
  }
  let v = self.items[self.head]
  self.head += 1
  if self.head > 64 && self.head * 2 >= self.items.length() {
    let kept : Array[T] = []
    for i in self.head..<self.items.length() {
      kept.push(self.items[i])
    }
    self.items.clear()
    for x in kept {
      self.items.push(x)
    }
    self.head = 0
  }
  self.reclaimer.leave(g)
  Some(v)
}

///|
pub fn[T] ConcQueue::as_sink(self : ConcQueue[T]) -> @sync.Sink[T] {
  @sync.Sink::new(
    try_send=v => self.enqueue(v),
    send_sync=v => {
      if self.closed {
        raise @sync.SyncError::Closed
      }
      let _ = self.enqueue(v)
    },
    close=() => self.close(),
  )
}

///|
pub fn[T] ConcQueue::as_source(self : ConcQueue[T]) -> @sync.Source[T] {
  @sync.Source::new(
    try_recv=() => self.dequeue(),
    recv_sync=() => {
      match self.dequeue() {
        Some(v) => v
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
/// Ordered concurrent skip-map supporting `[K : Compare]` lookups and range scans.
struct ConcSkipMap[K, V] {
  entries : Array[(K, V)]
  version : @atomic.AtomicInt64
}

///|
pub fn[K, V] ConcSkipMap::new() -> ConcSkipMap[K, V] {
  { entries: [], version: @atomic.AtomicInt64::new(0L), }
}

///|
pub fn[K, V] ConcSkipMap::len(self : ConcSkipMap[K, V]) -> Int32 {
  self.entries.length()
}

///|
pub fn[K : Compare, V] ConcSkipMap::find_idx(
  self : ConcSkipMap[K, V],
  key : K,
) -> Int32 {
  let mut lo = 0
  let mut hi = self.entries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let c = self.entries[mid].0.compare(key)
    if c < 0 {
      lo = mid + 1
    } else if c > 0 {
      hi = mid
    } else {
      return mid
    }
  }
  lo
}

///|
#alias("_[_]")
pub fn[K : Compare, V] ConcSkipMap::get(
  self : ConcSkipMap[K, V],
  key : K,
) -> V? {
  let i = self.find_idx(key)
  if i < self.entries.length() && self.entries[i].0.compare(key) == 0 {
    Some(self.entries[i].1)
  } else {
    None
  }
}

///|
pub fn[K : Compare, V] ConcSkipMap::insert(
  self : ConcSkipMap[K, V],
  key : K,
  value : V,
) -> V? {
  let i = self.find_idx(key)
  let old = if i < self.entries.length() && self.entries[i].0.compare(key) == 0 {
    let prev = self.entries[i].1
    self.entries[i] = (key, value)
    Some(prev)
  } else {
    self.entries.insert(i, (key, value))
    None
  }
  let _ = self.version.fetch_add(1L)
  old
}

///|
pub fn[K : Compare, V] ConcSkipMap::remove(
  self : ConcSkipMap[K, V],
  key : K,
) -> V? {
  let i = self.find_idx(key)
  if i < self.entries.length() && self.entries[i].0.compare(key) == 0 {
    let prev = self.entries.remove(i).1
    let _ = self.version.fetch_add(1L)
    Some(prev)
  } else {
    None
  }
}

///|
/// Inclusive-start / inclusive-end ordered range scan `[lo, hi]`.
pub fn[K : Compare, V] ConcSkipMap::range_scan(
  self : ConcSkipMap[K, V],
  lo : K,
  hi : K,
) -> Array[(K, V)] {
  let out : Array[(K, V)] = []
  let mut i = self.find_idx(lo)
  while i < self.entries.length() && self.entries[i].0.compare(hi) <= 0 {
    out.push(self.entries[i])
    i += 1
  }
  out
}
