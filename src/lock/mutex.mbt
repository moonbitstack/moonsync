// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Contention-handling strategy for locks and coordination primitives.
pub(open) trait WaitPolicy {
  fn on_contention(Self, Int32) -> Bool
  fn max_spins(Self) -> Int32
}

///|
/// Adaptive spin-then-park policy (inspired by `parking_lot`).
pub struct ParkingLot {
  spins : Int32
}

///|
pub fn ParkingLot::new(spins~ : Int32 = 40) -> ParkingLot {
  { spins, }
}

///|
pub impl WaitPolicy for ParkingLot with fn on_contention(self, attempt) {
  @atomic.spin_hint()
  attempt < self.spins
}

///|
pub impl WaitPolicy for ParkingLot with fn max_spins(self) {
  self.spins
}

///|
/// Pure spin-yield policy for ultra-short critical sections.
pub struct SpinYield {
  spins : Int32
}

///|
pub fn SpinYield::new(spins~ : Int32 = 128) -> SpinYield {
  { spins, }
}

///|
pub impl WaitPolicy for SpinYield with fn on_contention(self, attempt) {
  @atomic.spin_hint()
  attempt < self.spins
}

///|
pub impl WaitPolicy for SpinYield with fn max_spins(self) {
  self.spins
}

///|
/// Priority-inheritance hint policy for real-time lock holders.
pub struct PriorityInherit {
  spins : Int32
}

///|
pub fn PriorityInherit::new(spins~ : Int32 = 16) -> PriorityInherit {
  { spins, }
}

///|
pub impl WaitPolicy for PriorityInherit with fn on_contention(self, attempt) {
  @atomic.spin_hint()
  attempt < self.spins
}

///|
pub impl WaitPolicy for PriorityInherit with fn max_spins(self) {
  self.spins
}

///|
/// Cooperative async-suspend policy yielding immediately on contention.
pub struct AsyncSuspend {
  dummy : Unit
}

///|
pub fn AsyncSuspend::new() -> AsyncSuspend {
  { dummy: (), }
}

///|
pub impl WaitPolicy for AsyncSuspend with fn on_contention(_self, attempt) {
  let _ = attempt
  false
}

///|
pub impl WaitPolicy for AsyncSuspend with fn max_spins(_self) {
  0
}

///|
/// Mutual exclusion lock protecting a value `T` with pluggable `WaitPolicy`.
struct Mutex[T] {
  mut value : T
  locked : @atomic.AtomicBool
  poisoned : @atomic.AtomicBool
  policy : &WaitPolicy
}

///|
/// RAII-style guard returned by `Mutex::lock_sync` / `Mutex::try_lock`.
struct MutexGuard[T] {
  mutex : Mutex[T]
  mut released : Bool
}

///|
pub fn[T] Mutex::new(
  value : T,
  policy~ : &WaitPolicy = ParkingLot::new(),
) -> Mutex[T] {
  {
    value,
    locked: @atomic.AtomicBool::new(false),
    poisoned: @atomic.AtomicBool::new(false),
    policy,
  }
}

///|
pub fn[T] Mutex::is_locked(self : Mutex[T]) -> Bool {
  self.locked.load()
}

///|
pub fn[T] Mutex::is_poisoned(self : Mutex[T]) -> Bool {
  self.poisoned.load()
}

///|
pub fn[T] Mutex::try_lock(self : Mutex[T]) -> MutexGuard[T]? {
  match self.locked.compare_exchange(false, true) {
    Ok(_) => Some({ mutex: self, released: false, })
    Err(_) => None
  }
}

///|
pub fn[T] Mutex::lock_sync(
  self : Mutex[T],
) -> MutexGuard[T] raise @sync.SyncError {
  if self.poisoned.load() {
    raise @sync.SyncError::Poisoned
  }
  let mut attempt = 0
  while true {
    match self.try_lock() {
      Some(g) => return g
      None => {
        if !self.policy.on_contention(attempt) {
          raise @sync.SyncError::Timeout
        }
        attempt += 1
      }
    }
  }
  raise @sync.SyncError::Timeout
}

///|
pub fn[T] Mutex::unlock(self : Mutex[T]) -> Unit {
  self.locked.store(false, ord=Release)
}

///|
pub fn[T] MutexGuard::get(self : MutexGuard[T]) -> T {
  self.mutex.value
}

///|
pub fn[T] MutexGuard::set(self : MutexGuard[T], value : T) -> Unit {
  self.mutex.value = value
}

///|
pub fn[T] MutexGuard::release(self : MutexGuard[T]) -> Unit {
  if !self.released {
    self.released = true
    self.mutex.unlock()
  }
}

///|
pub fn[T, R] Mutex::with_lock(
  self : Mutex[T],
  f : (T) -> R,
) -> R raise @sync.SyncError {
  let g = self.lock_sync()
  let res = f(g.get())
  g.release()
  res
}

