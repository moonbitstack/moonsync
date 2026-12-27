// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Stateless singleflight request coalescing group (`FlightGroup`).
struct FlightGroup[K, V] {
  inflight : Map[K, V]
}

///|
pub fn[K : Hash + Eq, V] FlightGroup::new() -> FlightGroup[K, V] {
  { inflight: Map([]), }
}

///|
pub fn[K, V] FlightGroup::in_flight_count(self : FlightGroup[K, V]) -> Int32 {
  self.inflight.length()
}

///|
pub fn[K : Hash + Eq, V] FlightGroup::do_sync(
  self : FlightGroup[K, V],
  key : K,
  f : () -> V,
) -> (V, Bool) {
  match self.inflight.get(key) {
    Some(v) => (v, true)
    None => {
      let v = f()
      self.inflight.set(key, v)
      (v, false)
    }
  }
}

///|
pub async fn[K : Hash + Eq, V] FlightGroup::do_async(
  self : FlightGroup[K, V],
  key : K,
  f : async () -> V,
) -> (V, Bool) {
  match self.inflight.get(key) {
    Some(v) => (v, true)
    None => {
      let v = f()
      self.inflight.set(key, v)
      (v, false)
    }
  }
}

///|
/// Key-coalescing batch loader (`DataLoader` / Haxl pattern).
struct BatchGather[K, V] {
  max_batch : Int32
  pending : Array[K]
  loader : (ArrayView[K]) -> Array[V]
}

///|
pub fn[K, V] BatchGather::new(
  max_batch : Int32,
  loader : (ArrayView[K]) -> Array[V],
) -> BatchGather[K, V] {
  { max_batch: if max_batch < 1 { 1 } else { max_batch }, pending: [], loader, }
}

///|
pub fn[K, V] BatchGather::enqueue(self : BatchGather[K, V], key : K) -> Int32 {
  self.pending.push(key)
  self.pending.length()
}

///|
pub fn[K, V] BatchGather::flush(self : BatchGather[K, V]) -> Array[V] {
  if self.pending.is_empty() {
    return []
  }
  let out : Array[V] = []
  let mut i = 0
  while i < self.pending.length() {
    let end = if i + self.max_batch < self.pending.length() {
      i + self.max_batch
    } else {
      self.pending.length()
    }
    let chunk = (self.loader)(self.pending[i:end])
    for v in chunk {
      out.push(v)
    }
    i = end
  }
  self.pending.clear()
  out
}

///|
pub async fn[K, V] BatchGather::load_async(
  self : BatchGather[K, V],
  key : K,
) -> Array[V] {
  let _ = self.enqueue(key)
  let ev = @sync.Event::always(self.flush())
  ev.wait() catch {
    _ => []
  }
}
