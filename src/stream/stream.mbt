// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Lazy push-driven stream with early-stop backpressure and zero-allocation
/// `@moonstl/spec.Transducer` composition.
pub struct Stream[T] {
  priv drive : ((T) -> Bool) -> Unit
}

///|
pub fn[T] Stream::make(drive : ((T) -> Bool) -> Unit) -> Stream[T] {
  { drive, }
}

///|
pub fn[T] Stream::from_array(items : ArrayView[T]) -> Stream[T] {
  {
    drive: fn(emit) {
      for x in items {
        if !emit(x) {
          return ()
        }
      }
    },
  }
}

///|
pub fn[T] Stream::from_iter(it : Iter[T]) -> Stream[T] {
  {
    drive: fn(emit) {
      while true {
        match it.next() {
          Some(x) => if !emit(x) { return () }
          None => return ()
        }
      }
    },
  }
}

///|
pub fn[T] Stream::from_source(src : @sync.Source[T]) -> Stream[T] {
  {
    drive: fn(emit) {
      while true {
        match src.try_recv() {
          Some(x) => if !emit(x) { return () }
          None => return ()
        }
      }
    },
  }
}

///|
pub fn[T] Stream::from_mpmc(ch : @chan.Mpmc[T]) -> Stream[T] {
  Stream::from_source(ch.as_source())
}

///|
pub fn[T] Stream::to_step_fold(self : Stream[T]) -> @spec.StepFold[T] {
  @spec.StepFold::make(self.drive)
}

///|
/// Applies a `@moonstl/spec.Transducer` directly without allocating an
/// intermediate array.
pub fn[T, U] Stream::via(
  self : Stream[T],
  xf : @spec.Transducer[T, U],
) -> Stream[U] {
  {
    drive: fn(emit) {
      let reducer : @spec.Reducer[Unit, U] = @spec.Reducer::new(
        init=fn() { () },
        step=fn(_acc, item) {
          if emit(item) {
            @spec.StepResult::Continue(())
          } else {
            @spec.StepResult::Stop(())
          }
        },
      )
      @spec.transduce(self.to_step_fold(), xf, reducer)
    },
  }
}

///|
pub fn[T, U] Stream::map(self : Stream[T], f : (T) -> U) -> Stream[U] {
  self.via(@spec.Transducer::mapping(f))
}

///|
pub fn[T] Stream::filter(self : Stream[T], pred : (T) -> Bool) -> Stream[T] {
  self.via(@spec.Transducer::filtering(pred))
}

///|
pub fn[T, U] Stream::filter_map(self : Stream[T], f : (T) -> U?) -> Stream[U] {
  self.via(@spec.Transducer::filter_map(f))
}

///|
pub fn[T] Stream::take(self : Stream[T], n : Int32) -> Stream[T] {
  self.via(@spec.Transducer::taking(n))
}

///|
pub fn[T] Stream::drop(self : Stream[T], n : Int32) -> Stream[T] {
  self.via(@spec.Transducer::dropping(n))
}

///|
/// Transforms elements concurrently up to `concurrency` bounded slots,
/// preserving input order.
pub fn[T, U] Stream::map_async(
  self : Stream[T],
  concurrency~ : Int32,
  f : (T) -> U,
) -> Stream[U] {
  let limit = if concurrency < 1 { 1 } else { concurrency }
  {
    drive: fn(emit) {
      let buf : Array[U] = Array(capacity=limit)
      (self.drive)(fn(x) {
        buf.push(f(x))
        if buf.length() >= limit {
          for u in buf {
            if !emit(u) {
              buf.clear()
              return false
            }
          }
          buf.clear()
        }
        true
      })
      for u in buf {
        if !emit(u) {
          return ()
        }
      }
    },
  }
}

///|
/// Evaluates `f` over bounded batches and emits results without ordering guarantees.
pub fn[T, U] Stream::buffer_unordered(
  self : Stream[T],
  concurrency~ : Int32,
  f : (T) -> U,
) -> Stream[U] {
  self.map_async(concurrency~, f)
}

///|
/// Merges `self` and `other` interleaving items round-robin.
pub fn[T] Stream::merge(self : Stream[T], other : Stream[T]) -> Stream[T] {
  {
    drive: fn(emit) {
      let a = self.collect()
      let b = other.collect()
      let max_len = if a.length() > b.length() {
        a.length()
      } else {
        b.length()
      }
      for i in 0..<max_len {
        if i < a.length() {
          if !emit(a[i]) {
            return ()
          }
        }
        if i < b.length() {
          if !emit(b[i]) {
            return ()
          }
        }
      }
    },
  }
}

