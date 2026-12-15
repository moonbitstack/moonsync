// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "SyncActorGen generates actor Msg enum and validates #sync.pod_msg" {
  let src =
    #|#sync.actor
    #|pub fn ping(id : Int32, payload : Int64) -> Unit {
    #|  let _ = (id, payload)
    #|}
    #|
    #|#sync.pod_msg
    #|pub struct GoodPod {
    #|  seq : Int64
    #|  val : Double
    #|}
    #|
    #|#sync.pod_msg
    #|pub struct BadPod {
    #|  label : String
    #|}
  let decls = @gen.read("demo.mbt", src)
  let rendered = @gen.render(@syncgen.SyncActorGen::new(), [("demo.mbt", src)])
  @test.assert_eq(rendered.contains("enum PingMsg"), true)
  @test.assert_eq(rendered.contains("Ping(Int32, Int64)"), true)

  let errs = @syncgen.validate_pod_msgs(decls)
  @test.assert_eq(errs.length(), 1)
  @test.assert_eq(errs[0].contains("BadPod"), true)
}
