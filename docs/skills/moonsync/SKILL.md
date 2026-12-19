---
name: moonsync
description: "Unified async, concurrency, parallelism, and zero-copy IPC foundation for MoonBit: structured scopes, first-class event selection, lock-free channels, transactional memory, fibers, shared-memory arenas, actors, deterministic data parallelism, and DPOR verification."
---

# moonsync

Use `moonbitstack/moonsync` as the single concurrency, parallelism and IPC foundation across `wasm`, `wasm-gc`, `js` and `native`. The root package is imported as `@sync`; subpackages live under the same module (`chan`, `lock`, `rt`, `fiber`, `conc`, `shm`, `isolate`, `par`, `loom`).

## Install

```moonbit
// moon.mod
import {
  "moonbitstack/moonsync",
}
```

```moonbit
// File header
import {
  "moonbitstack/moonsync" @sync,
  "moonbitstack/moonsync/chan",
  "moonbitstack/moonsync/lock",
}
```

## Select over channels

`a | b` is left-biased deterministic priority; `a ^ b` is fair pseudo-random choice. `with_nack` fires on branches that lose the choice. Use `try_wait` for a non-blocking poll, `wait` inside async code, and `wait_sync` from ordinary threads.

```moonbit
test {
  let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity=4)
  assert_eq(ch.try_send(7), true)
  let v = ch.recv_event().try_wait()
  assert_eq(v, Some(7))
}
```

## Compose state with STM

`atomically` validates every read version before committing. `or_else` runs its fallback branch when the first branch calls `retry()`, rolling back the first branch's staged writes.

```moonbit
test {
  let a = @lock.TVar::new(10)
  let b = @lock.TVar::new(20)
  @lock.atomically(fn(tx) {
    let x = tx.read(a)
    let y = tx.read(b)
    tx.write(a, x - 5)
    tx.write(b, y + 5)
  })
  let sum = @lock.atomically(fn(tx) { tx.read(a) + tx.read(b) })
  assert_eq(sum, 30)

  let d = @lock.TVar::new(10)
  let fallback = @lock.atomically(tx => {
    @lock.or_else(
      tx,
      t => {
        t.write(d, 999)
        t.retry()
      },
      t => t.read(d),
    )
  })
  assert_eq(fallback, 10)
}
```

## Advance time without waiting

Timers, retries and rate logic read `Clock`. `SimDriver` steps virtual deadlines so tests covering hours finish immediately.

```moonbit
test {
  let sim = @rt.SimDriver::new()
  let mut fired = false
  let _ = sim.timers.schedule_after(3_600_000_000_000L, fn() { fired = true })
  let _ = sim.run_all_virtual()
  assert_eq(fired, true)
  assert_eq(sim.timers.now_ns(), 3_600_000_000_000L)
}
```

## Share memory without copying

`ShmArena::loan` reserves a slot, `publish` consumes the loan and freezes it into a reference-counted `ShmSample`, and `release` returns the slot to the arena. Publishing the same loan twice is rejected.

```moonbit
test {
  let arena = @shm.ShmArena::new(slot_count=2, slot_bytes=64)
  let loan = arena.loan()
  loan.write_bytes(b"payload"[:])
  let sample = arena.publish(loan)
  assert_eq(sample.read_bytes(), b"payload")
  sample.release()
  arena.close()
}
```

## Pitfalls

- `bracket`, `bracket_sync` and `with_resource` are the cleanup path; a plain `try`/`catch` does not shield release code from cancellation.
- A guard returned by `lock_sync` cannot cross an async suspension point; prefer `with_lock` / `with_read` closures.
- `Scope::go` returns a running task; join or cancel it before closing the scope so teardown stays deterministic.
- On `wasm-gc`, stackful fiber helpers depend on the host; check `@fiber.is_native_stackful()` before relying on stack switching.
