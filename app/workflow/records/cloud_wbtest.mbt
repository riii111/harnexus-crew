///|
async test "a reservation belongs to one task and survives reopening" {
  let root = @testkit.scratch("cloud-worker")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let state = root + "/state"
  let vars = @environment.read_process_env().to_map()
  vars["XDG_STATE_HOME"] = state
  let env = @environment.Env::new(vars)
  let task = "a 'quoted' task"

  async fn call(action : CloudAction) -> Json {
    cloud_worker(env, action, "Owner/Repo", task)
  }

  assert_eq(call(Get), Json::null())
  assert_false(@store.path_exists(state))

  @async.with_task_group(group => {
    let reservations = Array::makei(4, _ => group.spawn(() => call(Prepare)))
    let mut created = 0

    for reservation in reservations {
      if @jsonio.field(reservation.wait(), "created") == (true : Json) {
        created += 1
      }
    }

    assert_eq(created, 1)
  })

  assert_eq(call(Get), { "status": "pending" })
  assert_eq(call(Cancel), Json::null())
  assert_eq(call(Prepare), { "status": "pending", "created": true })
  let id = @store.new_uuid()
  let attached : Json = {
    "status": "attached",
    "hostId": "durable",
    "threadId": Json::string(id),
  }

  assert_eq(call(Attach(id)), attached)
  assert_eq(call(Attach(id)), attached)
  assert_eq(cloud_worker(env, Get, "owner/repo", task), attached)
  assert_eq(call(Prepare), {
    "status": "attached",
    "hostId": "durable",
    "threadId": Json::string(id),
    "created": false,
  })
  for
    (action, key) in [
      (Cancel, task),
      (Attach(@store.new_uuid()), task),
      (Attach(id), "other"),
    ] {
    let refused = try {
      ignore(cloud_worker(env, action, "owner/repo", key))
      false
    } catch {
      RegistrationConflict(_) => true
      other => raise other
    }

    assert_true(refused)
    assert_eq(call(Get), attached)
  }
}

///|
async test "a failed stat cannot authorize a second launch" {
  let root = @testkit.scratch("cloud-unreadable")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  @store.write_atomic(root + "/state", "not a directory")
  let env = @environment.Env::new({ "XDG_STATE_HOME": root + "/state" })

  let failed = try {
    ignore(cloud_worker(env, Get, "o/r", "a"))
    false
  } catch {
    @failure.TaskFailed(_) => true
    other => raise other
  }

  assert_true(failed)
}
