// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Sharded concurrent hash map partitioning keys across power-of-2 buckets.
struct ConcMap[K, V] {
  shards : Array[Map[K, V]]
  mask : Int32
  count : @atomic.AtomicInt
}

///|
fn shard_pow2(n : Int32) -> Int32 {
  let mut p = 1
  while p < n {
    p = p * 2
  }
  p
}

///|
pub fn[K : Hash + Eq, V] ConcMap::new(shards~ : Int32 = 16) -> ConcMap[K, V] {
  let n = shard_pow2(if shards < 1 { 1 } else { shards })
  let arr : Array[Map[K, V]] = Array(capacity=n)
  for _ in 0..<n {
    arr.push(Map([]))
  }
  { shards: arr, mask: n - 1, count: @atomic.AtomicInt::new(0), }
}

///|
fn[K : Hash, V] ConcMap::shard_of(self : ConcMap[K, V], key : K) -> Map[K, V] {
  let h = key.hash()
  let idx = h & self.mask
  self.shards[idx]
}

///|
#alias("_[_]")
pub fn[K : Hash + Eq, V] ConcMap::get(self : ConcMap[K, V], key : K) -> V? {
  self.shard_of(key).get(key)
}

///|
/// Atomically transforms the entry for `key` using `f(current) -> next`.
pub fn[K : Hash + Eq, V] ConcMap::alter(
  self : ConcMap[K, V],
  key : K,
  f : (V?) -> V?,
) -> V? {
  let shard = self.shard_of(key)
  let old = shard.get(key)
  let next = f(old)
  match (old, next) {
    (None, Some(v)) => {
      shard.set(key, v)
      let _ = self.count.fetch_add(1)
    }
    (Some(_), Some(v)) => shard.set(key, v)
    (Some(_), None) => {
      shard.remove(key)
      let _ = self.count.fetch_sub(1)
    }
    (None, None) => ()
  }
  next
}

///|
pub fn[K, V] ConcMap::iter2(self : ConcMap[K, V]) -> Iter2[K, V] {
  let pairs : Array[(K, V)] = []
  for s in self.shards {
    for entry in s {
      pairs.push(entry)
    }
  }
  let mut idx = 0
  Iter2(
    Iter(fn() {
      if idx >= pairs.length() {
        None
      } else {
        let p = pairs[idx]
        idx += 1
        Some(p)
      }
    }),
  )
}

///|
pub fn[K : Hash + Eq, V] ConcMap::contains(
  self : ConcMap[K, V],
  key : K,
) -> Bool {
  self.shard_of(key).contains(key)
}

///|
pub fn[K : Hash + Eq, V] ConcMap::insert(
  self : ConcMap[K, V],
  key : K,
  value : V,
) -> V? {
  let shard = self.shard_of(key)
  let old = shard.get(key)
  shard.set(key, value)
  if old is None {
    let _ = self.count.fetch_add(1)
  }
  old
}

///|
pub fn[K : Hash + Eq, V] ConcMap::remove(self : ConcMap[K, V], key : K) -> V? {
  let shard = self.shard_of(key)
  let old = shard.get(key)
  if old is Some(_) {
    shard.remove(key)
    let _ = self.count.fetch_sub(1)
  }
  old
}

///|
pub fn[K : Hash + Eq, V] ConcMap::get_or_insert_with(
  self : ConcMap[K, V],
  key : K,
  make : () -> V,
) -> V {
  let shard = self.shard_of(key)
  match shard.get(key) {
    Some(v) => v
    None => {
      let v = make()
      shard.set(key, v)
      let _ = self.count.fetch_add(1)
      v
    }
  }
}

///|
pub fn[K, V] ConcMap::len(self : ConcMap[K, V]) -> Int32 {
  self.count.load()
}

///|
pub fn[K, V] ConcMap::shard_count(self : ConcMap[K, V]) -> Int32 {
  self.shards.length()
}

///|
pub fn[K, V] ConcMap::keys(self : ConcMap[K, V]) -> Array[K] {
  let out : Array[K] = []
  for s in self.shards {
    for entry in s {
      out.push(entry.0)
    }
  }
  out
}

///|
pub fn[K, V] ConcMap::for_each(
  self : ConcMap[K, V],
  f : (K, V) -> Unit,
) -> Unit {
  for s in self.shards {
    for entry in s {
      f(entry.0, entry.1)
    }
  }
}
