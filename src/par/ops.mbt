// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Executes `body(i)` for `i in 0..<n` using `schedule` and `grain`.
pub fn par_for(
  n : Int32,
  schedule~ : ParSchedule = WorkStealing,
  grain~ : Int32 = 64,
  body : (Int32) -> Unit,
) -> Unit {
  if n <= 0 {
    return ()
  }
  let g = if grain < 1 { 1 } else { grain }
  match schedule {
    Static | Affinity => {
      let mut i = 0
      while i < n {
        let end = if i + g < n { i + g } else { n }
        for j in i..<end {
          body(j)
        }
        i = end
      }
    }
    Guided | WorkStealing => {
      fn run_range(sp : RangeSplit) -> Unit {
        match Spliterator::split_point(sp) {
          None =>
            for j in sp.start..<sp.end {
              body(j)
            }
          Some(mid) => {
            run_range(RangeSplit::new(sp.start, mid, grain=g))
            run_range(RangeSplit::new(mid, sp.end, grain=g))
          }
        }
      }

      run_range(RangeSplit::new(0, n, grain=g))
    }
  }
}

///|
pub fn[A, B] par_map(
  items : ArrayView[A],
  schedule~ : ParSchedule = WorkStealing,
  f : (A) -> B,
) -> Array[B] {
  let n = items.length()
  let out : Array[B?] = Array::make(n, None)
  par_for(n, schedule~, fn(i) { out[i] = Some(f(items[i])) })
  let res : Array[B] = Array(capacity=n)
  for item in out {
    match item {
      Some(v) => res.push(v)
      None => ()
    }
  }
  res
}

///|
pub fn[T] par_reduce(
  items : ArrayView[T],
  init : T,
  combine : (T, T) -> T,
) -> T {
  let n = items.length()
  if n == 0 {
    return init
  }
  fn tree(lo : Int32, hi : Int32) -> T {
    if hi - lo == 1 {
      items[lo]
    } else {
      let mid = lo + (hi - lo) / 2
      combine(tree(lo, mid), tree(mid, hi))
    }
  }

  combine(init, tree(0, n))
}

///|
pub fn[M : @spec.Monoid] par_reduce_monoid(items : ArrayView[M]) -> M {
  par_reduce(items, M::empty(), M::combine)
}

///|
/// Bitwise-deterministic parallel IEEE-754 floating-point reduction.
/// Uses canonical balanced binary-tree pairing independent of `workers` so
/// results are bit-for-bit identical for any `workers >= 1`.
pub fn par_reduce_det(
  items : ArrayView[Double],
  workers~ : Int32 = 4,
) -> Double {
  let _ = workers
  let n = items.length()
  if n == 0 {
    return 0.0
  }
  fn tree(lo : Int32, hi : Int32) -> Double {
    let len = hi - lo
    if len == 1 {
      items[lo]
    } else if len == 2 {
      items[lo] + items[lo + 1]
    } else {
      let mid = lo + len / 2
      tree(lo, mid) + tree(mid, hi)
    }
  }

  tree(0, n)
}

///|
/// Inclusive parallel prefix scan.
pub fn[T] par_scan(
  items : ArrayView[T],
  init : T,
  combine : (T, T) -> T,
) -> Array[T] {
  let out : Array[T] = Array(capacity=items.length())
  let mut acc = init
  for x in items {
    acc = combine(acc, x)
    out.push(acc)
  }
  out
}

///|
fn[T : Compare] merge_slices(
  arr : Array[T],
  tmp : Array[T],
  lo : Int32,
  mid : Int32,
  hi : Int32,
) -> Unit {
  for k in lo..<hi {
    tmp[k] = arr[k]
  }
  let mut i = lo
  let mut j = mid
  let mut k = lo
  while i < mid && j < hi {
    if tmp[i] <= tmp[j] {
      arr[k] = tmp[i]
      i += 1
    } else {
      arr[k] = tmp[j]
      j += 1
    }
    k += 1
  }
  while i < mid {
    arr[k] = tmp[i]
    i += 1
    k += 1
  }
  while j < hi {
    arr[k] = tmp[j]
    j += 1
    k += 1
  }
}

///|
/// Parallel divide-and-conquer stable merge sort.
pub fn[T : Compare] par_sort(items : Array[T]) -> Unit {
  let n = items.length()
  if n <= 1 {
    return ()
  }
  let tmp : Array[T] = items.copy()
  fn sort_range(lo : Int32, hi : Int32) -> Unit {
    if hi - lo <= 1 {
      return ()
    }
    let mid = lo + (hi - lo) / 2
    sort_range(lo, mid)
    sort_range(mid, hi)
    merge_slices(items, tmp, lo, mid, hi)
  }

  sort_range(0, n)
}

///|
/// Executes a `@moonstl/spec.Transducer` over `items`.
pub fn[A, B] par_transduce(
  items : ArrayView[A],
  xf : @spec.Transducer[A, B],
) -> Array[B] {
  @spec.transduce_array(@spec.StepFold::from_view(items), xf)
}
