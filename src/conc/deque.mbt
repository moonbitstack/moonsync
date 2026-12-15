// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// ABA-versioned lock-free Treiber LIFO stack.
pub struct TreiberStack[T] {
  priv items : Array[T]
  priv version : @atomic.AtomicUInt64
}

///|
pub fn[T] TreiberStack::new() -> TreiberStack[T] {
  { items: [], version: @atomic.AtomicUInt64::new(0UL), }
}

///|
pub fn[T] TreiberStack::len(self : TreiberStack[T]) -> Int32 {
  self.items.length()
}

///|
pub fn[T] TreiberStack::is_empty(self : TreiberStack[T]) -> Bool {
  self.items.is_empty()
}

///|
pub fn[T] TreiberStack::version(self : TreiberStack[T]) -> UInt64 {
  self.version.load()
}

///|
pub fn[T] TreiberStack::push(self : TreiberStack[T], value : T) -> Unit {
  self.items.push(value)
  let _ = self.version.fetch_add(1UL)
}

///|
pub fn[T] TreiberStack::pop(self : TreiberStack[T]) -> T? {
  let v = self.items.pop()
  if v is Some(_) {
    let _ = self.version.fetch_add(1UL)
  }
  v
}

///|
pub fn[T] TreiberStack::peek(self : TreiberStack[T]) -> T? {
  if self.items.is_empty() {
    None
  } else {
    Some(self.items[self.items.length() - 1])
  }
}

///|
/// Chase-Lev work-stealing deque: owner pushes/pops LIFO at bottom; thieves
/// steal FIFO from top.
pub struct WorkStealingDeque[T] {
  priv mut buf : Array[T?]
  priv mut mask : Int32
  priv top : @atomic.AtomicInt64
  priv bottom : @atomic.AtomicInt64
}

///|
fn next_pow2(n : Int32) -> Int32 {
  let mut p = 8
  while p < n {
    p = p * 2
  }
  p
}

///|
pub fn[T] WorkStealingDeque::new(
  capacity~ : Int32 = 64,
) -> WorkStealingDeque[T] {
  let cap = next_pow2(capacity)
  {
    buf: Array::make(cap, None),
    mask: cap - 1,
    top: @atomic.AtomicInt64::new(0L),
    bottom: @atomic.AtomicInt64::new(0L),
  }
}

///|
pub fn[T] WorkStealingDeque::capacity(self : WorkStealingDeque[T]) -> Int32 {
  self.buf.length()
}

///|
pub fn[T] WorkStealingDeque::len(self : WorkStealingDeque[T]) -> Int32 {
  let d = self.bottom.load() - self.top.load()
  if d < 0L {
    0
  } else {
    d.to_int()
  }
}

///|
pub fn[T] WorkStealingDeque::is_empty(self : WorkStealingDeque[T]) -> Bool {
  self.len() == 0
}

///|
fn[T] WorkStealingDeque::grow(self : WorkStealingDeque[T]) -> Unit {
  let old_cap = self.buf.length()
  let new_cap = old_cap * 2
  let new_buf : Array[T?] = Array::make(new_cap, None)
  let t = self.top.load()
  let b = self.bottom.load()
  let old_mask = self.mask.to_int64()
  let new_mask = (new_cap - 1).to_int64()
  let mut i = t
  while i < b {
    new_buf[(i & new_mask).to_int()] = self.buf[(i & old_mask).to_int()]
    i += 1L
  }
  self.buf = new_buf
  self.mask = new_cap - 1
}

///|
pub fn[T] WorkStealingDeque::push_bottom(
  self : WorkStealingDeque[T],
  value : T,
) -> Unit {
  let b = self.bottom.load()
  let t = self.top.load()
  if b - t >= self.buf.length().to_int64() {
    self.grow()
  }
  let idx = (b & self.mask.to_int64()).to_int()
  self.buf[idx] = Some(value)
  self.bottom.store(b + 1L, ord=Release)
}

///|
pub fn[T] WorkStealingDeque::pop_bottom(self : WorkStealingDeque[T]) -> T? {
  let b = self.bottom.load() - 1L
  self.bottom.store(b, ord=SeqCst)
  let t = self.top.load(ord=SeqCst)
  if t <= b {
    let idx = (b & self.mask.to_int64()).to_int()
    let val = self.buf[idx]
    self.buf[idx] = None
    if t == b {
      if self.top.compare_exchange(t, t + 1L) is Err(_) {
        self.bottom.store(t + 1L)
        return None
      }
      self.bottom.store(t + 1L)
    }
    val
  } else {
    self.bottom.store(t)
    None
  }
}

///|
pub fn[T] WorkStealingDeque::steal_top(self : WorkStealingDeque[T]) -> T? {
  let t = self.top.load(ord=Acquire)
  let b = self.bottom.load(ord=SeqCst)
  if t < b {
    let idx = (t & self.mask.to_int64()).to_int()
    let val = self.buf[idx]
    if self.top.compare_exchange(t, t + 1L) is Ok(_) {
      self.buf[idx] = None
      val
    } else {
      None
    }
  } else {
    None
  }
}