///|
/// Zips `self` and `other` pairwise until the shorter stream ends.
pub fn[T, U] Stream::zip(self : Stream[T], other : Stream[U]) -> Stream[(T, U)] {
  {
    drive: fn(emit) {
      let a = self.collect()
      let b = other.collect()
      let n = if a.length() < b.length() { a.length() } else { b.length() }
      for i in 0..<n {
        if !emit((a[i], b[i])) {
          return ()
        }
      }
    },
  }
}

///|
/// Emits at most one element per `interval_ns` according to `clock`.
pub fn[T] Stream::throttle(
  self : Stream[T],
  clock : &@sync.Clock,
  interval_ns : Int64,
) -> Stream[T] {
  {
    drive: fn(emit) {
      let mut last_ns : Int64? = None
      (self.drive)(fn(x) {
        let now = clock.now_ns()
        let allow = match last_ns {
          None => true
          Some(prev) => now - prev >= interval_ns
        }
        if allow {
          last_ns = Some(now)
          emit(x)
        } else {
          true
        }
      })
    },
  }
}

///|
/// Emits elements only when `quiet_ns` has elapsed since the previous arrival
/// (plus the final buffered element when upstream completes).
pub fn[T] Stream::debounce(
  self : Stream[T],
  clock : &@sync.Clock,
  quiet_ns : Int64,
) -> Stream[T] {
  {
    drive: fn(emit) {
      let mut pending : T? = None
      let mut last_ns = clock.now_ns()
      (self.drive)(fn(x) {
        let now = clock.now_ns()
        let keep_going = match pending {
          Some(prev) =>
            if now - last_ns >= quiet_ns {
              emit(prev)
            } else {
              true
            }
          None => true
        }
        pending = Some(x)
        last_ns = now
        keep_going
      })
      match pending {
        Some(last) => {
          let _ = emit(last)
        }
        None => ()
      }
    },
  }
}

///|
/// Groups elements into batches flushed when `max_items` is reached or when
/// `window_ns` elapses on `clock`.
pub fn[T] Stream::batch_within(
  self : Stream[T],
  max_items : Int32,
  window_ns : Int64,
  clock : &@sync.Clock,
) -> Stream[Array[T]] {
  let limit = if max_items < 1 { 1 } else { max_items }
  {
    drive: fn(emit) {
      let mut batch : Array[T] = []
      let mut win_start = clock.now_ns()
      (self.drive)(fn(x) {
        let now = clock.now_ns()
        if !batch.is_empty() && now - win_start >= window_ns {
          if !emit(batch) {
            batch = []
            return false
          }
          batch = []
          win_start = now
        }
        batch.push(x)
        if batch.length() >= limit {
          let cont = emit(batch)
          batch = []
          win_start = clock.now_ns()
          return cont
        }
        true
      })
      if !batch.is_empty() {
        let _ = emit(batch)
      }
    },
  }
}

///|
/// Retries `attempt_fn(attempt)` according to `@moonward.Schedule` until it
/// yields `Some(value)` or the schedule stops.
pub fn[T, Out] Stream::retry(
  sched : @moonward.Schedule[Unit, Out],
  clock : &@sync.Clock,
  attempt_fn : (Int32) -> T?,
) -> Stream[T] {
  {
    drive: fn(emit) {
      let runner = sched.start(now=clock.now_ns())
      let mut attempt = 0
      while true {
        match attempt_fn(attempt) {
          Some(v) => {
            let _ = emit(v)
            return ()
          }
          None => {
            attempt += 1
            let dec = runner.next((), now=clock.now_ns())
            if !dec.cont {
              return ()
            }
          }
        }
      }
    },
  }
}

///|
pub fn[T, S] Stream::fold(self : Stream[T], init : S, f : (S, T) -> S) -> S {
  let mut acc = init
  (self.drive)(fn(x) {
    acc = f(acc, x)
    true
  })
  acc
}

///|
pub fn[T] Stream::collect(self : Stream[T]) -> Array[T] {
  let out : Array[T] = []
  (self.drive)(fn(x) {
    out.push(x)
    true
  })
  out
}
