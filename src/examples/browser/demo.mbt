// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn json_obj(pairs : Array[(String, Json)]) -> Json {
  let map : Map[String, Json] = Map([])
  for item in pairs {
    map[item.0] = item.1
  }
  Json::object(map)
}

///|
fn json_strings(values : Array[String]) -> Json {
  let out : Array[Json] = []
  for value in values {
    out.push(Json::string(value))
  }
  Json::array(out)
}

///|
fn json_error(err : Error) -> Json {
  json_obj([("ok", Json::boolean(false)), ("error", Json::string("\{err}"))])
}

///|
/// Runs one deterministic pass across the runtime, event algebra, STM,
/// deterministic reduction, loom and shared memory for the homepage log.
#export_name("demo_overview")
pub fn demo_overview() -> String {
  let result : Json = try {
    let sim = @rt.SimDriver::new()
    let mut fired = false
    let _ = sim.timers.schedule_after(86_400_000_000_000L, fn() { fired = true })
    let steps = sim.run_all_virtual()
    let virtual_ns = sim.timers.now_ns()

    let picked = (@sync.Event::always(1) | @sync.Event::always(2))
      .try_wait()
      .unwrap_or(0)

    let a = @lock.TVar::new(10)
    let b = @lock.TVar::new(20)
    let _ = @lock.atomically(fn(tx) {
      let x = tx.read(a)
      let y = tx.read(b)
      tx.write(a, x - 5)
      tx.write(b, y + 5)
    })
    let sum = @lock.atomically(fn(tx) { tx.read(a) + tx.read(b) })

    let xs : Array[Double] = [1.0e16, 1.0, -1.0e16, 0.5]
    let one = @par.par_reduce_det(xs[:], workers=1)
    let eight = @par.par_reduce_det(xs[:], workers=8)
    let par_det = one.reinterpret_as_uint64() == eight.reinterpret_as_uint64()

    let cas : Array[Array[@loom.Op]] = [
      [@loom.Cas(var_id=0, expected=0, desired=1, reg=1)],
      [@loom.Cas(var_id=0, expected=0, desired=1, reg=2)],
    ]
    let report = @loom.explore(cas, fn(mem, regs) {
      mem.get(0).unwrap_or(0) == 1 &&
      regs.get(1).unwrap_or(0) + regs.get(2).unwrap_or(0) == 1
    })
    let loom_cas = report.passed

    let shm_ok = try {
      let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=64)
      let loan = arena.loan()
      loan.write_bytes(b"sync"[:])
      let sample = arena.publish(loan)
      let got = sample.read_bytes()
      sample.release()
      arena.close()
      got == b"sync"
    } catch {
      _ => false
    }

    json_obj([
      ("ok", Json::boolean(true)),
      ("sim_fired", Json::boolean(fired)),
      ("sim_steps", Json::number(steps.to_double())),
      ("sim_virtual_ns", Json::number(virtual_ns.to_double())),
      ("event_pick", Json::number(picked.to_double())),
      ("stm_sum", Json::number(sum.to_double())),
      ("par_deterministic", Json::boolean(par_det)),
      ("loom_cas_passed", Json::boolean(loom_cas)),
      ("shm_roundtrip", Json::boolean(shm_ok)),
    ])
  } catch {
    err => json_error(err)
  }
  result.stringify()
}

///|
/// Steps a SimDriver through a vertical of requested hours and records every
/// timer deadline that fired.
#export_name("demo_sim")
pub fn demo_sim(hours : Int32) -> String {
  let total_hours = if hours <= 0 {
    24
  } else if hours > 48 {
    48
  } else {
    hours
  }
  let timers = @rt.SimDriver::new()
  let fired : Array[Bool] = [false, false, false]
  let labels = ["warm", "batch", "deadline"]
  let due : Array[Int64] = [
    900L * 1_000_000_000L,
    3_600L * 1_000_000_000L,
    total_hours.to_int64() * 3_600_000_000_000L,
  ]
  let _ = timers.timers.schedule_after(due[0], fn() { fired[0] = true })
  let _ = timers.timers.schedule_after(due[1], fn() { fired[1] = true })
  let _ = timers.timers.schedule_after(due[2], fn() { fired[2] = true })
  let steps = timers.run_all_virtual()
  let final_ns = timers.timers.now_ns()
  let rows : Array[Json] = []
  for i in 0..<3 {
    rows.push(
      json_obj([
        ("label", Json::string(labels[i])),
        ("due_ns", Json::number(due[i].to_double())),
        ("fired", Json::boolean(fired[i])),
      ]),
    )
  }
  json_obj([
    ("ok", Json::boolean(true)),
    ("hours", Json::number(total_hours.to_double())),
    ("steps", Json::number(steps.to_double())),
    ("final_ns", Json::number(final_ns.to_double())),
    ("timers", Json::array(rows)),
  ]).stringify()
}

