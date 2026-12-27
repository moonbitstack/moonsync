// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
struct AtomicTaggedPtr {
  state : AtomicUInt64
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
