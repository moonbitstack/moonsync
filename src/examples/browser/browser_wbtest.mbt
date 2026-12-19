// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn parse_export(text : String) -> Json {
  @json.parse(text[:]) catch {
    _ => abort("browser demo returned invalid JSON")
  }
}

///|
fn field(doc : Json, key : String) -> Json {
  match doc {
    Object(map) =>
      match map.get(key) {
        Some(value) => value
        None => abort("missing field: \{key}")
      }
    _ => abort("expected JSON object for field: \{key}")
  }
}

///|
fn items(doc : Json) -> Array[Json] {
  match doc {
    Array(values) => values
    _ => abort("expected JSON array")
  }
}

///|
fn as_num(doc : Json) -> Double {
  match doc {
    Number(value, ..) => value
    _ => abort("expected JSON number")
  }
}

///|
fn as_bool(doc : Json) -> Bool {
  match doc {
    True => true
    False => false
    _ => abort("expected JSON boolean")
  }
}

///|
fn as_str(doc : Json) -> String {
  match doc {
    String(value) => value
    _ => abort("expected JSON string")
  }
}

///|
test "browser overview exercises runtime, events, STM, parallel reduction, loom and shm" {
  let doc = parse_export(demo_overview())
  assert_eq(as_bool(field(doc, "ok")), true)
  assert_eq(as_bool(field(doc, "sim_fired")), true)
  assert_eq(as_num(field(doc, "sim_virtual_ns")), 86400000000000.0)
  assert_eq(as_num(field(doc, "event_pick")), 1.0)
  assert_eq(as_num(field(doc, "stm_sum")), 30.0)
  assert_eq(as_bool(field(doc, "par_deterministic")), true)
  assert_eq(as_bool(field(doc, "loom_cas_passed")), true)
  assert_eq(as_bool(field(doc, "shm_roundtrip")), true)
}

///|
test "browser sim driver fires all timers across virtual hours" {
  let doc = parse_export(demo_sim(24))
  assert_eq(as_bool(field(doc, "ok")), true)
  assert_eq(as_num(field(doc, "hours")), 24.0)
  assert_eq(as_num(field(doc, "final_ns")), 86400000000000.0)
  assert_eq(as_num(field(doc, "steps")) >= 1.0, true)
  let timers = items(field(doc, "timers"))
  assert_eq(timers.length(), 3)
  for timer in timers {
    assert_eq(as_bool(field(timer, "fired")), true)
  }
  let clamped = parse_export(demo_sim(120))
  assert_eq(as_num(field(clamped, "hours")), 48.0)
}

///|
test "browser event algebra reports priority winner, nacks and suspended state" {
  let priority = parse_export(demo_event(true, true, false))
  assert_eq(as_str(field(priority, "picked")), "left")
  assert_eq(as_bool(field(priority, "waiting")), false)
  assert_eq(items(field(priority, "nacked")).length(), 1)
  assert_eq(as_str(items(field(priority, "nacked"))[0]), "right")

  let single = parse_export(demo_event(false, true, false))
  assert_eq(as_str(field(single, "picked")), "right")
  assert_eq(as_str(items(field(single, "nacked"))[0]), "left")

  let waiting = parse_export(demo_event(false, false, false))
  assert_eq(as_bool(field(waiting, "waiting")), true)
  assert_eq(items(field(waiting, "nacked")).length(), 0)

  let fair = parse_export(demo_event(true, true, true))
  let picked = as_str(field(fair, "picked"))
  assert_eq(picked == "left" || picked == "right", true)
  assert_eq(as_bool(field(fair, "waiting")), false)
}

///|
test "browser STM or_else rolls back the retried branch and commits the fallback" {
  let doc = parse_export(demo_stm(100, 50, 20))
  assert_eq(as_bool(field(doc, "ok")), true)
  assert_eq(as_num(field(doc, "a_after")), 100.0)
  assert_eq(as_num(field(doc, "b_after")), 30.0)
  assert_eq(as_num(field(doc, "a_version")), 0.0)
  assert_eq(as_num(field(doc, "b_version")), 1.0)
  assert_eq(as_bool(field(doc, "left_rolled_back")), true)
  assert_eq(as_num(field(doc, "sum_after")), 130.0)
}

///|
test "browser schedule doubles from base and accumulates virtual waits" {
  let doc = parse_export(demo_schedule(5, 100))
  assert_eq(as_bool(field(doc, "ok")), true)
  assert_eq(as_num(field(doc, "base_ms")), 100.0)
  let steps = items(field(doc, "steps"))
  assert_eq(steps.length(), 5)
  let expected = [100.0, 200.0, 400.0, 800.0, 1600.0]
  for i in 0..<5 {
    assert_eq(as_num(field(steps[i], "delay_ms")), expected[i])
  }
  assert_eq(as_num(field(doc, "total_ms")), 3100.0)
}

///|
test "browser loom finds the TSO Dekker counterexample and passes with fences" {
  let broken = parse_export(demo_loom(false, true))
  assert_eq(as_bool(field(broken, "passed")), false)
  assert_eq(items(field(broken, "counterexample")).length() > 0, true)

  let fixed = parse_export(demo_loom(true, true))
  assert_eq(as_bool(field(fixed, "passed")), true)
  assert_eq(items(field(fixed, "counterexample")).length(), 0)
}
