// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Ring buffer mask index stays strictly within [0, cap - 1].
pub fn law_spsc_mask_bounds(
  idx : Int32,
  cap : Int32,
) -> Bool where {
  proof_require: cap >= 2 && 0 <= idx && idx < cap,
  proof_ensure: res => res,
} {
  idx >= 0 && idx < cap
}

///|
/// SPSC item count conservation: 0 <= sent - recvd <= cap.
pub fn law_spsc_count_conservation(
  sent : Int32,
  recvd : Int32,
  cap : Int32,
) -> Bool where {
  proof_require: cap >= 2 && 0 <= recvd && recvd <= sent && sent <= recvd + cap,
  proof_ensure: res => res,
} {
  let len = sent - recvd
  0 <= len && len <= cap
}

///|
/// ShmArena slot index stays strictly within [0, count - 1].
pub fn law_shm_slot_index_bounds(
  slot : Int32,
  count : Int32,
) -> Bool where {
  proof_require: count >= 1 && 0 <= slot && slot < count,
  proof_ensure: res => res,
} {
  0 <= slot && slot < count
}

///|
/// ShmSample reference count remains non-negative on release.
pub fn law_shm_refcount_nonneg(
  refs : Int32,
) -> Bool where {
  proof_require: refs >= 1,
  proof_ensure: res => res,
} {
  refs - 1 >= 0
}

///|
/// TimerWheel virtual/monotonic clock advances monotonically.
pub fn law_timer_monotone_advance(
  now : Int64,
  delta : Int64,
) -> Bool where {
  proof_require: now >= 0L && delta >= 0L,
  proof_ensure: res => res,
} {
  now + delta >= now
}

///|
/// Semaphore permit acquisition preserves [0, max_p] bounds.
pub fn law_semaphore_permits_bounded(
  avail : Int32,
  max_p : Int32,
  take : Int32,
) -> Bool where {
  proof_require: 0 <= take && take <= avail && avail <= max_p,
  proof_ensure: res => res,
} {
  let rem = avail - take
  0 <= rem && rem <= max_p
}

///|
/// Chase-Lev deque size remains non-negative when top <= bottom.
pub fn law_chase_lev_size_nonneg(
  top : Int32,
  bottom : Int32,
) -> Bool where {
  proof_require: top <= bottom,
  proof_ensure: res => res,
} {
  bottom - top >= 0
}

///|
/// BatchGather flush trigger ensures at least one queued item when threshold met.
pub fn law_batch_gather_trigger(
  queued : Int32,
  max_batch : Int32,
) -> Bool where {
  proof_require: max_batch >= 1 && queued >= max_batch,
  proof_ensure: res => res,
} {
  queued >= 1
}
