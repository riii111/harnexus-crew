"""Exercise Desk delivery across separate Crew processes with an isolated host."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from harness.binaries import require_binary


HOST = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
path = pathlib.Path(os.environ["DESK_TEST_HOST_STATE"])
state = json.loads(path.read_text())
operation = sys.argv[2]
request = json.load(sys.stdin) if operation != "desk-capabilities" else {}
question = {"id":"q1", "text":"Choose", "options":["A"], "expiresAt":"2099-01-01T00:00:00Z", "consumed":False}
if operation == "desk-capabilities":
    result = {"deskProtocol":1}
elif operation == "desk-get":
    result = {"status":"registered", "parentThreadId":"p", "generation":"g", "taskId":"T", "workerThreadId":"p", "revision":f"v{state['version']}", "reportRevision":state['version'], "expiresAt":"2099-01-02T00:00:00Z", "questions":[question]}
elif operation == "report-list":
    progress = {"questions":[{"id":"q1", "recipient":"person", "kind":"decision", "text":"Choose", "options":[{"text":"A"}]}]}
    result = {"records":[{"taskId":"T", "workerThreadId":None, "revision":state['version'], "parentPayload":{"selfReport":progress}}]}
elif operation == "desk-status":
    result = {**request, "outcome":state["outcomes"].get(request["eventId"], "not_recorded")}
elif operation == "desk-send":
    state["sends"] += 1
    outcome = "not_sent" if state["sends"] == 1 else "done"
    state["outcomes"][request["eventId"]] = outcome
    path.write_text(json.dumps(state))
    result = {"outcome":outcome}
else:
    raise SystemExit(2)
print(json.dumps(result))
'''


class DeskRestartTest(unittest.TestCase):
    def test_not_sent_consultation_survives_process_restarts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary_dir = root / "bin"
            binary_dir.mkdir()
            host = binary_dir / "harnexus"
            host.write_text(HOST)
            host.chmod(0o755)
            host_state = root / "host.json"
            host_state.write_text(json.dumps({"version": 1, "sends": 0, "outcomes": {}}))
            env = {**os.environ, "HOME": str(root), "XDG_STATE_HOME": str(root / "state"),
                   "PATH": str(binary_dir) + os.pathsep + os.environ["PATH"],
                   "DESK_TEST_HOST_STATE": str(host_state), "HARNEXUS_CREW_DESK_SEND": "1"}
            command = [require_binary("HARNEXUS_CREW_NATIVE"), "desk-send"]
            base = {"parentThreadId":"p", "generation":"g", "taskId":"T", "workerThreadId":"p", "revision":"v1", "reportRevision":1}

            def send(event, response, version):
                request = {**base, "eventId":event, "revision":f"v{version}", "reportRevision":version, "response":response}
                return subprocess.run(command, input=json.dumps(request), text=True, capture_output=True, env=env)

            first = send("first", {"kind":"consultation", "text":"First"}, 1)

            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertEqual(json.loads(first.stdout)["outcome"], "not_sent")
            state = json.loads(host_state.read_text())
            state["version"] = 2
            host_state.write_text(json.dumps(state))
            second = send("answer", {"kind":"answer", "questionId":"q1", "option":"A"}, 2)

            self.assertEqual(second.returncode, 0, second.stderr)
            duplicate = send("duplicate", {"kind":"consultation", "text":" First "}, 2)

            self.assertNotEqual(duplicate.returncode, 0)
            self.assertEqual(json.loads(host_state.read_text())["sends"], 2)
            different = send("different", {"kind":"consultation", "text":"Second"}, 2)

            self.assertEqual(different.returncode, 0, different.stderr)
            self.assertEqual(json.loads(host_state.read_text())["sends"], 3)
