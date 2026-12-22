///|
pub(all) enum CloudAction {
  Get
  Prepare
  Attach(String)
  Cancel
}

///|
pub suberror RegistrationConflict {
  RegistrationConflict(String)
}

///|
pub fn worker_id(input : String) -> String? {
  let raw = input.strip_prefix("urn:uuid:").unwrap_or(input[:])
  let value = raw
    .trim(chars="{}")
    .to_owned()
    .replace_all(old="-", new="")
    .to_lower()
  guard value.length() == 32 else { return None }

  for c in value {
    guard ('0' <= c && c <= '9') || ('a' <= c && c <= 'f') else { return None }
  }

  Some(
    "\{value[:8]}-\{value[8:12]}-\{value[12:16]}-\{value[16:20]}-\{value[20:]}",
  )
}

///|
pub fn valid_repo(name : String) -> Bool {
  guard name.split("/").to_array() is [owner, repo] && owner != "" && repo != "" else {
    return false
  }

  for c in name {
    if !@text.is_ascii_alphanumeric(c.to_int()) &&
      !(c is ('/' | '.' | '_' | '-')) {
      return false
    }
  }

  true
}

///|
fn literal(value : String) -> String {
  "'" + value.replace_all(old="'", new="''") + "'"
}

///|
pub async fn cloud_worker(
  env : @environment.Env,
  action : CloudAction,
  repository : String,
  task : String,
) -> Json {
  let state = env
    .get_nonempty("XDG_STATE_HOME")
    .unwrap_or(env.home() + "/.local/state")
  let dir = @path.join([state, "task-orchestration"])
  let db = @path.join([dir, "codex-cloud-workers.sqlite3"])
  let args = [
    "-batch", "-bail", "-init", "/dev/null", "-cmd", ".timeout 5000", "-json",
  ]
  let repo = literal(repository.to_lower())
  let id = literal(task)
  let key = "repository=\{repo} AND task_id=\{id}"

  let change = match action {
    Get => ""
    Prepare =>
      "INSERT OR IGNORE INTO workers(repository,task_id) VALUES(\{repo},\{id});"
    Attach(thread) =>
      (
        $|INSERT INTO workers VALUES(\{repo},\{id},\{literal(thread)})
        $|ON CONFLICT(repository,task_id) DO UPDATE SET thread_id=excluded.thread_id
        $|WHERE workers.thread_id IS NULL OR workers.thread_id=excluded.thread_id;
      )
    Cancel => "DELETE FROM workers WHERE \{key} AND thread_id IS NULL;"
  }

  let select = "SELECT thread_id,changes() AS changed FROM workers WHERE \{key};"

  let sql = try {
    if action is Get {
      if @store.missing(db) {
        return Json::null()
      }

      args.push("-readonly")
      select
    } else {
      @store.prepare_directory(dir)
      // pr-wake reads this registry directly. Keep the mutation and its snapshot in one transaction.
      (
        $|BEGIN IMMEDIATE;
        $|CREATE TABLE IF NOT EXISTS workers(
        $| repository TEXT NOT NULL, task_id TEXT NOT NULL, thread_id TEXT UNIQUE,
        $| PRIMARY KEY(repository,task_id));
        $|\{change}
        $|\{select}
        $|COMMIT;
      )
    }
  } catch {
    err => @failure.fail(err.user_message())
  }

  args.push(if db.has_prefix("-") { "./" + db } else { db })
  args.push(sql)
  let result = @process.run_command("sqlite3", args[:], env.to_map()) catch {
    _ => @failure.fail("could not run sqlite3 for worker registration")
  }

  if result.status != 0 {
    if action is Attach(_) &&
      result.stderr.contains("UNIQUE constraint failed: workers.thread_id") {
      raise RegistrationConflict(
        "this worker is already attached to a different task",
      )
    }

    @failure.fail(
      "could not read or save worker registration: " + result.stderr,
    )
  }

  if result.stdout == "" && action is (Get | Cancel) {
    return Json::null()
  }

  let rows = @jsonio.parse(result.stdout) catch {
    _ => @failure.fail("invalid registry response")
  }
  guard rows is Array([row]) else { @failure.fail("invalid registry response") }

  if action is Cancel {
    raise RegistrationConflict("cannot cancel an attached worker")
  }

  let changed = @jsonio.field(row, "changed") == (1 : Json)
  if action is Attach(_) && !changed {
    raise RegistrationConflict(
      "this task is already attached to a different worker",
    )
  }

  let fields : Map[String, Json] = { "status": "pending" }

  if @jsonio.field(row, "thread_id") is String(thread) {
    fields["status"] = "attached"
    fields["hostId"] = "durable"
    fields["threadId"] = Json::string(thread)
  }

  if action is Prepare {
    fields["created"] = Json::boolean(changed)
  }

  Json::object(fields)
}
