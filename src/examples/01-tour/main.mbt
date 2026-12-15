// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn main {
  // 1. Structured Scope + Event selection (|)
  let scope = @sync.Scope::new()
  let ch1 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  let ch2 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  ch2.try_send(42) |> ignore
  let picked = (ch1.recv_event() | ch2.recv_event()).try_wait()
  println("event picked: " + picked.unwrap_or(-1).to_string())

  // 2. Lazy Stream via @moonstl/spec.Transducer
  let xf = @spec.Transducer::filtering(fn(x : Int32) { x % 2 == 0 }).and_then(
    @spec.Transducer::mapping(fn(x) { x * 10 }),
  )
  let streamed = @stream.Stream::from_array([1, 2, 3, 4, 5, 6][:])
    .via(xf)
    .collect()
  println("streamed count: " + streamed.length().to_string())

  // 3. Zero-copy ShmArena loan -> publish -> Sample -> release
  try {
    let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=64)
    let loan = arena.loan()
    loan.write_bytes(b"zero-copy-ipc"[:])
    let sample = arena.publish(loan)
    println("shm bytes len: " + sample.read_bytes().length().to_string())
    sample.release()
    arena.close()
  } catch {
    err => println("shm error: " + Show::to_string(err))
  }

  // 4. Bitwise-deterministic parallel float reduction
  let det = @par.par_reduce_det([1.0e16, 1.0, -1.0e16, 0.5][:], workers=8)
  println("par_reduce_det: " + det.to_string())

  // 5. Virtual-time SimDriver (24h sleep in microseconds)
  let sim = @rt.SimDriver::new()
  let mut fired = false
  let _ = sim.timers.schedule_after(86_400_000_000_000L, fn() { fired = true })
  let _ = sim.run_all_virtual()
  println("sim 24h fired: " + fired.to_string())

  // 6. ActorSystem ask_sync
  let sys = @isolate.ActorSystem::new()
  let actor : @isolate.ActorRef[@chan.OneshotTx[String]] = sys.spawn(
    "greeter",
    fn(tx) { let _ = tx.send("hello from actor") },
  )
  try {
    let reply = actor.ask_sync(tx => tx)
    println("actor reply: " + reply)
  } catch {
    err => println("actor error: " + Show::to_string(err))
  }
  scope.close_all()
}
