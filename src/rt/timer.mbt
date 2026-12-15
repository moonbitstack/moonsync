// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct TimerEntry {
  id : Int64
  deadline_ns : Int64
  mut cancelled : Bool
  cb : () -> Unit
}

///|
/// Deterministic timer wheel keyed by monotonic nanosecond deadlines.
pub struct TimerWheel {
  priv entries : Array[TimerEntry]
  priv mut next_id : Int64
  priv mut now_ns : Int64
}

///|
pub fn TimerWheel::new(now_ns~ : Int64 = 0L) -> TimerWheel {
  { entries: [], next_id: 1L, now_ns, }
}

///|
pub fn TimerWheel::now_ns(self : TimerWheel) -> Int64 {
  self.now_ns
}

///|
pub fn TimerWheel::pending_count(self : TimerWheel) -> Int32 {
  let mut n = 0
  for e in self.entries {
    if !e.cancelled {
      n += 1
    }
  }
  n
}

///|
pub fn TimerWheel::schedule_after(
  self : TimerWheel,
  delay_ns : Int64,
  cb : () -> Unit,
) -> Int64 {
  let id = self.next_id
  self.next_id += 1L
  let d = if delay_ns < 0L { 0L } else { delay_ns }
  self.entries.push({ id, deadline_ns: self.now_ns + d, cancelled: false, cb, })
  id
}

///|
pub fn TimerWheel::cancel(self : TimerWheel, id : Int64) -> Bool {
  for e in self.entries {
    if e.id == id && !e.cancelled {
      e.cancelled = true
      return true
    }
  }
  false
}

///|
pub fn TimerWheel::next_deadline_ns(self : TimerWheel) -> Int64? {
  let mut best : Int64? = None
  for e in self.entries {
    if !e.cancelled {
      match best {
        None => best = Some(e.deadline_ns)
        Some(b) => if e.deadline_ns < b { best = Some(e.deadline_ns) }
      }
    }
  }
  best
}

///|
/// Advances wheel clock to `target_ns`, firing all due timers in deadline order.
pub fn TimerWheel::advance_to(self : TimerWheel, target_ns : Int64) -> Int32 {
  if target_ns > self.now_ns {
    self.now_ns = target_ns
  }
  let due : Array[TimerEntry] = []
  let kept : Array[TimerEntry] = []
  for e in self.entries {
    if e.cancelled {
      continue
    } else if e.deadline_ns <= self.now_ns {
      due.push(e)
    } else {
      kept.push(e)
    }
  }
  self.entries.clear()
  for e in kept {
    self.entries.push(e)
  }
  due.sort_by(fn(a, b) { a.deadline_ns.compare(b.deadline_ns) })
  for e in due {
    (e.cb)()
  }
  due.length()
}

///|
/// Schedules a repeatable action governed by a `@moonward.Schedule` until it
/// succeeds (`job()` returns `true`) or the schedule stops.
pub fn[Out] TimerWheel::schedule_with_backoff(
  self : TimerWheel,
  sched : @moonward.Schedule[Unit, Out],
  job : () -> Bool,
) -> Unit {
  let runner = sched.start(now=self.now_ns)
  fn step() -> Unit {
    if job() {
      return ()
    }
    let dec = runner.next((), now=self.now_ns)
    if dec.cont {
      let _ = self.schedule_after(dec.delay.nanos, step)
    }
  }

  step()
}
