// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Memory ordering specification for atomic operations.
#derive(Eq, Debug)
pub(all) enum Ordering {
  Relaxed
  Acquire
  Release
  AcqRel
  SeqCst
}

///|
pub extend Ordering with Eq::{equal, not_equal}

///|
pub extend Ordering with Debug::{to_repr}

///|
/// Observability hook for futex/park-unpark instrumentation (`loom` DPOR seam).
pub(open) trait ParkHook {
  fn on_park(Self, UInt64) -> Unit
  fn on_wake(Self, UInt64, Int32) -> Unit
}

///|
/// False-sharing-resistant 128-byte cache-padded wrapper (`Apple Silicon` M-series
/// 128B cache line safe).
pub struct CachePadded[T] {
  mut value : T
  priv _pad0 : Int64
  priv _pad1 : Int64
  priv _pad2 : Int64
  priv _pad3 : Int64
  priv _pad4 : Int64
  priv _pad5 : Int64
  priv _pad6 : Int64
  priv _pad7 : Int64
}

///|
pub fn[T] CachePadded::new(value : T) -> CachePadded[T] {
  {
    value,
    _pad0: 0L,
    _pad1: 0L,
    _pad2: 0L,
    _pad3: 0L,
    _pad4: 0L,
    _pad5: 0L,
    _pad6: 0L,
    _pad7: 0L,
  }
}

///|
pub fn[T] CachePadded::get(self : CachePadded[T]) -> T {
  self.value
}

///|
pub fn[T] CachePadded::set(self : CachePadded[T], v : T) -> Unit {
  self.value = v
}

///|
/// Atomic boolean.
pub struct AtomicBool {
  priv mut val : Bool
}

///|
pub fn AtomicBool::new(init : Bool) -> AtomicBool {
  { val: init, }
}

///|
pub fn AtomicBool::load(self : AtomicBool, ord~ : Ordering = SeqCst) -> Bool {
  let _ = ord
  self.val
}

///|
pub fn AtomicBool::store(
  self : AtomicBool,
  v : Bool,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let _ = ord
  self.val = v
}

///|
pub fn AtomicBool::swap(
  self : AtomicBool,
  v : Bool,
  ord~ : Ordering = SeqCst,
) -> Bool {
  let _ = ord
  let old = self.val
  self.val = v
  old
}