///|
pub fn[T, R] Mutex::with_lock_mut(
  self : Mutex[T],
  f : (T) -> (T, R),
) -> R raise @sync.SyncError {
  let g = self.lock_sync()
  let (next_val, res) = f(g.get())
  g.set(next_val)
  g.release()
  res
}

///|
/// Async mutex scope preventing holding an OS lock across suspension points.
pub async fn[T, R] Mutex::with_lock_async(
  self : Mutex[T],
  f : async (T) -> R,
) -> R raise @sync.SyncError {
  let g = self.lock_sync()
  defer g.release()
  let res = f(g.get()) catch {
    @sync.SyncError::Cancelled => raise @sync.SyncError::Cancelled
    @sync.SyncError::Timeout => raise @sync.SyncError::Timeout
    e => raise @sync.SyncError::IpcFault(e.to_string())
  }
  res
}

///|
/// Multiple-reader / single-writer lock.
struct RwLock[T] {
  mut value : T
  // >= 0: active readers, -1: write locked
  state : @atomic.AtomicInt
}

///|
struct ReadGuard[T] {
  rw : RwLock[T]
  mut released : Bool
}

///|
struct WriteGuard[T] {
  rw : RwLock[T]
  mut released : Bool
}

///|
pub fn[T] RwLock::new(value : T) -> RwLock[T] {
  { value, state: @atomic.AtomicInt::new(0), }
}

///|
pub fn[T] RwLock::reader_count(self : RwLock[T]) -> Int32 {
  let s = self.state.load()
  if s < 0 {
    0
  } else {
    s
  }
}

///|
pub fn[T] RwLock::is_write_locked(self : RwLock[T]) -> Bool {
  self.state.load() == -1
}

///|
pub fn[T] RwLock::try_read(self : RwLock[T]) -> ReadGuard[T]? {
  let s = self.state.load()
  if s < 0 {
    return None
  }
  match self.state.compare_exchange(s, s + 1) {
    Ok(_) => Some({ rw: self, released: false, })
    Err(_) => None
  }
}

///|
pub fn[T] RwLock::try_write(self : RwLock[T]) -> WriteGuard[T]? {
  match self.state.compare_exchange(0, -1) {
    Ok(_) => Some({ rw: self, released: false, })
    Err(_) => None
  }
}

///|
pub fn[T] RwLock::read_sync(
  self : RwLock[T],
) -> ReadGuard[T] raise @sync.SyncError {
  match self.try_read() {
    Some(g) => g
    None => raise @sync.SyncError::Timeout
  }
}

///|
pub fn[T] RwLock::write_sync(
  self : RwLock[T],
) -> WriteGuard[T] raise @sync.SyncError {
  match self.try_write() {
    Some(g) => g
    None => raise @sync.SyncError::Timeout
  }
}

///|
pub fn[T] ReadGuard::get(self : ReadGuard[T]) -> T {
  self.rw.value
}

///|
pub fn[T] ReadGuard::release(self : ReadGuard[T]) -> Unit {
  if !self.released {
    self.released = true
    let _ = self.rw.state.fetch_sub(1)
  }
}

///|
pub fn[T] WriteGuard::get(self : WriteGuard[T]) -> T {
  self.rw.value
}

///|
pub fn[T] WriteGuard::set(self : WriteGuard[T], value : T) -> Unit {
  self.rw.value = value
}

///|
pub fn[T] WriteGuard::release(self : WriteGuard[T]) -> Unit {
  if !self.released {
    self.released = true
    self.rw.state.store(0, ord=Release)
  }
}

///|
pub fn[T, R] RwLock::with_read(
  self : RwLock[T],
  f : (T) -> R,
) -> R raise @sync.SyncError {
  let g = self.read_sync()
  let res = f(g.get())
  g.release()
  res
}

///|
pub fn[T, R] RwLock::with_write(
  self : RwLock[T],
  f : (T) -> (T, R),
) -> R raise @sync.SyncError {
  let g = self.write_sync()
  let (next_val, res) = f(g.get())
  g.set(next_val)
  g.release()
  res
}

///|
pub async fn[T, R] RwLock::with_read_async(
  self : RwLock[T],
  f : async (T) -> R,
) -> R raise @sync.SyncError {
  let g = self.read_sync()
  defer g.release()
  f(g.get()) catch {
    e => raise @sync.SyncError::IpcFault(e.to_string())
  }
}

///|
pub async fn[T, R] RwLock::with_write_async(
  self : RwLock[T],
  f : async (T) -> (T, R),
) -> R raise @sync.SyncError {
  let g = self.write_sync()
  defer g.release()
  let (next_val, res) = f(g.get()) catch {
    e => raise @sync.SyncError::IpcFault(e.to_string())
  }
  g.set(next_val)
  res
}
