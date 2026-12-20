///|
test "runnable paths are resolved by name, search path and working directory" {
  let work = Some("/work")
  let found = Some("/b/tool")
  let with_local = ["/work/tool", "/b/tool"]
  let with_directory = ["/b/", "/b/tool"]
  for
    (label, name, path, cwd, files, expected) in [
      (
        "first runnable wins",
        "tool",
        Some("/a:/b"),
        work,
        ["/a/tool", "/b/tool"],
        Some("/a/tool"),
      ),
      ("skip non-runnable", "tool", Some("/a:/b:/c"), work, ["/b/tool"], found),
      ("last entry matches", "tool", Some("/a:/b"), work, ["/b/tool"], found),
      ("all entries miss", "tool", Some("/a:/c"), work, ["/b/tool"], None),
      ("skip empty entry", "tool", Some(":/b"), work, with_local, found),
      ("explicit PATH", "tool", Some("/b"), work, with_local, found),
      ("unset PATH", "tool", None, work, with_local, None),
      ("nonempty name", "tool", Some("/b"), work, with_directory, found),
      ("empty name", "", Some("/b"), work, with_directory, None),
      (
        "relative entry",
        "tool",
        Some("rel"),
        work,
        ["/work/rel/tool"],
        Some("/work/rel/tool"),
      ),
      (
        "relative entry without cwd",
        "tool",
        Some("rel"),
        None,
        ["/work/rel/tool"],
        None,
      ),
      (
        "absolute name bypasses PATH",
        "/abs/tool",
        Some("/b"),
        work,
        ["/abs/tool", "/b/abs/tool"],
        Some("/abs/tool"),
      ),
      (
        "relative name with slash",
        "bin/tool",
        Some("/b"),
        work,
        ["/work/bin/tool"],
        Some("/work/bin/tool"),
      ),
      (
        "slash without cwd",
        "bin/tool",
        Some("/b"),
        None,
        ["/work/bin/tool"],
        None,
      ),
    ] {
    let actual = find(name, path, cwd, only(files))
    assert_eq((label, actual), (label, expected))
  }
}

///|
test "a relative entry is taken from the working directory and kept as written" {
  let runnable = only(["/work/./tool", "/work/rel/tool", "/work/../b/tool"])
  let entries = [
    (".", "/work/./tool"),
    ("rel/", "/work/rel/tool"),
    ("../b", "/work/../b/tool"),
  ]

  for entry in entries {
    assert_eq(
      find("tool", Some(entry.0), Some("/work"), runnable),
      Some(entry.1),
      msg=entry.0,
    )
  }
}

///|
test "a name with a slash is taken from the working directory instead of PATH" {
  let runnable = only(["/work/bin/tool", "/b/bin/tool"])

  for name in ["bin/tool", "./bin/tool"] {
    assert_eq(
      find(name, Some("/b"), Some("/work"), runnable),
      Some("/work/bin/tool"),
      msg=name,
    )
  }
}

///|
test "a directory that ends in a slash or is the root joins without doubling" {
  assert_eq(join_dir("/b/", "tool"), "/b/tool")
  assert_eq(join_dir("/", "tool"), "/tool")
}

///|
test "a file is runnable only when it is an executable regular file" {
  assert_true(is_runnable_file("/bin/sh"))

  for path in ["/bin", "/nonexistent/tool", "/etc/hosts"] {
    assert_false(is_runnable_file(path), msg=path)
  }
}

///|
test "in_env searches the PATH of the environment it is given" {
  let env = @environment.Env::new({ "PATH": "/nonexistent:/bin" })

  assert_eq(in_env(env)("sh"), Some("/bin/sh"))

  let empty = @environment.Env::new({})

  assert_eq(in_env(empty)("sh"), None)
}

///|
fn only(files : Array[String]) -> (String) -> Bool {
  path => files.contains(path)
}
