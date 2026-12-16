# moonsync

Unified async, concurrency, parallelism, and zero-copy IPC foundation for MoonBit across `wasm`, `wasm-gc`, `js`, and `native`.

## Install

```moonbit
// moon.mod
import {
  "moonbitstack/moonsync@0.0.1",
}
```

## Quick Start

### Channels and First-Class Event Selection

```moonbit
test {
  let c1 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  let c2 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  assert_eq(c2.try_send(42), true)
  // Left-biased deterministic priority choice (`|`)
  let selected = (c1.recv_event() | c2.recv_event()).try_wait()
  assert_eq(selected, Some(42))
}
```

### Zero-Copy Shared Memory Arena (`loan -> publish -> release`)

```moonbit
test {
  let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=64)
  let loan = arena.loan()
  loan.write_bytes(b"hello-shm"[:])
  let sample = arena.publish(loan)
  assert_eq(sample.read_bytes(), b"hello-shm")
  sample.release()
  assert_eq(arena.free_slots(), 2)
  arena.close()
}
```

### Deterministic Parallelism and Virtual Time

```moonbit
test {
  let xs : Array[Double] = [1.0e16, 1.0, -1.0e16, 0.5]
  let a = @par.par_reduce_det(xs[:], workers=1)
  let b = @par.par_reduce_det(xs[:], workers=8)
  assert_eq(a.reinterpret_as_uint64(), b.reinterpret_as_uint64())

  let sim = @rt.SimDriver::new()
  let mut fired = false
  let _ = sim.timers.schedule_after(86_400_000_000_000L, fn() { fired = true })
  let _ = sim.run_all_virtual()
  assert_eq(fired, true)
}
```

## Architecture

- Root waist (`moonsync`): `Scope`, `Task[T]`, `Event[T]` (`|` priority / `^` fair), `CancelToken`, `Local[T]`, `Transfer` (`OwnedBytes`, `LoanMut[T]`), `Sink`/`Source`/`EventSource`/`Clock`/`Executor`/`Driver`.
- Tier 1: `atomic` (cache-padded atomics, ABA-safe `TaggedPtr`, `Futex`, `fence`), `rt` (`Slab`, `Runtime`, `TimerWheel`, `FrameDriver`, `SimDriver`, `ProactorDriver`, `WaitGraph`), `conc` (`Ebr`/`HazardPtr`, `TreiberStack`, `WorkStealingDeque`, `ConcMap`, `ConcArt`).
- Tier 2: `lock` (`Mutex`/`RwLock` + `WaitPolicy`, `Semaphore`, `Barrier`, `WaitGroup`, `Latch`, `Drain`, `OnceCell`, `LazyLock`, `FlightGroup`, `BatchGather`, `SeqLock`, `TripleBuffer`, `RcuCell`, TL2 `Stm`), `chan` (`Spsc`, `Mpmc`/`Mpsc`, `Oneshot`, `Watch`, `Broadcast`, `BytePipe`), `stream` (lazy backpressure `Stream` + `@moonstl/spec.Transducer`), `fiber` (`CoroFiber`, `FiberGroup`, `FrameScheduler`, `Signal`, native `StackfulFiber`).
- Tier 3: `shm` (`OsShmRegion`, `ShmArena`, `ShmRing`, `Blackboard`, `AutoIpc`), `isolate` (`IsolateBackend`, `ActorSystem`, OTP supervision), `par` (`par_for`/`par_map`/`par_reduce_det`/`par_scan`/`par_sort`, `TaskGraph`, 3-tier pools).
- Tier 4: `loom` (DPOR + TSO store-buffer + linearizability checker), `laws`, `cmd/syncgen`, `compat` (`moonbitlang/async` bridge).

## Conformance

`src/laws/proof` verifies 8 deductive theorems via `moon prove`, `scripts/verify_wmm.py` proves 8 protocols across 5 weak memory models (`x86-TSO`, `ARMv8-A`, `RISC-V-RVWMO`, `C11`, `Wasm`) via Z3 SMT, and `moonsync/loom` exhaustively model-checks interleavings via DPOR in the `conformance` CI job.