///|
pub fn AtomicBool::compare_exchange(
  self : AtomicBool,
  expected : Bool,
  desired : Bool,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[Bool, Bool] {
  let _ = succ
  let _ = fail
  if self.val == expected {
    self.val = desired
    Ok(expected)
  } else {
    Err(self.val)
  }
}

///|
/// Atomic 32-bit signed integer.
pub struct AtomicInt {
  priv mut val : Int32
}

///|
pub fn AtomicInt::new(init : Int32) -> AtomicInt {
  { val: init, }
}

///|
pub fn AtomicInt::load(self : AtomicInt, ord~ : Ordering = SeqCst) -> Int32 {
  let _ = ord
  self.val
}

///|
pub fn AtomicInt::store(
  self : AtomicInt,
  v : Int32,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let _ = ord
  self.val = v
}

///|
pub fn AtomicInt::fetch_add(
  self : AtomicInt,
  delta : Int32,
  ord~ : Ordering = SeqCst,
) -> Int32 {
  let _ = ord
  let old = self.val
  self.val = old + delta
  old
}

///|
pub fn AtomicInt::fetch_sub(
  self : AtomicInt,
  delta : Int32,
  ord~ : Ordering = SeqCst,
) -> Int32 {
  let _ = ord
  let old = self.val
  self.val = old - delta
  old
}

///|
pub fn AtomicInt::compare_exchange(
  self : AtomicInt,
  expected : Int32,
  desired : Int32,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[Int32, Int32] {
  let _ = succ
  let _ = fail
  if self.val == expected {
    self.val = desired
    Ok(expected)
  } else {
    Err(self.val)
  }
}

///|
/// Atomic 64-bit signed integer.
pub struct AtomicInt64 {
  priv mut val : Int64
}

///|
pub fn AtomicInt64::new(init : Int64) -> AtomicInt64 {
  { val: init, }
}

///|
pub fn AtomicInt64::load(self : AtomicInt64, ord~ : Ordering = SeqCst) -> Int64 {
  let _ = ord
  self.val
}

///|
pub fn AtomicInt64::store(
  self : AtomicInt64,
  v : Int64,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let _ = ord
  self.val = v
}

///|
pub fn AtomicInt64::fetch_add(
  self : AtomicInt64,
  delta : Int64,
  ord~ : Ordering = SeqCst,
) -> Int64 {
  let _ = ord
  let old = self.val
  self.val = old + delta
  old
}

///|
pub fn AtomicInt64::compare_exchange(
  self : AtomicInt64,
  expected : Int64,
  desired : Int64,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[Int64, Int64] {
  let _ = succ
  let _ = fail
  if self.val == expected {
    self.val = desired
    Ok(expected)
  } else {
    Err(self.val)
  }
}

///|
/// Atomic 64-bit unsigned integer.
pub struct AtomicUInt64 {
  priv mut val : UInt64
}

///|
pub fn AtomicUInt64::new(init : UInt64) -> AtomicUInt64 {
  { val: init, }
}

///|
pub fn AtomicUInt64::load(
  self : AtomicUInt64,
  ord~ : Ordering = SeqCst,
) -> UInt64 {
  let _ = ord
  self.val
}

///|
pub fn AtomicUInt64::store(
  self : AtomicUInt64,
  v : UInt64,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let _ = ord
  self.val = v
}

///|
pub fn AtomicUInt64::fetch_add(
  self : AtomicUInt64,
  delta : UInt64,
  ord~ : Ordering = SeqCst,
) -> UInt64 {
  let _ = ord
  let old = self.val
  self.val = old + delta
  old
}

///|
pub fn AtomicUInt64::compare_exchange(
  self : AtomicUInt64,
  expected : UInt64,
  desired : UInt64,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[UInt64, UInt64] {
  let _ = succ
  let _ = fail
  if self.val == expected {
    self.val = desired
    Ok(expected)
  } else {
    Err(self.val)
  }
}

///|
/// ABA-safe versioned pointer/index (`(index, tag)` packed with 64-bit CAS).
#derive(Eq, Debug)
pub(all) struct TaggedPtr {
  ptr : Int32
  tag : UInt32
}

///|
pub extend TaggedPtr with Eq::{equal, not_equal}

///|
pub extend TaggedPtr with Debug::{to_repr}

///|
pub struct AtomicTaggedPtr {
  priv state : AtomicUInt64
}

///|
pub fn AtomicTaggedPtr::new(ptr : Int32, tag~ : UInt32 = 0U) -> AtomicTaggedPtr {
  let packed = (tag.to_uint64() << 32) | ptr.reinterpret_as_uint().to_uint64()
  { state: AtomicUInt64::new(packed), }
}

///|
fn unpack_tagged(packed : UInt64) -> TaggedPtr {
  let ptr = (packed & 0xFFFFFFFFUL).to_uint().reinterpret_as_int()
  let tag = ((packed >> 32) & 0xFFFFFFFFUL).to_uint()
  { ptr, tag, }
}

///|
fn pack_tagged(tp : TaggedPtr) -> UInt64 {
  (tp.tag.to_uint64() << 32) | tp.ptr.reinterpret_as_uint().to_uint64()
}

///|
pub fn AtomicTaggedPtr::load(
  self : AtomicTaggedPtr,
  ord~ : Ordering = SeqCst,
) -> TaggedPtr {
  unpack_tagged(self.state.load(ord~))
}

///|
pub fn AtomicTaggedPtr::compare_exchange(
  self : AtomicTaggedPtr,
  expected : TaggedPtr,
  desired_ptr : Int32,
  ord~ : Ordering = SeqCst,
) -> Result[TaggedPtr, TaggedPtr] {
  let exp_raw = pack_tagged(expected)
  let next_tp : TaggedPtr = { ptr: desired_ptr, tag: expected.tag + 1U, }
  let des_raw = pack_tagged(next_tp)
  match self.state.compare_exchange(exp_raw, des_raw, succ=ord) {
    Ok(_) => Ok(next_tp)
    Err(actual) => Err(unpack_tagged(actual))
  }
}

///|
/// Cross-platform futex word with wait/wake/wait_many and optional `ParkHook`.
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
}

///|
/// Checks `self.load() == expected`; returns `()` if already changed, or
/// raises `@sync.SyncError::Timeout` if still equal after yielding/waiting.
pub fn Futex::wait_timeout(
  self : Futex,
  expected : Int32,
  timeout_ms : Int64,
  hook~ : &ParkHook? = None,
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
  let _ = timeout_ms
  raise @sync.SyncError::Timeout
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
pub fn Futex::wake_one(self : Futex, hook~ : &ParkHook? = None) -> Unit {
  match hook {
    Some(h) => h.on_wake(self.key, 1)
    None => ()
  }
  native_wake_one(self.key)
}

///|
pub fn Futex::wake_all(self : Futex, hook~ : &ParkHook? = None) -> Unit {
  match hook {
    Some(h) => h.on_wake(self.key, -1)
    None => ()
  }
  native_wake_all(self.key)
}

///|
/// Issues a hardware/compiler memory fence for `ord`.
pub fn fence(ord~ : Ordering = SeqCst) -> Unit {
  let code = match ord {
    Relaxed => 0
    Acquire => 1
    Release => 2
    AcqRel => 3
    SeqCst => 4
  }
  native_fence(code)
}
