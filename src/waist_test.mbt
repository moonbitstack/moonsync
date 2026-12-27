// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct FlagClosable {
  log : Array[String]
  name : String
}

///|
impl @moonsync.Closable for FlagClosable with fn close_sync(self) {
  self.log.push(self.name)
}

///|
test "Event choice algebra: | priority, ^ fairness, with_nack, try_wait/wait_sync" {
  let mut nack_called = false
  let high : @moonsync.Event[String] = @moonsync.Event::always("high")
  let low : @moonsync.Event[String] = @moonsync.Event::always("low").with_nack(fn() {
    nack_called = true
  })
  let picked = (high | low).try_wait()
  @test.assert_eq(picked, Some("high"))
  @test.assert_eq(nack_called, true)

  let fair = (@moonsync.Event::always(1) ^ @moonsync.Event::always(2)).wait_sync()
  @test.assert_eq(fair == 1 || fair == 2, true)
}

///|
test "Loan/Sample and OwnedBytes enforce single-ownership post-publish refusal" {
  let ob = @moonsync.OwnedBytes::new(b"hello")
  @test.assert_eq(ob.take(), b"hello")
  @test.assert_eq(ob.is_consumed(), true)
  let second : Result[Bytes, @moonsync.SyncError] = Ok(ob.take()) catch {
    e => Err(e)
  }
  @test.assert_eq(second, Err(@moonsync.SyncError::Closed))

  let loan : @moonsync.Loan[Int32] = @moonsync.Loan::new(10)
  loan.write(42)
  let sample = loan.publish()
  @test.assert_eq(sample.read(), 42)
  let post : Result[Unit, @moonsync.SyncError] = Ok(loan.write(99)) catch {
    e => Err(e)
  }
  @test.assert_eq(post, Err(@moonsync.SyncError::Closed))
}

///|
test "LocalKey, CancelToken hierarchy, bracket, and Scope::retry with moonward.Schedule" {
  let key : @moonsync.LocalKey[String] = @moonsync.LocalKey::new(default="root")
  let seen = key.with_val("req-1", fn() { key.get() })
  @test.assert_eq(seen, "req-1")
  @test.assert_eq(key.get(), "root")

  let parent = @moonsync.CancelToken::new()
  let child = parent.child()
  parent.cancel()
  @test.assert_eq(child.is_cancelled(), true)

  let closed : Array[String] = []
  let res : Result[Int32, Error] = Ok(
    @moonsync.bracket_sync(
      acquire=fn() { 1 },
      release=fn(_) { closed.push("released") },
      use_=fn(_) raise { raise @moonsync.SyncError::Timeout },
    ),
  ) catch {
    e => Err(e)
  }
  @test.assert_eq(res is Err(@moonsync.SyncError::Timeout), true)
  @test.assert_eq(closed, ["released"])

  let order : Array[String] = []
  let clock = @moonsync.SimClock::new()
  let mut attempts : Int32 = 0
  let val = @moonsync.run_sync(fn(s) raise {
    s.manage({ log: order, name: "first", })
    s.manage({ log: order, name: "second", })
    let sched : @moonward.Schedule[@moonsync.SyncError, Int32] = @moonward.Schedule::recurs(
      3,
    )
    s.retry(schedule=sched, clock~, fn() raise @moonsync.SyncError {
      attempts = attempts + 1
      if attempts < 3 {
        raise @moonsync.SyncError::Timeout
      }
      77
    })
  })
  @test.assert_eq(val, 77)
  @test.assert_eq(attempts, 3)
  @test.assert_eq(order, ["second", "first"])
}

///|
test "SyncConfig::resolve, Event::choose/prepare, and Transfer decode_bytes" {
  let cfg = @moonsync.SyncConfig::resolve(coop_budget=128, max_concurrency=64)
  @test.assert_eq(cfg.coop_budget, 128)
  @test.assert_eq(cfg.max_concurrency, 64)

  let mut nacks = 0
  let evs : Array[@moonsync.Event[Int32]] = [
    @moonsync.Event::never(),
    @moonsync.Event::always(7),
    @moonsync.Event::always(9).with_nack(fn() { nacks += 1 }),
  ]
  @test.assert_eq(@moonsync.Event::choose(evs[:]).try_wait(), Some(7))
  @test.assert_eq(nacks, 1)
  @test.assert_eq(
    @moonsync.Event::prepare(fn() { @moonsync.Event::always(99) }).try_wait(),
    Some(99),
  )

  let enc = @moonsync.Transfer::encode_bytes(123456)
  let dec : Int32 = @moonsync.Transfer::decode_bytes(enc[:])
  @test.assert_eq(dec, 123456)
}
