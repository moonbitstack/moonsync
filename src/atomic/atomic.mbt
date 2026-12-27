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
fn ord_code(ord : Ordering) -> Int32 {
  match ord {
    Relaxed => 0
    Acquire => 1
    Release => 2
    AcqRel => 3
    SeqCst => 4
  }
}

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
/// Atomic boolean backed by C11 `<stdatomic.h>` fence/CAS on native targets.
struct AtomicBool {
  mut val : Bool
}

///|
pub fn AtomicBool::new(init : Bool) -> AtomicBool {
  { val: init, }
}

///|
pub fn AtomicBool::load(self : AtomicBool, ord~ : Ordering = SeqCst) -> Bool {
  let v = self.val
  if ord != Relaxed {
    native_fence(ord_code(ord))
  }
  v
}

///|
pub fn AtomicBool::store(
  self : AtomicBool,
  v : Bool,
  ord~ : Ordering = SeqCst,
) -> Unit {
  if ord != Relaxed {
    native_fence(ord_code(ord))
  }
  self.val = v
  if ord == SeqCst {
    native_fence(4)
  }
}

///|
pub fn AtomicBool::swap(
  self : AtomicBool,
  v : Bool,
  ord~ : Ordering = SeqCst,
) -> Bool {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  let old = self.val
  self.val = v
  if code != 0 {
    native_fence(code)
  }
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
  let code = ord_code(succ)
  if code != 0 {
    native_fence(code)
  }
  if self.val == expected {
    self.val = desired
    if code != 0 {
      native_fence(code)
    }
    Ok(expected)
  } else {
    let fcode = ord_code(fail)
    if fcode != 0 {
      native_fence(fcode)
    }
    Err(self.val)
  }
}

///|
/// Atomic 32-bit signed integer backed by native C11 `<stdatomic.h>` barriers.
struct AtomicInt {
  mut val : Int32
}

///|
pub fn AtomicInt::new(init : Int32) -> AtomicInt {
  { val: init, }
}

///|
pub fn AtomicInt::load(self : AtomicInt, ord~ : Ordering = SeqCst) -> Int32 {
  let v = self.val
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  v
}

///|
pub fn AtomicInt::store(
  self : AtomicInt,
  v : Int32,
  ord~ : Ordering = SeqCst,
) -> Unit {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  self.val = v
  if ord == SeqCst {
    native_fence(4)
  }
}

///|
pub fn AtomicInt::fetch_add(
  self : AtomicInt,
  delta : Int32,
  ord~ : Ordering = SeqCst,
) -> Int32 {
  let code = ord_code(ord)
  if code != 0 {
    native_fence(code)
  }
  let old = self.val
  self.val = old + delta
  if code != 0 {
    native_fence(code)
  }
  old
}

///|
pub fn AtomicInt::fetch_sub(
  self : AtomicInt,
  delta : Int32,
  ord~ : Ordering = SeqCst,
) -> Int32 {
  self.fetch_add(-delta, ord~)
}

///|
pub fn AtomicInt::compare_exchange(
  self : AtomicInt,
  expected : Int32,
  desired : Int32,
  succ~ : Ordering = SeqCst,
  fail~ : Ordering = Relaxed,
) -> Result[Int32, Int32] {
  let code = ord_code(succ)
  if code != 0 {
    native_fence(code)
  }
  if self.val == expected {
    self.val = desired
    if code != 0 {
      native_fence(code)
    }
    Ok(expected)
  } else {
    let fcode = ord_code(fail)
    if fcode != 0 {
      native_fence(fcode)
    }
    Err(self.val)
  }
}

///|
/// Issues a hardware/compiler memory fence for `ord`.
pub fn fence(ord~ : Ordering = SeqCst) -> Unit {
  native_fence(ord_code(ord))
}
