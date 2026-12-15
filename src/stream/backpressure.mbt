// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Backpressure strategy for bounded stream buffering and channel adapters.
pub(open) trait BackpressurePolicy {
  fn should_drop_oldest(Self) -> Bool
  fn should_drop_newest(Self) -> Bool
  fn capacity(Self) -> Int32
}

///|
/// Suspends/blocks producers when the buffer is full.
pub struct SuspendPolicy {
  cap : Int32
}

///|
pub fn SuspendPolicy::new(capacity~ : Int32 = 64) -> SuspendPolicy {
  { cap: if capacity < 1 { 1 } else { capacity }, }
}

///|
pub impl BackpressurePolicy for SuspendPolicy with fn should_drop_oldest(_self) {
  false
}

///|
pub impl BackpressurePolicy for SuspendPolicy with fn should_drop_newest(_self) {
  false
}

///|
pub impl BackpressurePolicy for SuspendPolicy with fn capacity(self) {
  self.cap
}

///|
/// Evicts the oldest buffered item to make room for new arrivals.
pub struct DropOldestPolicy {
  cap : Int32
}

///|
pub fn DropOldestPolicy::new(capacity~ : Int32 = 64) -> DropOldestPolicy {
  { cap: if capacity < 1 { 1 } else { capacity }, }
}

///|
pub impl BackpressurePolicy for DropOldestPolicy with fn should_drop_oldest(
  _self,
) {
  true
}

///|
pub impl BackpressurePolicy for DropOldestPolicy with fn should_drop_newest(
  _self,
) {
  false
}

///|
pub impl BackpressurePolicy for DropOldestPolicy with fn capacity(self) {
  self.cap
}

///|
/// Discards incoming items when the buffer is at capacity.
pub struct DropNewestPolicy {
  cap : Int32
}

///|
pub fn DropNewestPolicy::new(capacity~ : Int32 = 64) -> DropNewestPolicy {
  { cap: if capacity < 1 { 1 } else { capacity }, }
}

///|
pub impl BackpressurePolicy for DropNewestPolicy with fn should_drop_oldest(
  _self,
) {
  false
}

///|
pub impl BackpressurePolicy for DropNewestPolicy with fn should_drop_newest(
  _self,
) {
  true
}

///|
pub impl BackpressurePolicy for DropNewestPolicy with fn capacity(self) {
  self.cap
}
