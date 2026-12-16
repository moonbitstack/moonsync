// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Counting semaphore with bounded or unbounded permits.
pub struct Semaphore {
  priv permits : @atomic.AtomicInt
}

///|
pub fn Semaphore::new(permits : Int32) -> Semaphore {
  { permits: @atomic.AtomicInt::new(if permits < 0 { 0 } else { permits }), }
}

///|
pub fn Semaphore::available(self : Semaphore) -> Int32 {
  self.permits.load()
}

///|
pub fn Semaphore::try_acquire(self : Semaphore, n~ : Int32 = 1) -> Bool {
  if n <= 0 {
    return true
  }
  let cur = self.permits.load()
  if cur < n {
    return false
  }
  self.permits.compare_exchange(cur, cur - n) is Ok(_)
}

///|
pub fn Semaphore::acquire_sync(
  self : Semaphore,
  n~ : Int32 = 1,
) -> Unit raise @sync.SyncError {
  if !self.try_acquire(n~) {
    raise @sync.SyncError::Timeout
  }
}

///|
pub fn Semaphore::release(self : Semaphore, n~ : Int32 = 1) -> Unit {
  if n > 0 {
    let _ = self.permits.fetch_add(n)
  }
}

///|
/// Reusable C++20-style barrier with optional `on_phase_complete` completion
/// callback executed once per generation when the final party arrives.
pub struct Barrier {
  priv mut parties : Int32
  priv mut arrived : Int32
  priv mut gen : Int64
  priv on_phase_complete : (() -> Unit)?
}

///|
pub fn Barrier::new(
  parties : Int32,
  on_phase_complete? : () -> Unit,
) -> Barrier {
  let p = if parties < 1 { 1 } else { parties }
  { parties: p, arrived: 0, gen: 0L, on_phase_complete, }
}

///|
pub fn Barrier::generation(self : Barrier) -> Int64 {
  self.gen
}

///|
pub fn Barrier::waiting(self : Barrier) -> Int32 {
  self.arrived
}

///|
/// Records arrival at the barrier; returns `true` for the completing party.
pub fn Barrier::arrive_and_wait_sync(self : Barrier) -> Bool {
  self.arrived += 1
  if self.arrived >= self.parties {
    self.arrived = 0
    self.gen += 1L
    match self.on_phase_complete {
      Some(cb) => cb()
      None => ()
    }
    true
  } else {
    false
  }
}

///|
/// Decrements expected party count (C++20 `arrive_and_drop`), completing the
/// phase if remaining arrivals now satisfy the reduced threshold.
pub fn Barrier::arrive_and_drop(self : Barrier) -> Bool {
  if self.parties > 1 {
    self.parties -= 1
  }
  if self.arrived >= self.parties {
    self.arrived = 0
    self.gen += 1L
    match self.on_phase_complete {
      Some(cb) => cb()
      None => ()
    }
    true
  } else {
    false
  }
}

///|
/// Go-style counter wait-group.
pub struct WaitGroup {
  priv count : @atomic.AtomicInt
}

///|
pub fn WaitGroup::new() -> WaitGroup {
  { count: @atomic.AtomicInt::new(0), }
}

///|
pub fn WaitGroup::add(self : WaitGroup, delta : Int32) -> Unit {
  let _ = self.count.fetch_add(delta)
}

///|
pub fn WaitGroup::done(self : WaitGroup) -> Unit {
  let _ = self.count.fetch_sub(1)
}

///|
pub fn WaitGroup::count(self : WaitGroup) -> Int32 {
  self.count.load()
}

///|
pub fn WaitGroup::is_zero(self : WaitGroup) -> Bool {
  self.count.load() <= 0
}

///|
pub fn WaitGroup::wait_sync(self : WaitGroup) -> Unit raise @sync.SyncError {
  if self.count.load() > 0 {
    raise @sync.SyncError::Timeout
  }
}

///|
/// One-shot countdown latch (C++20 `std::latch`).
pub struct Latch {
  priv count : @atomic.AtomicInt
}

///|
pub fn Latch::new(count : Int32) -> Latch {
  { count: @atomic.AtomicInt::new(if count < 0 { 0 } else { count }), }
}

///|
pub fn Latch::count_down(self : Latch, n~ : Int32 = 1) -> Unit {
  let cur = self.count.load()
  let next = if cur - n < 0 { 0 } else { cur - n }
  self.count.store(next)
}

///|
pub fn Latch::is_ready(self : Latch) -> Bool {
  self.count.load() == 0
}

///|
pub fn Latch::try_wait(self : Latch) -> Bool {
  self.is_ready()
}

