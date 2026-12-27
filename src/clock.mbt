// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Time source abstraction enabling deterministic `SimDriver` tests and
/// `@moonward.Schedule` integration without touching OS clocks.
pub(open) trait Clock {
  fn now_ns(Self) -> Int64
  fn sleep_sync(Self, Int64) -> Unit
}

///|
/// Portable monotonic logical/stepped clock usable across all 4 targets.
struct MonotonicClock {
  mut ticks_ns : Int64
}

///|
pub fn MonotonicClock::new(start_ns~ : Int64 = 0L) -> MonotonicClock {
  { ticks_ns: start_ns, }
}

///|
pub impl Clock for MonotonicClock with fn now_ns(self) {
  self.ticks_ns = self.ticks_ns + 1000L
  self.ticks_ns
}

///|
pub impl Clock for MonotonicClock with fn sleep_sync(self, delta_ns) {
  if delta_ns > 0L {
    self.ticks_ns = self.ticks_ns + delta_ns
  }
}

///|
/// Deterministic virtual clock for `SimDriver` and unit tests (e.g., running
/// 24-hour timeouts in < 1 ms).
struct SimClock {
  mut cur_ns : Int64
}

///|
pub fn SimClock::new(start_ns~ : Int64 = 0L) -> SimClock {
  { cur_ns: start_ns, }
}

///|
pub fn SimClock::advance_ns(self : SimClock, delta_ns : Int64) -> Unit {
  if delta_ns > 0L {
    self.cur_ns = self.cur_ns + delta_ns
  }
}

///|
pub fn SimClock::set_ns(self : SimClock, target_ns : Int64) -> Unit {
  if target_ns > self.cur_ns {
    self.cur_ns = target_ns
  }
}

///|
pub impl Clock for SimClock with fn now_ns(self) {
  self.cur_ns
}

///|
/// Returns an `Event[Unit]` that becomes ready once `clock` reaches `now + span`.
pub fn[C : Clock] after_event(clock : C, span : @moondate.Span) -> Event[Unit] {
  let delta_ns = (span.total_seconds() * 1_000_000_000.0).to_int64()
  let deadline = clock.now_ns() + (if delta_ns < 0L { 0L } else { delta_ns })
  Event::from_poll(
    try_poll=fn() { if clock.now_ns() >= deadline { Some(()) } else { None } },
    subscribe=fn(wake) {
      let rem = deadline - clock.now_ns()
      if rem > 0L {
        clock.sleep_sync(rem)
      }
      wake(())
    },
  )
}

///|
pub impl Clock for SimClock with fn sleep_sync(self, delta_ns) {
  self.advance_ns(delta_ns)
}
