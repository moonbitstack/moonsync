// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Cross-platform futex word backed by Linux `futex`/`futex_waitv`,
/// Windows `WaitOnAddress`, or macOS `__ulock_wait` on native targets.
pub struct Futex {
  word : AtomicInt
  key : UInt64
}

///|
priv struct FutexIdGen {
  mut next_key : UInt64
}

///|
let futex_id_gen : FutexIdGen = { next_key: 1UL, }

///|
pub fn Futex::new(init~ : Int32 = 0) -> Futex {
  let k = futex_id_gen.next_key
  futex_id_gen.next_key = k + 1UL
  { word: AtomicInt::new(init), key: k, }
}

///|
pub fn Futex::load(self : Futex) -> Int32 {
  self.word.load()
}

///|
pub fn Futex::store(self : Futex, v : Int32) -> Unit {
  self.word.store(v)
  native_slot_store(self.key, v)
}

///|
/// Waits until `self.load() != expected` or `timeout_ms` elapses.
/// Raises `@sync.SyncError::Timeout` on timeout.
pub fn Futex::wait_timeout(
  self : Futex,
  expected : Int32,
  timeout_ms : Int64,
  hook? : &ParkHook,
) -> Unit raise @sync.SyncError {
  if self.word.load() != expected {
    return ()
  }
  match hook {
    Some(h) => h.on_park(self.key)
    None => ()
  }
  spin_hint()
  if self.word.load() != expected {
    return ()
  }
  if timeout_ms <= 0L {
    raise @sync.SyncError::Timeout
  }
  native_slot_store(self.key, self.word.load())
  let rc = native_futex_wait(self.key, expected, timeout_ms)
  if rc < 0 && self.word.load() == expected {
    raise @sync.SyncError::Timeout
  }
}

///|
/// Polls multiple futex words and returns the index of the first word whose
/// value differs from its expected value, or `None`.
pub fn Futex::wait_many(pairs : ArrayView[(Futex, Int32)]) -> Int32? {
  for i in 0..<pairs.length() {
    let (fx, exp) = pairs[i]
    if fx.load() != exp {
      return Some(i)
    }
  }
  None
}

///|
pub fn Futex::wake_one(self : Futex, hook? : &ParkHook) -> Unit {
  match hook {
    Some(h) => h.on_wake(self.key, 1)
    None => ()
  }
  native_wake_one(self.key)
}

///|
pub fn Futex::wake_all(self : Futex, hook? : &ParkHook) -> Unit {
  match hook {
    Some(h) => h.on_wake(self.key, -1)
    None => ()
  }
  native_wake_all(self.key)
}
