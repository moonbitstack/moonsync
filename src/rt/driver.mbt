// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Deterministic frame-stepped driver for games, simulations, and UI loops.
pub struct FrameDriver {
  clock : @sync.SimClock
  timers : TimerWheel
  rt : Runtime
}

///|
pub fn FrameDriver::new(start_ns~ : Int64 = 0L) -> FrameDriver {
  {
    clock: @sync.SimClock::new(start_ns~),
    timers: TimerWheel::new(now_ns=start_ns),
    rt: Runtime::new(),
  }
}

///|
pub fn FrameDriver::step_frame(self : FrameDriver, dt_ns : Int64) -> Int32 {
  self.clock.advance_ns(dt_ns)
  let fired = self.timers.advance_to(@sync.Clock::now_ns(self.clock))
  let ran = self.rt.tick()
  fired + ran
}

///|
pub impl @sync.Driver for FrameDriver with fn poll_once(self, timeout_ms) {
  self.step_frame(timeout_ms * 1_000_000L)
}

///|
pub impl @sync.Driver for FrameDriver with fn wake(_self) {
  ()
}

///|
pub impl @sync.Driver for FrameDriver with fn now_ns(self) {
  @sync.Clock::now_ns(self.clock)
}

///|
/// Virtual-time driver that jumps straight to the next timer deadline so long
/// sleeps (e.g. 24h) complete in microseconds during tests.
pub struct SimDriver {
  clock : @sync.SimClock
  timers : TimerWheel
  rt : Runtime
}

///|
pub fn SimDriver::new(start_ns~ : Int64 = 0L) -> SimDriver {
  {
    clock: @sync.SimClock::new(start_ns~),
    timers: TimerWheel::new(now_ns=start_ns),
    rt: Runtime::new(),
  }
}

///|
pub fn SimDriver::advance_next(self : SimDriver) -> Bool {
  let mut progressed = false
  if self.rt.pending_count() > 0 {
    let _ = self.rt.run_until_idle()
    progressed = true
  }
  match self.timers.next_deadline_ns() {
    Some(dl) => {
      if dl > @sync.Clock::now_ns(self.clock) {
        self.clock.set_ns(dl)
      }
      let _ = self.timers.advance_to(@sync.Clock::now_ns(self.clock))
      let _ = self.rt.run_until_idle()
      true
    }
    None => progressed
  }
}

///|
pub fn SimDriver::run_all_virtual(self : SimDriver) -> Int32 {
  let mut steps = 0
  while self.advance_next() {
    steps += 1
  }
  steps
}

///|
pub impl @sync.Driver for SimDriver with fn poll_once(self, timeout_ms) {
  if self.advance_next() {
    1
  } else {
    let target = @sync.Clock::now_ns(self.clock) + timeout_ms * 1_000_000L
    self.clock.set_ns(target)
    self.timers.advance_to(target)
  }
}

///|
pub impl @sync.Driver for SimDriver with fn wake(_self) {
  ()
}

///|
pub impl @sync.Driver for SimDriver with fn now_ns(self) {
  @sync.Clock::now_ns(self.clock)
}

///|
priv struct CompletionEntry {
  id : Int64
  result : Int32
  cb : (Int64, Int32) -> Unit
}

///|
/// Completion-queue proactor driver with Go-style 1-slot `runnext` hot handoff
/// and 61-step global fairness poll check (`SY20`).
pub struct ProactorDriver {
  clock : @sync.MonotonicClock
  priv completions : Array[CompletionEntry]
  priv mut runnext : (() -> Unit)?
  priv ready : Array[() -> Unit]
  priv mut tick_count : Int32
  priv mut runnext_hits : Int64
  priv mut woken : Bool
}

///|
pub fn ProactorDriver::new() -> ProactorDriver {
  {
    clock: @sync.MonotonicClock::new(),
    completions: [],
    runnext: None,
    ready: [],
    tick_count: 0,
    runnext_hits: 0L,
    woken: false,
  }
}

///|
/// Schedules a task via the L1-hot 1-slot `runnext` handoff, displacing any
/// previous occupant to the global ready queue.
pub fn ProactorDriver::schedule_next(
  self : ProactorDriver,
  job : () -> Unit,
) -> Unit {
  match self.runnext {
    Some(prev) => self.ready.push(prev)
    None => ()
  }
  self.runnext = Some(job)
}

///|
pub fn ProactorDriver::runnext_hits(self : ProactorDriver) -> Int64 {
  self.runnext_hits
}

///|
pub fn ProactorDriver::was_woken(self : ProactorDriver) -> Bool {
  self.woken
}

///|
pub fn ProactorDriver::submit_completion(
  self : ProactorDriver,
  id : Int64,
  result : Int32,
  cb : (Int64, Int32) -> Unit,
) -> Unit {
  self.completions.push({ id, result, cb, })
}

///|
pub fn ProactorDriver::pending_completions(self : ProactorDriver) -> Int32 {
  self.completions.length()
}

///|
pub impl @sync.Driver for ProactorDriver with fn poll_once(self, _timeout_ms) {
  self.woken = false
  let mut ran = 0
  // Go G-M-P fairness: check global ready queue every 61st step.
  self.tick_count += 1
  if self.tick_count % 61 == 0 && !self.ready.is_empty() {
    let job = self.ready.remove(0)
    job()
    ran += 1
  } else {
    match self.runnext {
      Some(job) => {
        self.runnext = None
        self.runnext_hits += 1L
        job()
        ran += 1
      }
      None =>
        if !self.ready.is_empty() {
          let job = self.ready.remove(0)
          job()
          ran += 1
        }
    }
  }
  let batch : Array[CompletionEntry] = []
  for c in self.completions {
    batch.push(c)
  }
  self.completions.clear()
  for c in batch {
    (c.cb)(c.id, c.result)
    ran += 1
  }
  ran
}

///|
pub impl @sync.Driver for ProactorDriver with fn wake(self) {
  self.woken = true
}

///|
pub impl @sync.Driver for ProactorDriver with fn now_ns(self) {
  @sync.Clock::now_ns(self.clock)
}
