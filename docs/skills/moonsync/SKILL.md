---
name: moonsync
description: "Unified async, concurrency, parallelism, and zero-copy IPC foundation for MoonBit: structured scopes, first-class Event selection, lock-free channels, STM, stackless/stackful fibers, shared-memory arenas, actors, deterministic data parallelism, and DPOR verification."
---

# moonsync

Use `moonbitstack/moonsync` as the single concurrency, parallelism, and IPC foundation across `wasm`, `wasm-gc`, `js`, and `native`.

## Install

```moonbit
// moon.mod
import {
  "moonbitstack/moonsync@0.0.1",
}
```

## Selectable Events & Channels

```moonbit
test {
  let ch : @chan.Spsc[Int32] = @chan.Spsc::new(capacity=4)
  assert_eq(ch.try_send(7), true)
  let v = ch.recv_event().try_wait()
  assert_eq(v, Some(7))
}
```

## Composable STM Transactions

```moonbit
test {
  let a = @lock.TVar::new(10)
  let b = @lock.TVar::new(20)
  @lock.atomically(tx => {
    let x = tx.read(a)
    let y = tx.read(b)
    tx.write(a, x - 5)
    tx.write(b, y + 5)
  })
  let sum = @lock.atomically(tx => tx.read(a) + tx.read(b))
  assert_eq(sum, 30)
}
```