///|
/// Exercises the choice event algebra (`|` priority vs `^` fair) with
/// negative-acknowledgement callbacks on two oneshot channels.
#export_name("demo_event")
pub fn demo_event(left_ready : Bool, right_ready : Bool, fair : Bool) -> String {
  let (tx_a, rx_a) = @chan.oneshot()
  let (tx_b, rx_b) = @chan.oneshot()
  if left_ready {
    let _ = tx_a.send("left")
  }
  if right_ready {
    let _ = tx_b.send("right")
  }
  let nacks : Array[String] = []
  let e1 : @sync.Event[String] = rx_a
    .to_event()
    .with_nack(fn() { nacks.push("left") })
  let e2 : @sync.Event[String] = rx_b
    .to_event()
    .with_nack(fn() { nacks.push("right") })
  let combined = if fair { e1 ^ e2 } else { e1 | e2 }
  let picked = combined.try_wait()
  let picked_text = match picked {
    Some(value) => value
    None => ""
  }
  json_obj([
    ("ok", Json::boolean(true)),
    ("mode", Json::string(if fair { "fair ^" } else { "priority |" })),
    ("left_ready", Json::boolean(left_ready)),
    ("right_ready", Json::boolean(right_ready)),
    ("waiting", Json::boolean(picked is None)),
    ("picked", Json::string(picked_text)),
    ("nacked", json_strings(nacks)),
  ]).stringify()
}

///|
/// Runs a TL2 transaction whose left branch writes `a` and then calls
/// `retry()`, falling through to `or_else` which writes `b`.
#export_name("demo_stm")
pub fn demo_stm(initial_a : Int32, initial_b : Int32, delta : Int32) -> String {
  let result : Json = try {
    let a = @lock.TVar::new(initial_a)
    let b = @lock.TVar::new(initial_b)
    let _ : Unit = @lock.atomically(tx => {
      @lock.or_else(
        tx,
        t => {
          t.write(a, t.read(a) + delta)
          t.retry()
        },
        t => t.write(b, t.read(b) - delta),
      )
    })
    let pair = @lock.atomically(fn(tx) { (tx.read(a), tx.read(b)) })
    let va = @lock.atomically(fn(tx) { tx.read(a) })
    let vb = @lock.atomically(fn(tx) { tx.read(b) })
    json_obj([
      ("ok", Json::boolean(true)),
      ("a_before", Json::number(initial_a.to_double())),
      ("b_before", Json::number(initial_b.to_double())),
      ("a_after", Json::number(pair.0.to_double())),
      ("b_after", Json::number(pair.1.to_double())),
      ("a_version", Json::number(a.version().to_double())),
      ("b_version", Json::number(b.version().to_double())),
      ("sum_after", Json::number((va + vb).to_double())),
      ("left_rolled_back", Json::boolean(pair.0 == initial_a)),
    ])
  } catch {
    err => json_error(err)
  }
  result.stringify()
}

///|
/// Drives a moonward exponential Schedule from now = 0 and returns each delay
/// step and the accumulated virtual time.
#export_name("demo_schedule")
pub fn demo_schedule(attempts : Int32, base_ms : Int32) -> String {
  let count = if attempts <= 0 {
    1
  } else if attempts > 8 {
    8
  } else {
    attempts
  }
  let base = if base_ms <= 0 {
    10
  } else if base_ms > 1000 {
    1000
  } else {
    base_ms
  }
  let schedule : @moonward.Schedule[Unit, @moondate.Span] = @moonward.Schedule::exponential(
    @moondate.Span::new(millis=base.to_int64()),
    factor=2.0,
    cap=@moondate.Span::new(seconds=60L),
  )
  let runner = schedule.start(now=0L)
  let mut now = 0L
  let rows : Array[Json] = []
  for i in 0..<count {
    let decision = runner.next((), now~, random=0.0)
    now = now + decision.delay.nanos
    rows.push(
      json_obj([
        ("step", Json::number((i + 1).to_double())),
        (
          "delay_ms",
          Json::number((decision.delay.nanos / 1_000_000L).to_double()),
        ),
        ("at_ms", Json::number((now / 1_000_000L).to_double())),
        ("cont", Json::boolean(decision.cont)),
      ]),
    )
  }
  json_obj([
    ("ok", Json::boolean(true)),
    ("base_ms", Json::number(base.to_double())),
    ("total_ms", Json::number((now / 1_000_000L).to_double())),
    ("steps", Json::array(rows)),
  ]).stringify()
}

///|
/// Explores the Dekker litmus program under DPOR with optional TSO store
/// buffering, returning the minimal counterexample trace when one exists.
#export_name("demo_loom")
pub fn demo_loom(use_fence : Bool, tso : Bool) -> String {
  let t0 : Array[@loom.Op] = [@loom.Store(var_id=0, val=1)]
  if use_fence {
    t0.push(@loom.Fence)
  }
  t0.push(@loom.Load(var_id=1, reg=1))
  let t1 : Array[@loom.Op] = [@loom.Store(var_id=1, val=1)]
  if use_fence {
    t1.push(@loom.Fence)
  }
  t1.push(@loom.Load(var_id=0, reg=2))
  let config = @loom.LoomConfig::new(max_schedules=512, tso_store_buffer=tso)
  let report = @loom.explore(
    [t0, t1],
    fn(_mem, regs) {
      !(regs.get(1).unwrap_or(0) == 0 && regs.get(2).unwrap_or(0) == 0)
    },
    config~,
  )
  let trace : Array[Json] = []
  match report.counterexample {
    Some(steps) =>
      for step in steps {
        trace.push(
          json_obj([
            ("tid", Json::number(step.tid.to_double())),
            ("pc", Json::number(step.pc.to_double())),
            ("op", Json::string(step.op_desc)),
          ]),
        )
      }
    None => ()
  }
  json_obj([
    ("ok", Json::boolean(true)),
    ("fence", Json::boolean(use_fence)),
    ("tso", Json::boolean(tso)),
    ("passed", Json::boolean(report.passed)),
    ("explored", Json::number(report.explored.to_double())),
    ("pruned", Json::number(report.pruned.to_double())),
    ("counterexample", Json::array(trace)),
  ]).stringify()
}
