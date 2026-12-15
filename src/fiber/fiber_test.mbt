// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "CoroFiber asymmetric yield/resume across all 4 targets" {
  let f : @fiber.CoroFiber[Int32] = @fiber.CoroFiber::new(async fn(y) {
    y.yield_(10)
    y.yield_(20)
    y.yield_(30)
  })
  @test.assert_eq(f.resume_(), Some(10))
  @test.assert_eq(f.resume_(), Some(20))
  @test.assert_eq(f.resume_(), Some(30))
  @test.assert_eq(f.resume_(), None)
  @test.assert_eq(f.is_done(), true)

  let fg = @fiber.FiberGroup::new()
  let sym_log : Array[String] = []
  fg.spawn("a", async fn(ctx) {
    sym_log.push("a1")
    ctx.transfer_to("b")
    sym_log.push("a2")
  })
  fg.spawn("b", async fn(ctx) {
    sym_log.push("b1")
    ctx.transfer_to("a")
  })
  fg.run("a")
  @test.assert_eq(sym_log, ["a1", "b1", "a2"])
}

///|
test "FrameScheduler wait_frames, wait_seconds, and Signal" {
  let sig : @fiber.Signal[Int32] = @fiber.Signal::new()
  let seen : Array[Int32] = []
  sig.connect(fn(v) { seen.push(v) })
  sig.connect_once(fn(v) { seen.push(v * 10) })
  sig.emit(3)
  sig.emit(4)
  @test.assert_eq(seen, [3, 30, 4])
  @test.assert_eq(sig.listener_count(), 1)

  let fs = @fiber.FrameScheduler::new()
  let mut f_fired = false
  let mut t_fired = false
  fs.wait_frames(2, fn() { f_fired = true })
  fs.wait_seconds(0.02, fn() { t_fired = true })
  let _ = fs.step_frame(16_000_000L)
  @test.assert_eq((f_fired, t_fired), (false, false))
  let _ = fs.step_frame(16_000_000L)
  @test.assert_eq((f_fired, t_fired), (true, true))
  @test.assert_eq(fs.now_ns(), 32_000_000L)
}

///|
fn nested_helper_3(log : Array[Int32]) -> Unit {
  log.push(2)
  @fiber.StackfulFiber::yield_now()
  log.push(4)
}

///|
fn nested_helper_2(log : Array[Int32]) -> Unit {
  nested_helper_3(log)
}

///|
fn nested_helper_1(log : Array[Int32]) -> Unit {
  nested_helper_2(log)
}

///|
test "StackfulFiber nested non-async yield and symmetric transfer" {
  let log : Array[Int32] = []
  let f = @fiber.StackfulFiber::spawn(fn() {
    log.push(1)
    nested_helper_1(log)
    log.push(5)
  })
  if @fiber.is_native_stackful() {
    @test.assert_eq(f.resume_(), true)
    log.push(3)
    @test.assert_eq(f.resume_(), false)
    @test.assert_eq(f.is_done(), true)
    @test.assert_eq(log, [1, 2, 3, 4, 5])
  } else {
    @test.assert_eq(f.resume_(), false)
    @test.assert_eq(f.is_done(), true)
    @test.assert_eq(log, [1, 2, 4, 5])
  }
  f.destroy()

  if @fiber.is_native_stackful() {
    let trace : Array[String] = []
    let mut b_ref : @fiber.StackfulFiber? = None
    let a = @fiber.StackfulFiber::spawn(fn() {
      trace.push("a1")
      match b_ref {
        Some(b) => @fiber.StackfulFiber::transfer_to(b)
        None => ()
      }
      trace.push("a2")
    })
    let b = @fiber.StackfulFiber::spawn(fn() {
      trace.push("b1")
      @fiber.StackfulFiber::transfer_to(a)
      trace.push("b2")
    })
    b_ref = Some(b)
    let _ = a.resume_()
    @test.assert_eq(trace, ["a1", "b1", "a2"])
    a.destroy()
    b.destroy()
  }
}