///|
/// Graceful shutdown drain gate: rejects new `enter()` after `close()`,
/// reporting `is_drained()` once active count hits zero.
pub struct Drain {
  priv active : @atomic.AtomicInt
  priv closed : @atomic.AtomicBool
}

///|
pub fn Drain::new() -> Drain {
  { active: @atomic.AtomicInt::new(0), closed: @atomic.AtomicBool::new(false), }
}

///|
pub fn Drain::enter(self : Drain) -> Bool {
  if self.closed.load() {
    return false
  }
  let _ = self.active.fetch_add(1)
  true
}

///|
pub fn Drain::leave(self : Drain) -> Unit {
  let _ = self.active.fetch_sub(1)
}

///|
pub fn Drain::close(self : Drain) -> Unit {
  self.closed.store(true)
}

///|
pub impl @sync.Closable for Drain with fn close_sync(self) {
  self.close()
}

///|
pub fn Drain::is_drained(self : Drain) -> Bool {
  self.closed.load() && self.active.load() <= 0
}

///|
/// Single-assignment thread-safe cell.
pub struct OnceCell[T] {
  priv mut val : T?
}

///|
pub fn[T] OnceCell::new() -> OnceCell[T] {
  { val: None, }
}

///|
pub fn[T] OnceCell::is_initialized(self : OnceCell[T]) -> Bool {
  self.val is Some(_)
}

///|
pub fn[T] OnceCell::get(self : OnceCell[T]) -> T? {
  self.val
}

///|
pub fn[T] OnceCell::set(self : OnceCell[T], value : T) -> Bool {
  if self.val is Some(_) {
    false
  } else {
    self.val = Some(value)
    true
  }
}

///|
pub fn[T] OnceCell::get_or_init(self : OnceCell[T], init : () -> T) -> T {
  match self.val {
    Some(v) => v
    None => {
      let v = init()
      self.val = Some(v)
      v
    }
  }
}

///|
/// Lazy-initialized value evaluated on first `get()`.
pub struct LazyLock[T] {
  priv cell : OnceCell[T]
  priv init : () -> T
}

///|
pub fn[T] LazyLock::new(init : () -> T) -> LazyLock[T] {
  { cell: OnceCell::new(), init, }
}

///|
pub fn[T] LazyLock::is_initialized(self : LazyLock[T]) -> Bool {
  self.cell.is_initialized()
}

///|
pub fn[T] LazyLock::get(self : LazyLock[T]) -> T {
  self.cell.get_or_init(self.init)
}

///|
/// Stateless singleflight request coalescing group (`FlightGroup`).
pub struct FlightGroup[K, V] {
  priv inflight : Map[K, V]
}

///|
pub fn[K : Hash + Eq, V] FlightGroup::new() -> FlightGroup[K, V] {
  { inflight: Map([]), }
}

///|
pub fn[K, V] FlightGroup::in_flight_count(self : FlightGroup[K, V]) -> Int32 {
  self.inflight.length()
}

///|
pub fn[K : Hash + Eq, V] FlightGroup::do_sync(
  self : FlightGroup[K, V],
  key : K,
  f : () -> V,
) -> (V, Bool) {
  match self.inflight.get(key) {
    Some(v) => (v, true)
    None => {
      let v = f()
      self.inflight.set(key, v)
      (v, false)
    }
  }
}

///|
/// Key-coalescing batch loader (`DataLoader` / Haxl pattern).
pub struct BatchGather[K, V] {
  priv max_batch : Int32
  priv pending : Array[K]
  priv loader : (ArrayView[K]) -> Array[V]
}

///|
pub fn[K, V] BatchGather::new(
  max_batch : Int32,
  loader : (ArrayView[K]) -> Array[V],
) -> BatchGather[K, V] {
  { max_batch: if max_batch < 1 { 1 } else { max_batch }, pending: [], loader, }
}

///|
pub fn[K, V] BatchGather::enqueue(self : BatchGather[K, V], key : K) -> Int32 {
  self.pending.push(key)
  self.pending.length()
}

///|
pub fn[K, V] BatchGather::flush(self : BatchGather[K, V]) -> Array[V] {
  if self.pending.is_empty() {
    return []
  }
  let out : Array[V] = []
  let mut i = 0
  while i < self.pending.length() {
    let end = if i + self.max_batch < self.pending.length() {
      i + self.max_batch
    } else {
      self.pending.length()
    }
    let chunk = (self.loader)(self.pending[i:end])
    for v in chunk {
      out.push(v)
    }
    i = end
  }
  self.pending.clear()
  out
}
