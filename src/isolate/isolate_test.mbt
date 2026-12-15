// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Metamorphic equivalence across all 4 IsolateBackends" {
  let backends : Array[&@isolate.IsolateBackend] = [
    @isolate.LocalBackend::new(),
    @isolate.ProcessShmBackend::new(),
    @isolate.WorkerWasmBackend::new(),
    @isolate.NativeJobBackend::new(),
  ]
  let outputs : Array[Bytes] = []
  for b in backends {
    let pool = @isolate.IsolatePool::new(b)
    let task = pool.submit_owned(@sync.OwnedBytes::new(b"abc"), fn(in_bytes) {
      let arr : Array[Byte] = Array(capacity=in_bytes.length())
      for i in 0..<in_bytes.length() {
        arr.push((in_bytes[i].to_int() + 1).to_byte())
      }
      Bytes::from_array(arr[:])
    })
    let out = task.join_sync().take()
    outputs.push(out)
  }
  for o in outputs {
    @test.assert_eq(o, b"bcd")
  }
}

///|
priv enum CounterMsg {
  Inc(Int32)
  Get(@chan.OneshotTx[Int32])
  Boom
}

///|
test "ActorSystem tell, ask_sync, dead-letter, and OTP supervision" {
  let sys = @isolate.ActorSystem::new(
    policy=@isolate.OneForOne::new(max_restarts=2),
  )
  let mut total = 0
  let actor : @isolate.ActorRef[CounterMsg] = sys.spawn("counter", capacity=2, msg => {
    match msg {
      Inc(n) => total += n
      Get(tx) => {
        let _ = tx.send(total)
      }
      Boom => fail("simulated actor crash")
    }
  })
  actor.tell_sync(Inc(5))
  actor.tell_sync(Inc(7))
  // Mailbox full -> dead letter
  @test.assert_eq(actor.try_tell(Inc(1)), false)
  @test.assert_eq(actor.dead_letter_count(), 1)
  let _ = actor.drain()
  let ans = actor.ask_sync(tx => Get(tx))
  @test.assert_eq(ans, 12)

  // First 2 crashes restart, 3rd stops under OneForOne(max_restarts=2)
  actor.tell_sync(Boom)
  let _ = actor.drain()
  @test.assert_eq(actor.restart_count(), 1)
  @test.assert_eq(actor.is_stopped(), false)
  actor.tell_sync(Boom)
  let _ = actor.drain()
  @test.assert_eq(actor.restart_count(), 2)
  actor.tell_sync(Boom)
  let _ = actor.drain()
  @test.assert_eq(actor.is_stopped(), true)
}
