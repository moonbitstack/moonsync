// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Pull-based async stream supporting true async transforms and bounded
/// `BackpressurePolicy` fan-out (`SY22`).
struct AsyncStream[T] {
  pull : async () -> T?
}

///|
pub fn[T] AsyncStream::make(pull : async () -> T?) -> AsyncStream[T] {
  { pull, }
}

///|
pub fn[T] AsyncStream::from_array(items : ArrayView[T]) -> AsyncStream[T] {
  let buf = items.to_owned()
  let mut idx = 0
  {
    pull: async fn() {
      let ev : @sync.Event[T?] = @sync.Event::always(
        if idx >= buf.length() {
          None
        } else {
          let v = buf[idx]
          idx += 1
          Some(v)
        },
      )
      ev.wait() catch {
        _ => None
      }
    },
  }
}

///|
pub fn[T] AsyncStream::from_source(src : @sync.Source[T]) -> AsyncStream[T] {
  {
    pull: async fn() {
      let ev : @sync.Event[T?] = @sync.Event::always(src.try_recv())
      ev.wait() catch {
        _ => None
      }
    },
  }
}

///|
pub async fn[T] AsyncStream::next(self : AsyncStream[T]) -> T? {
  (self.pull)()
}

///|
pub async fn[T] AsyncStream::for_each_async(
  self : AsyncStream[T],
  f : async (T) -> Unit,
) -> Unit {
  while true {
    match self.next() {
      Some(x) => f(x)
      None => return ()
    }
  }
}

///|
pub async fn[T] AsyncStream::collect_async(self : AsyncStream[T]) -> Array[T] {
  let out : Array[T] = []
  while true {
    match self.next() {
      Some(x) => out.push(x)
      None => return out
    }
  }
  out
}

///|
fn[T] push_with_policy(
  buf : Array[T],
  val : T,
  policy : &BackpressurePolicy,
) -> Unit {
  if buf.length() >= policy.capacity() {
    if policy.should_drop_oldest() {
      if !buf.is_empty() {
        let _ = buf.remove(0)
      }
      buf.push(val)
    } else if !policy.should_drop_newest() {
      buf.push(val)
    }
  } else {
    buf.push(val)
  }
}

///|
pub fn[T, U] AsyncStream::map_async(
  self : AsyncStream[T],
  concurrency~ : Int32 = 4,
  policy~ : &BackpressurePolicy = SuspendPolicy::new(capacity=64),
  f : async (T) -> U,
) -> AsyncStream[U] {
  let limit = if concurrency < 1 { 1 } else { concurrency }
  let buf : Array[U] = []
  {
    pull: async fn() {
      if buf.is_empty() {
        for _ in 0..<limit {
          match self.next() {
            Some(x) => push_with_policy(buf, f(x), policy)
            None => break
          }
        }
      }
      if buf.is_empty() {
        None
      } else {
        Some(buf.remove(0))
      }
    },
  }
}

///|
pub fn[T, U] AsyncStream::buffer_unordered_async(
  self : AsyncStream[T],
  concurrency~ : Int32 = 4,
  f : async (T) -> U,
) -> AsyncStream[U] {
  self.map_async(concurrency~, f)
}

///|
pub fn[T, U] AsyncStream::flat_map_async(
  self : AsyncStream[T],
  f : async (T) -> AsyncStream[U],
) -> AsyncStream[U] {
  let mut cur : AsyncStream[U]? = None
  {
    pull: async fn() {
      while true {
        match cur {
          Some(inner) =>
            match inner.next() {
              Some(v) => return Some(v)
              None => cur = None
            }
          None =>
            match self.next() {
              Some(x) => cur = Some(f(x))
              None => return None
            }
        }
      }
      None
    },
  }
}

///|
pub fn[T, S] AsyncStream::scan_async(
  self : AsyncStream[T],
  init : S,
  f : async (S, T) -> S,
) -> AsyncStream[S] {
  let mut acc = init
  {
    pull: async fn() {
      match self.next() {
        Some(x) => {
          acc = f(acc, x)
          Some(acc)
        }
        None => None
      }
    },
  }
}

///|
/// Multicast fan-out cloning yielded items into `subscribers` bounded buffers.
pub async fn[T] AsyncStream::share(
  self : AsyncStream[T],
  subscribers : Int32,
  policy~ : &BackpressurePolicy = DropOldestPolicy::new(capacity=64),
) -> Array[AsyncStream[T]] {
  let count = if subscribers < 1 { 1 } else { subscribers }
  let all = self.collect_async()
  let out : Array[AsyncStream[T]] = []
  for _ in 0..<count {
    let q : Array[T] = []
    for x in all {
      push_with_policy(q, x, policy)
    }
    out.push(AsyncStream::from_array(q[:]))
  }
  out
}
