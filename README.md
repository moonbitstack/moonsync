<p align="center"><img src="docs/assets/logo.svg" width="144" height="80" alt=""></p>

<h1 align="center">moonsync</h1>

<p align="center">Unified asynchronous, concurrent, parallel and zero-copy IPC foundation for MoonBit.</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonsync/">Home</a> &middot;
  <a href="docs/guide.html">Guide</a> &middot;
  <a href="docs/api.html">API</a> &middot;
  <a href="https://mooncakes.io/docs/moonbitstack/moonsync">mooncakes</a>
</p>

`moonsync` keeps coroutines, stackful fibers, OS threads and isolated processes on one commit graph: one `Scope`, one `Task[T]`, one `Event[T]` algebra, one deterministic clock and one set of three-verb channels (`try_` / plain / `_sync`). It compiles to `wasm`, `wasm-gc`, `js` and `native`.

## Install

```moonbit
// moon.mod
import {
  "moonbitstack/moonsync",
}
```

Bind the root package as `@sync` with `import { "moonbitstack/moonsync" @sync }`; subpackages such as `chan`, `lock`, `rt`, `fiber`, `shm`, `par` and `loom` are imported directly from the same module.

## Quick start

### Event selection and channels

```moonbit
test {
  let c1 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  let c2 : @chan.Mpmc[Int32] = @chan.Mpmc::new(capacity=4)
  let _ = c2.try_send(42)
  // Left-biased deterministic priority (`|`); use `^` for fair choice.
  let selected = (c1.recv_event() | c2.recv_event()).try_wait()
  assert_eq(selected, Some(42))
}
```

### Composable STM transactions

```moonbit
test {
  let a : @lock.TVar[Int32] = @lock.TVar::new(10)
  let b : @lock.TVar[Int32] = @lock.TVar::new(20)
  @lock.atomically(fn(tx) {
    let x = tx.read(a)
    let y = tx.read(b)
    tx.write(a, x - 5)
    tx.write(b, y + 5)
  })
  let sum = @lock.atomically(fn(tx) { tx.read(a) + tx.read(b) })
  assert_eq(sum, 30)
}
```

### Virtual time and deterministic replay

```moonbit
test {
  let sim = @rt.SimDriver::new()
  let mut fired = false
  let _ = sim.timers.schedule_after(86_400_000_000_000L, fn() { fired = true })
  let _ = sim.run_all_virtual()
  assert_eq(fired, true)
  assert_eq(sim.timers.now_ns(), 86_400_000_000_000L)
}
```

### Zero-copy shared memory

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

## What is inside

| Area | Packages and entry points |
| :-- | :-- |
| Facade | `Scope`, `Task[T]`, `Event[T]` (`a \| b` priority, `a ^ b` fair, `with_nack`), `CancelToken`, `LocalKey`, `Transfer`, `Clock`, `Executor`, `Driver` |
| Runtime | `rt`: `Runtime` with run-next handoff, `TimerWheel`, `SimDriver`, `FrameDriver`, `ProactorDriver`, `WaitGraph` |
| Fibers | `fiber`: `CoroFiber`, stackful `StackfulFiber`, `FrameScheduler`, `Signal`, `FiberGroup` |
| Channels | `chan`: `Spsc`, `Mpmc`, rendezvous, `bounded_bytes`, `Oneshot`, `Watch`, `Broadcast`, `BytePipe` |
| Synchronization | `lock`: `Mutex`, `RwLock`, pluggable `WaitPolicy`, `Semaphore`, `Barrier`, `Drain`, `WaitGroup`, `Latch`, `OnceCell`, `LazyLock`, `SeqLock`, `TripleBuffer`, `RcuCell`, `FlightGroup`, `BatchGather`, TL2 `Stm` |
| Shared memory and IPC | `shm`: `ShmArena` (`loan` / `publish` / `Sample` / `release`), `ShmRing`, `Blackboard`, `AutoIpc`, `OsShmRegion` |
| Parallelism | `par`: `Spliterator`, `par_for`, `par_map`, `par_reduce_det`, `par_scan`, `par_sort`, `TaskGraph`, `ComputePool`, `IoPool`, `AsyncComputePool` |
| Lock-free containers | `conc`: `Ebr`, `HazardPtr`, `TreiberStack`, `WorkStealingDeque`, `ConcMap`, `ConcArt` |
| Actors and isolation | `isolate`: `ActorSystem`, `ActorRef`, OTP supervision policies, four isolate backends |
| Verification | `loom`: DPOR explorer, TSO store-buffer model, trace reports, `check_linearizable`; `laws` and `laws/proof` conservation laws |
| Tooling and bridges | `cmd/syncgen` (`#sync.actor`, `#sync.pod_msg`), `compat` (`moonbitlang/async` queues and clocks) |

## Semantics

- **Priority is explicit.** `a | b` is left-biased and deterministic, so a cancellation branch on the left is never starved. `a ^ b` is fair and pseudo-random.
- **Nack releases losers.** Branches not selected in a choice receive their `with_nack` callback immediately.
- **Structured cleanup.** `bracket`, `bracket_sync`, `with_resource` and `Scope::defer_fn` run teardown on the error path as well as success; scope resources close in LIFO order.
- **Shared state has two shapes.** Locks expose closure-scoped `with_lock` so guards cannot cross suspension points; multi-variable invariants use `TVar` / `atomically` / `or_else` without a lock order.
- **Time is injectable.** Timers, retries and scheduling read `Clock`; `SimDriver` replaces wall time with a virtual clock that reaches a 24-hour deadline immediately.
- **Zero-copy ownership is single-use.** `ShmArena::publish` consumes the `ShmLoan`; publishing it twice is rejected, and samples are released with reference counting.

## Conformance

CI verifies all targets on `ubuntu-26.04`, `macos-26`, and `windows-2025`, and runs a parallel `conformance` job covering `moon prove src/laws` formal invariants, `scripts/verify_wmm.py`, `scripts/gen_api.py`.

## License

Apache-2.0. See `LICENSE`.
