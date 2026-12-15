// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Optimistic sequence lock (odd version = write in progress, even = stable).
pub struct SeqLock[T] {
  priv mut value : T
  priv seq : @atomic.AtomicInt64
}

///|
pub fn[T] SeqLock::new(value : T) -> SeqLock[T] {
  { value, seq: @atomic.AtomicInt64::new(0L), }
}

///|
pub fn[T] SeqLock::version(self : SeqLock[T]) -> Int64 {
  self.seq.load()
}

///|
pub fn[T] SeqLock::write(self : SeqLock[T], value : T) -> Unit {
  let s = self.seq.load()
  self.seq.store(s + 1L, ord=Release)
  self.value = value
  self.seq.store(s + 2L, ord=Release)
}

///|
pub fn[T] SeqLock::read_consistent(self : SeqLock[T]) -> T {
  while true {
    let s1 = self.seq.load(ord=Acquire)
    if (s1 & 1L) != 0L {
      @atomic.spin_hint()
      continue
    }
    let v = self.value
    let s2 = self.seq.load(ord=Acquire)
    if s1 == s2 {
      return v
    }
  }
  self.value
}

///|
/// Wait-free 3-slot triple buffer for decoupled producer/render snapshot handoff.
pub struct TripleBuffer[T] {
  priv slots : Array[T]
  priv mut back : Int32
  priv mut middle : Int32
  priv mut front : Int32
  priv dirty : @atomic.AtomicBool
}

///|
pub fn[T] TripleBuffer::new(init : T) -> TripleBuffer[T] {
  {
    slots: [init, init, init],
    back: 0,
    middle: 1,
    front: 2,
    dirty: @atomic.AtomicBool::new(false),
  }
}

///|
pub fn[T] TripleBuffer::has_update(self : TripleBuffer[T]) -> Bool {
  self.dirty.load()
}

///|
pub fn[T] TripleBuffer::publish(self : TripleBuffer[T], value : T) -> Unit {
  self.slots[self.back] = value
  let tmp = self.back
  self.back = self.middle
  self.middle = tmp
  self.dirty.store(true, ord=Release)
}

///|
pub fn[T] TripleBuffer::read(self : TripleBuffer[T]) -> T {
  if self.dirty.swap(false, ord=AcqRel) {
    let tmp = self.front
    self.front = self.middle
    self.middle = tmp
  }
  self.slots[self.front]
}

///|
/// Read-Copy-Update cell with generation tracking.
pub struct RcuCell[T] {
  priv mut value : T
  priv gen : @atomic.AtomicInt64
}

///|
pub fn[T] RcuCell::new(value : T) -> RcuCell[T] {
  { value, gen: @atomic.AtomicInt64::new(0L), }
}

///|
pub fn[T] RcuCell::generation(self : RcuCell[T]) -> Int64 {
  self.gen.load()
}

///|
pub fn[T] RcuCell::read(self : RcuCell[T]) -> T {
  self.value
}

///|
pub fn[T] RcuCell::update(self : RcuCell[T], f : (T) -> T) -> Int64 {
  self.value = f(self.value)
  self.gen.fetch_add(1L) + 1L
}
