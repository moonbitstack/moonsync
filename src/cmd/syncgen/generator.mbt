// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Build-time code generator for `#sync.actor` message enums and `#sync.pod_msg`
/// POD layout validation.
pub struct SyncActorGen {
  prefix : String
}

///|
pub fn SyncActorGen::new(prefix~ : String = "") -> SyncActorGen {
  { prefix, }
}

///|
fn is_pod_scalar_type(ty : String) -> Bool {
  match ty {
    "Bool"
    | "Byte"
    | "Int"
    | "Int32"
    | "Int64"
    | "UInt"
    | "UInt32"
    | "UInt64"
    | "Float"
    | "Double" => true
    _ => false
  }
}

///|
/// Validates that every `#sync.pod_msg` struct contains only fixed POD scalar
/// fields safe for cross-process `ShmArena` / `Transfer` handoff.
pub fn validate_pod_msgs(decls : Array[@gen.Decl]) -> Array[String] {
  let errors : Array[String] = []
  for d in decls {
    if @attr.find(d.attrs(), "sync.pod_msg") is Some(_) {
      match d {
        @gen.Struct(name~, fields~, ..) =>
          for f in fields {
            if !is_pod_scalar_type(f.ty) {
              errors.push(
                "pod_msg " +
                name +
                " field `" +
                f.name +
                "` has non-POD type `" +
                f.ty +
                "`",
              )
            }
          }
        _ =>
          errors.push("`#sync.pod_msg` may only annotate struct declarations")
      }
    }
  }
  errors
}

///|
fn capitalize(s : String) -> String {
  if s.is_empty() {
    return s
  }
  let c0 = s[0].to_int()
  let upper = if c0 >= 97 && c0 <= 122 {
    (c0 - 32).unsafe_to_char().to_string()
  } else {
    c0.unsafe_to_char().to_string()
  }
  let buf = StringBuilder()
  buf.write_string(upper)
  for i in 1..<s.length() {
    buf.write_char(s[i].to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
pub impl @gen.Generator for SyncActorGen with fn name(_self) {
  "moonsync.syncgen"
}

///|
pub impl @gen.Generator for SyncActorGen with fn generate(self, decls) {
  let parts : Array[@quote.Code] = []
  for d in decls {
    if @attr.find(d.attrs(), "sync.actor") is Some(_) {
      match d {
        @gen.Func(name~, params~, ..) => {
          let variant = capitalize(self.prefix + name)
          let tys : Array[String] = []
          for p in params {
            match p.ty {
              Some(t) => tys.push(t)
              None => ()
            }
          }
          let case_src = if tys.is_empty() {
            variant
          } else {
            variant + "(" + tys.join(", ") + ")"
          }
          let tmpl = @quote.items(
            "pub enum " + variant + "Msg {\n  " + case_src + "\n}",
          )
          parts.push(tmpl.render())
        }
        _ => ()
      }
    }
  }
  @quote.join(parts)
}
