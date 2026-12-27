// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
async fn[T] async_suspend(cb : ((T) -> Unit) -> Unit) -> T noraise + nocancel = "%async.suspend"

///|
priv struct EventBranch[T] {
  try_poll : () -> T?
  subscribe : ((T) -> Unit) -> Unit
  nack : (() -> Unit)?
}

///|
/// First-class choice event algebra (F# `Hopac` / Reppy CML style).
/// - `a | b`: left-biased deterministic priority choice (cancel/control never starved)
/// - `a ^ b`: pseudo-random fair choice
/// - `try_wait` / `wait` / `wait_sync`: unified 3-verb commit
struct Event[T] {
  branches : Array[EventBranch[T]]
}

///|
priv struct FairSeed {
  mut state : UInt32
}

///|
let fair_seed : FairSeed = { state: 0x9e3779b9U, }

///|
fn next_fair_idx(n : Int32) -> Int32 {
  if n <= 1 {
    return 0
  }
  let mut x = fair_seed.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  fair_seed.state = x
  (x % n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
/// An event that is immediately ready with `value`.
pub fn[T] Event::always(value : T) -> Event[T] {
  {
    branches: [
      {
        try_poll: fn() { Some(value) },
        subscribe: fn(wake) { wake(value) },
        nack: None,
      },
    ],
  }
}

///|
/// An event that never becomes ready (useful as identity for `|`).
pub fn[T] Event::never() -> Event[T] {
  { branches: [], }
}

///|
/// Constructs a custom `Event[T]` from a non-blocking `try_poll` fast path,
/// a `subscribe(wake)` registration hook, and an optional `nack` callback.
pub fn[T] Event::from_poll(
  try_poll~ : () -> T?,
  subscribe~ : ((T) -> Unit) -> Unit,
  nack? : () -> Unit,
) -> Event[T] {
  { branches: [{ try_poll, subscribe, nack, }], }
}

///|
/// Dynamically combines `N` events in left-biased priority order (`Hopac Alt.choose`).
pub fn[T] Event::choose(events : ArrayView[Event[T]]) -> Event[T] {
  let combined : Array[EventBranch[T]] = []
  for ev in events {
    for b in ev.branches {
      combined.push(b)
    }
  }
  { branches: combined, }
}

///|
/// Lazily constructs an event at poll/subscribe time (`Hopac Alt.prepareFun`).
pub fn[T] Event::prepare(make : () -> Event[T]) -> Event[T] {
  {
    branches: [
      {
        try_poll: fn() { make().try_wait() },
        subscribe: fn(wake) {
          let inner = make()
          let mut fired = false
          for i in 0..<inner.branches.length() {
            (inner.branches[i].subscribe)(fn(v) {
              if !fired {
                fired = true
                fire_nacks(inner.branches, i)
                wake(v)
              }
            })
            if fired {
              break
            }
          }
        },
        nack: None,
      },
    ],
  }
}

///|
/// Maps the outcome of `self` using `f`.
pub fn[T, U] Event::map(self : Event[T], f : (T) -> U) -> Event[U] {
  let mapped : Array[EventBranch[U]] = []
  for b in self.branches {
    mapped.push({
      try_poll: fn() {
        match (b.try_poll)() {
          Some(v) => Some(f(v))
          None => None
        }
      },
      subscribe: fn(wake) { (b.subscribe)(fn(v) { wake(f(v)) }) },
      nack: b.nack,
    })
  }
  { branches: mapped, }
}

///|
/// Attaches a negative-acknowledgement callback invoked if this event is NOT
/// selected in a choice.
pub fn[T] Event::with_nack(self : Event[T], on_nack : () -> Unit) -> Event[T] {
  let wrapped : Array[EventBranch[T]] = []
  for b in self.branches {
    let prev = b.nack
    wrapped.push({
      try_poll: b.try_poll,
      subscribe: b.subscribe,
      nack: Some(fn() {
        match prev {
          Some(p) => p()
          None => ()
        }
        on_nack()
      }),
    })
  }
  { branches: wrapped, }
}

///|
/// Left-biased deterministic priority choice (`a | b`).
pub impl[T] BitOr for Event[T] with fn lor(self, other) {
  let combined : Array[EventBranch[T]] = []
  for b in self.branches {
    combined.push(b)
  }
  for b in other.branches {
    combined.push(b)
  }
  { branches: combined, }
}

///|
/// Pseudo-random fair choice (`a ^ b`).
pub impl[T] BitXOr for Event[T] with fn lxor(self, other) {
  let combined : Array[EventBranch[T]] = []
  let total = self.branches.length() + other.branches.length()
  if total == 0 {
    return { branches: [], }
  }
  let flip = next_fair_idx(2)
  if flip == 0 {
    for b in self.branches {
      combined.push(b)
    }
    for b in other.branches {
      combined.push(b)
    }
  } else {
    for b in other.branches {
      combined.push(b)
    }
    for b in self.branches {
      combined.push(b)
    }
  }
  { branches: combined, }
}

///|
fn[T] fire_nacks(branches : Array[EventBranch[T]], winner : Int32) -> Unit {
  for i in 0..<branches.length() {
    if i != winner {
      match branches[i].nack {
        Some(cb) => cb()
        None => ()
      }
    }
  }
}

///|
/// Non-blocking zero-suspend fast path (`ValueTask` style): checks branches in
/// order and fires `nack` on all unselected branches if one is ready.
pub fn[T] Event::try_wait(self : Event[T]) -> T? {
  for i in 0..<self.branches.length() {
    match (self.branches[i].try_poll)() {
      Some(v) => {
        fire_nacks(self.branches, i)
        return Some(v)
      }
      None => ()
    }
  }
  None
}

///|
/// Synchronous blocking commit (for non-async contexts where an event must
/// already be ready or becomes ready via `subscribe`).
pub fn[T] Event::wait_sync(self : Event[T]) -> T raise SyncError {
  match self.try_wait() {
    Some(v) => return v
    None => ()
  }
  if self.branches.is_empty() {
    raise SyncError::Empty
  }
  let mut result : T? = None
  for i in 0..<self.branches.length() {
    (self.branches[i].subscribe)(fn(v) {
      if result is None {
        result = Some(v)
        fire_nacks(self.branches, i)
      }
    })
    match result {
      Some(v) => return v
      None => ()
    }
  }
  raise SyncError::Empty
}

///|
/// Async commit: takes the zero-suspend fast path if ready; otherwise suspends
/// via `%async.suspend` until the first branch fires, then `nack`s the rest.
pub async fn[T] Event::wait(self : Event[T]) -> T raise SyncError {
  match self.try_wait() {
    Some(v) => return v
    None => ()
  }
  if self.branches.is_empty() {
    raise SyncError::Empty
  }
  async_suspend(fn(resume_fn) {
    let mut done = false
    for i in 0..<self.branches.length() {
      (self.branches[i].subscribe)(fn(v) {
        if !done {
          done = true
          fire_nacks(self.branches, i)
          resume_fn(v)
        }
      })
      if done {
        break
      }
    }
  })
}
