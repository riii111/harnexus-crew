"""Exercise the parent-side setup helper with a fake harnexus executable."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from harness.cases import REPO

HELPER = REPO / "skills/autonomy-wake-setup/bind.py"


class ObserverSetup(unittest.TestCase):
    def test_binds_each_approved_generation_only_from_its_workspace(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            workspace = root / "approved"
            workspace.mkdir()
            config = root / "harnexus" / "autonomy-observers.json"
            config.parent.mkdir()
            mock = root / "harnexus-cli"
            mock.mkdir()
            fake = mock / "harnexus"
            fake.write_text(f"""#!{sys.executable}
import json, os, sys
from pathlib import Path

with Path(os.environ["calls"]).open("a") as file:
    print(json.dumps([sys.argv[2], sys.stdin.read()]), file=file)
status = json.loads(os.environ["status"])
if sys.argv[2] == "status":
    print(json.dumps(status))
elif sys.argv[2] == "bind":
    _, body = json.loads(Path(os.environ["calls"]).read_text().splitlines()[-1])
    print(json.dumps({{"threadId": status["threadId"], **json.loads(body)}}))
else:
    sys.exit(1)
""")
            fake.chmod(0o755)
            calls = root / "calls"
            env = {**os.environ, "CODEX_THREAD_ID": "parent", "XDG_CONFIG_HOME": str(root),
                   "PATH": str(mock) + os.pathsep + os.environ["PATH"], "calls": str(calls)}

            def invoke(generation, repo="example/app", cwd=workspace, **overrides):
                status = {"threadId": "parent", "active": True, "generation": generation,
                          "repositories": [repo], **overrides}
                return subprocess.run([sys.executable, str(HELPER), generation], cwd=cwd,
                                      env={**env, "status": json.dumps(status)}, capture_output=True)

            self.assertEqual(0, invoke("one").returncode)
            self.assertFalse(calls.exists())

            config.write_text(json.dumps({str(workspace): {"sourceThreadId": "observer",
                                                           "repositories": ["example/app"]}}))
            config.chmod(0o600)

            self.assertEqual(0, invoke("one", cwd=root).returncode)
            self.assertFalse(calls.exists())
            self.assertEqual(0, invoke("one", repo="other/app").returncode)
            self.assertNotEqual(0, invoke("one", active=False).returncode)
            self.assertEqual(0, invoke("one").returncode)
            self.assertEqual(0, invoke("two").returncode)
            config.chmod(0o644)

            self.assertNotEqual(0, invoke("two").returncode)

            bound = [json.loads(body) for operation, body in map(json.loads, calls.read_text().splitlines())
                     if operation == "bind"]

            self.assertEqual([{"generation": "one", "sourceThreadId": "observer"},
                              {"generation": "two", "sourceThreadId": "observer"}], bound)
