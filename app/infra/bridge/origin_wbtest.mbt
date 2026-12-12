///|
async test "origin requires a matching successful boolean response" {
  @app_testkit.with_fake_cli(
    "origin",
    mock="pr-wake.sh",
    stand_ins=["harnexus"],
    rig => {
      let binary = Some("\{rig.bin}/harnexus")
      let env = rig.env([])
      rig.plan(
        1,
        name="harnexus",
        out="{\"threadId\":\"worker\",\"delegated\":true}",
      )

      assert_true(delegated_origin(env, binary, "worker"))
      assert_eq(rig.args(1, name="harnexus"), ["autonomy", "origin", "worker"])
      rig.plan(
        2,
        name="harnexus",
        out="{\"threadId\":\"worker\",\"delegated\":false}",
      )

      assert_false(delegated_origin(env, binary, "worker"))
      rig.plan(
        3,
        name="harnexus",
        out="{\"threadId\":\"other\",\"delegated\":false}",
      )
      rig.plan(
        4,
        name="harnexus",
        out="{\"threadId\":\"worker\",\"delegated\":false}",
        exit=1,
      )
      rig.plan(
        5,
        name="harnexus",
        out="{\"threadId\":\"worker\",\"delegated\":null}",
      )

      for _ in 0..<3 {
        let error = @app_testkit.failure_of(() => {
          ignore(delegated_origin(env, binary, "worker"))
        })

        assert_true(error.contains("cannot verify"))
      }
    },
  )
}
