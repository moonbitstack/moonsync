// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Adaptive range-splitting contract for data-parallel workloads.
pub(open) trait Spliterator {
  fn len(Self) -> Int32
  fn split_point(Self) -> Int32?
  fn min_grain(Self) -> Int32
}

///|
/// Half-open integer range `[start, end)` implementing `Spliterator`.
pub struct RangeSplit {
  start : Int32
  end : Int32
  grain : Int32
}

///|
pub fn RangeSplit::new(
  start : Int32,
  end : Int32,
  grain~ : Int32 = 64,
) -> RangeSplit {
  { start, end, grain: if grain < 1 { 1 } else { grain }, }
}

///|
pub impl Spliterator for RangeSplit with fn len(self) {
  let d = self.end - self.start
  if d < 0 {
    0
  } else {
    d
  }
}

///|
pub impl Spliterator for RangeSplit with fn split_point(self) {
  let n = self.end - self.start
  if n <= self.grain {
    None
  } else {
    Some(self.start + n / 2)
  }
}

///|
pub impl Spliterator for RangeSplit with fn min_grain(self) {
  self.grain
}

///|
/// Four parallel scheduling strategies (TBB / Rayon / OpenMP union).
#derive(Eq, Debug)
pub(all) enum ParSchedule {
  Static
  Guided
  WorkStealing
  Affinity
}

///|
pub extend ParSchedule with Eq::{equal, not_equal}

///|
pub extend ParSchedule with Debug::{to_repr}

///|
/// Frame-to-frame cache-affinity partitioner (`TBB affinity_partitioner` pattern).
pub struct AffinityMap {
  priv prefs : Map[Int32, Int32]
}

///|
pub fn AffinityMap::new() -> AffinityMap {
  { prefs: Map([]), }
}

///|
pub fn AffinityMap::record(
  self : AffinityMap,
  chunk_id : Int32,
  worker_id : Int32,
) -> Unit {
  self.prefs.set(chunk_id, worker_id)
}

///|
pub fn AffinityMap::preferred_worker(
  self : AffinityMap,
  chunk_id : Int32,
) -> Int32? {
  self.prefs.get(chunk_id)
}
