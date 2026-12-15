// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct ArtNode[V] {
  mut value : V?
  children : Array[(Int32, ArtNode[V])]
}

///|
fn[V] ArtNode::new() -> ArtNode[V] {
  { value: None, children: [], }
}

///|
/// Ordered adaptive radix trie supporting exact lookup, prefix scan, and
/// lexicographical range scan.
pub struct ConcArt[V] {
  priv root : ArtNode[V]
  priv mut count : Int32
}

///|
pub fn[V] ConcArt::new() -> ConcArt[V] {
  { root: ArtNode::new(), count: 0, }
}

///|
pub fn[V] ConcArt::len(self : ConcArt[V]) -> Int32 {
  self.count
}

///|
pub fn[V] ConcArt::is_empty(self : ConcArt[V]) -> Bool {
  self.count == 0
}

///|
fn[V] find_or_insert_child(node : ArtNode[V], code : Int32) -> ArtNode[V] {
  for i in 0..<node.children.length() {
    let (k, child) = node.children[i]
    if k == code {
      return child
    } else if k > code {
      let fresh : ArtNode[V] = ArtNode::new()
      node.children.insert(i, (code, fresh))
      return fresh
    }
  }
  let fresh : ArtNode[V] = ArtNode::new()
  node.children.push((code, fresh))
  fresh
}

///|
fn[V] find_child(node : ArtNode[V], code : Int32) -> ArtNode[V]? {
  for pair in node.children {
    if pair.0 == code {
      return Some(pair.1)
    } else if pair.0 > code {
      return None
    }
  }
  None
}

///|
pub fn[V] ConcArt::insert(self : ConcArt[V], key : String, value : V) -> V? {
  let mut cur = self.root
  for i in 0..<key.length() {
    cur = find_or_insert_child(cur, key[i].to_int())
  }
  let old = cur.value
  cur.value = Some(value)
  if old is None {
    self.count += 1
  }
  old
}

///|
pub fn[V] ConcArt::get(self : ConcArt[V], key : String) -> V? {
  let mut cur = self.root
  for i in 0..<key.length() {
    match find_child(cur, key[i].to_int()) {
      Some(next) => cur = next
      None => return None
    }
  }
  cur.value
}

///|
pub fn[V] ConcArt::remove(self : ConcArt[V], key : String) -> V? {
  let mut cur = self.root
  for i in 0..<key.length() {
    match find_child(cur, key[i].to_int()) {
      Some(next) => cur = next
      None => return None
    }
  }
  let old = cur.value
  if old is Some(_) {
    cur.value = None
    self.count -= 1
  }
  old
}

///|
fn[V] collect_subtree(
  node : ArtNode[V],
  prefix : String,
  out : Array[(String, V)],
) -> Unit {
  match node.value {
    Some(v) => out.push((prefix, v))
    None => ()
  }
  for pair in node.children {
    let ch = pair.0.unsafe_to_char()
    collect_subtree(pair.1, prefix + ch.to_string(), out)
  }
}

///|
pub fn[V] ConcArt::prefix_scan(
  self : ConcArt[V],
  prefix : String,
) -> Array[(String, V)] {
  let mut cur = self.root
  for i in 0..<prefix.length() {
    match find_child(cur, prefix[i].to_int()) {
      Some(next) => cur = next
      None => return []
    }
  }
  let out : Array[(String, V)] = []
  collect_subtree(cur, prefix, out)
  out
}

///|
fn lex_cmp(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let n = if la < lb { la } else { lb }
  for i in 0..<n {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca != cb {
      return if ca < cb { -1 } else { 1 }
    }
  }
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
}

///|
pub fn[V] ConcArt::range_scan(
  self : ConcArt[V],
  lo : String,
  hi : String,
) -> Array[(String, V)] {
  let all : Array[(String, V)] = []
  collect_subtree(self.root, "", all)
  let out : Array[(String, V)] = []
  for item in all {
    if lex_cmp(item.0, lo) >= 0 && lex_cmp(item.0, hi) <= 0 {
      out.push(item)
    }
  }
  out
}
