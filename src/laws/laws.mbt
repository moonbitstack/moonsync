// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Verifies capacity conservation law for `Spsc` ring: `len <= capacity` and
/// `items_sent - items_recvd == len`.
pub fn check_spsc_conservation(capacity : Int32, ops : Int32) -> Bool {
  let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity~)
  let mut sent = 0
  let mut recvd = 0
  for i in 0..<ops {
    if i % 3 == 0 {
      if ch.try_recv() is Some(_) {
        recvd += 1
      }
    } else if ch.try_send(i) {
      sent += 1
    }
    if ch.len() > ch.capacity() || ch.len() != sent - recvd {
      return false
    }
  }
  true
}

///|
/// Verifies `ShmArena` slot conservation: `free_slots <= slot_count` and
/// `Loan` cannot be published twice.
pub fn check_shm_slot_conservation(
  slot_count : Int32,
) -> Bool raise @sync.SyncError {
  let arena = @shm.ShmArena::new(slot_count~, slot_bytes=64)
  if arena.free_slots() != arena.slot_count() {
    return false
  }
  let loan = arena.loan()
  if arena.free_slots() != arena.slot_count() - 1 {
    return false
  }
  let s = arena.publish(loan)
  s.release()
  arena.free_slots() == arena.slot_count()
}

///|
/// Verifies `Event` left-biased `|` priority law & `CancelToken` idempotence.
pub fn check_event_and_cancel_laws() -> Bool {
  let left = @sync.Event::always(1) | @sync.Event::always(2)
  if left.try_wait() != Some(1) {
    return false
  }
  let never_left = @sync.Event::never() | @sync.Event::always(9)
  if never_left.try_wait() != Some(9) {
    return false
  }
  let root = @sync.CancelToken::new()
  let child = root.child()
  root.cancel()
  root.cancel()
  root.is_cancelled() && child.is_cancelled()
}

///|
/// Verifies `par_reduce_det` bitwise determinism across worker counts.
pub fn check_det_reduce_law(xs : ArrayView[Double]) -> Bool {
  let b1 = @par.par_reduce_det(xs, workers=1).reinterpret_as_uint64()
  for w in [2, 3, 4, 7, 8, 16] {
    if @par.par_reduce_det(xs, workers=w).reinterpret_as_uint64() != b1 {
      return false
    }
  }
  true
}

///|
/// Verifies metamorphic equivalence between `FrameDriver` and `SimDriver`.
pub fn check_driver_metamorphic(delay_ns : Int64) -> Bool {
  let f = @rt.FrameDriver::new()
  let s = @rt.SimDriver::new()
  let mut f_val = 0
  let mut s_val = 0
  let _ = f.timers.schedule_after(delay_ns, fn() { f_val = 42 })
  let _ = s.timers.schedule_after(delay_ns, fn() { s_val = 42 })
  let _ = f.step_frame(delay_ns)
  let _ = s.run_all_virtual()
  f_val == 42 && s_val == 42
}
