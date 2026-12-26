"""Exercise bind-observer with a fake harnexus executable."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from harness.binaries import require_binary


class ObserverSetup(unittest.TestCase):
    def setUp(self):
        self.cli = require_binary("HARNEXUS_CREW_NATIVE")
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        self.workspace = root / "approved"
        self.workspace.mkdir()
        self.config = root / "harnexus" / "autonomy-observers.json"
        self.config.parent.mkdir()
        self.calls = root / "calls"
        mock = root / "bin"
        mock.mkdir()
        self.env = {"HOME": str(root), "XDG_CONFIG_HOME": str(root),
                    "PATH": str(mock) + os.pathsep + os.environ["PATH"], "calls": str(self.calls)}
        fake = mock / "harnexus"
        fake.write_text(f"""#!{sys.executable}
import json, os, sys
from pathlib import Path

body = sys.stdin.read()
with Path(os.environ["calls"]).open("a") as file:
    print(json.dumps([sys.argv[2], body]), file=file)
status = json.loads(os.environ["status"])
if sys.argv[2] == "status":
    print(json.dumps(status))
elif sys.argv[2] == "bind":
    print(json.dumps({{**json.loads(body), "threadId": os.getenv("receipt", status["threadId"])}}))
else:
    sys.exit(1)
if os.getenv("fail") == sys.argv[2]:
    sys.exit(1)
""")
        fake.chmod(0o755)

    def approve(self, observer="dot"):
        approval = {"observer": observer, "repositories": ["example/app", "example/tools"]}
        self.config.write_text(json.dumps({str(self.workspace): approval}))
        self.config.chmod(0o600)

    def invoke(self, requested="one", *, cwd=None, expected=0, **overrides):
        status = {"threadId": "parent", "active": True, "generation": requested,
                  "repositories": ["example/app"], **overrides}
        result = subprocess.run([self.cli, "bind-observer", "--generation", requested],
                                cwd=cwd or self.workspace, env={**self.env, "status": json.dumps(status)},
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(expected, result.returncode, result)
        if not expected:
            return json.loads(result.stdout)["bound"]

    def test_binds_each_approved_generation_only_from_its_workspace(self):
        self.assertIs(self.invoke(), False)
        self.approve()
        self.assertIs(self.invoke(cwd=self.workspace.parent), False)
        self.assertFalse(self.calls.exists())
        self.assertIs(self.invoke(repositories=["example/app", "other/app"]), False)
        self.assertIs(self.invoke(repositories=[]), False)
        self.invoke(expected=1, active=False)
        self.invoke("stale", expected=1, generation="new")
        self.assertIs(self.invoke(), True)
        alias = self.workspace.with_name("alias")
        alias.symlink_to(self.workspace)
        self.assertIs(self.invoke("two", cwd=alias, repositories=["example/app", "example/tools"]), True)

        bound = [json.loads(body) for operation, body in map(json.loads, self.calls.read_text().splitlines())
                 if operation == "bind"]
        self.assertEqual([{"generation": "one", "sourceThreadId": "observer:dot"},
                          {"generation": "two", "sourceThreadId": "observer:dot"}], bound)

    def test_rejects_unsafe_config_before_contacting_host(self):
        self.invoke("   ", expected=2)
        self.approve("../dot")
        self.invoke(expected=1)
        self.approve()
        self.config.chmod(0o644)
        self.invoke(expected=1)
        self.config.chmod(0o600)
        target = self.config.rename(self.config.with_suffix(".private"))
        self.config.symlink_to(target)
        self.invoke(expected=1)
        self.config.unlink()
        os.mkfifo(self.config, 0o600)
        self.invoke(expected=1)
        self.assertFalse(self.calls.exists())

    def test_requires_successful_status_and_matching_receipt(self):
        self.approve()
        self.env["fail"] = "status"
        self.invoke(expected=1)
        self.assertEqual([["status", ""]], list(map(json.loads, self.calls.read_text().splitlines())))
        self.env["fail"] = "bind"
        self.invoke(expected=1)
        del self.env["fail"]
        self.env["receipt"] = "another-parent"
        self.invoke(expected=1)
