// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Safe memory reclamation protocol for lock-free concurrent data structures.
pub(open) trait Reclaimer {
  fn enter(Self) -> Int64
  fn leave(Self, Int64) -> Unit
  fn retire(Self, () -> Unit) -> Unit
  fn try_reclaim(Self) -> Int32
}

///|
/// Epoch-based reclamation (EBR) tracking per-epoch pin counts.
pub struct Ebr {
  priv mut current_epoch : Int64
  priv active : Map[Int64, Int32]
  priv retired : Array[(Int64, () -> Unit)]
}

///|
pub fn Ebr::new() -> Ebr {
  { current_epoch: 0L, active: Map([]), retired: [], }
}

///|
pub fn Ebr::epoch(self : Ebr) -> Int64 {
  self.current_epoch
}

///|
pub fn Ebr::pending_retired(self : Ebr) -> Int32 {
  self.retired.length()
}

///|
pub impl Reclaimer for Ebr with fn enter(self) {
  let ep = self.current_epoch
  let cur = self.active.get(ep).unwrap_or(0)
  self.active.set(ep, cur + 1)
  ep
}

///|
pub impl Reclaimer for Ebr with fn leave(self, guard_epoch) {
  match self.active.get(guard_epoch) {
    Some(n) =>
      if n <= 1 {
        self.active.remove(guard_epoch)
      } else {
        self.active.set(guard_epoch, n - 1)
      }
    None => ()
  }
}

///|
pub impl Reclaimer for Ebr with fn retire(self, drop_fn) {
  self.retired.push((self.current_epoch, drop_fn))
}

///|
pub impl Reclaimer for Ebr with fn try_reclaim(self) {
  self.current_epoch += 1L
  let mut min_active = self.current_epoch
  for entry in self.active {
    if entry.0 < min_active {
      min_active = entry.0
    }
  }
  let mut freed = 0
  let kept : Array[(Int64, () -> Unit)] = []
  for item in self.retired {
    if item.0 < min_active {
      (item.1)()
      freed += 1
    } else {
      kept.push(item)
    }
  }
  self.retired.clear()
  for k in kept {
    self.retired.push(k)
  }
  freed
}

///|
/// Bounded hazard-pointer reclamation table preventing reclamation of protected
/// pointer tokens (`UInt64`).
pub struct HazardPtr {
  priv slots : Array[UInt64]
  priv retired : Array[(UInt64, () -> Unit)]
}

///|
pub fn HazardPtr::new(max_slots~ : Int32 = 64) -> HazardPtr {
  let cap = if max_slots < 1 { 1 } else { max_slots }
  { slots: Array::make(cap, 0UL), retired: [], }
}

///|
pub fn HazardPtr::protect(self : HazardPtr, slot : Int32, ptr : UInt64) -> Unit {
  if slot >= 0 && slot < self.slots.length() {
    self.slots[slot] = ptr
  }
}

///|
pub fn HazardPtr::clear(self : HazardPtr, slot : Int32) -> Unit {
  if slot >= 0 && slot < self.slots.length() {
    self.slots[slot] = 0UL
  }
}

///|
pub fn HazardPtr::retire_ptr(
  self : HazardPtr,
  ptr : UInt64,
  drop_fn : () -> Unit,
) -> Unit {
  self.retired.push((ptr, drop_fn))
}

///|
fn HazardPtr::is_protected(self : HazardPtr, ptr : UInt64) -> Bool {
  if ptr == 0UL {
    return false
  }
  for s in self.slots {
    if s == ptr {
      return true
    }
  }
  false
}

///|
pub impl Reclaimer for HazardPtr with fn enter(self) {
  for i in 0..<self.slots.length() {
    if self.slots[i] == 0UL {
      self.slots[i] = 1UL
      return i.to_int64()
    }
  }
  -1L
}

///|
pub impl Reclaimer for HazardPtr with fn leave(self, slot) {
  self.clear(slot.to_int())
}

///|
pub impl Reclaimer for HazardPtr with fn retire(self, drop_fn) {
  self.retired.push((0UL, drop_fn))
}

///|
pub impl Reclaimer for HazardPtr with fn try_reclaim(self) {
  let mut freed = 0
  let kept : Array[(UInt64, () -> Unit)] = []
  for item in self.retired {
    if self.is_protected(item.0) {
      kept.push(item)
    } else {
      (item.1)()
      freed += 1
    }
  }
  self.retired.clear()
  for k in kept {
    self.retired.push(k)
  }
  freed
}
