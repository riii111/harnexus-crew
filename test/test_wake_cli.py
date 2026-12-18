import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class WakeCliTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        (root / "harnexus").write_text(SHIM)
        (root / "harnexus").chmod(0o755)
        (root / "harnexus-crew").symlink_to(root / "harnexus")
        self.manifest = root / "manifest.json"
        self.state = root / "state.json"
        self.event_log = root / "events"
        self.manifest.write_text(json.dumps({"parent": "parent", "generation": "g", "observer": "watcher",
                                             "historyReconciled": "reviewed", "resolvedEvents": [],
                                             "tasks": {"task": {"worker": "worker", "prsKnown": True,
                                                                "prs": [], "acknowledged": False}}}))
        self.environment = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", WAKE_TEST_EVENTS=str(self.event_log))

    def wake(self, *arguments):
        command = [sys.executable, "-m", "scripts.autonomy_wake", *arguments, "--manifest", str(self.manifest), "--state", str(self.state)]
        return subprocess.run(command, env=self.environment, cwd=Path(__file__).resolve().parent.parent, check=True, capture_output=True, text=True)

    def test_scheduled_process_sends_once_only_after_stall(self):
        self.wake("init")
        first = self.wake("run")

        self.assertEqual(json.loads(first.stdout)["findings"], [])
        self.assertFalse(self.event_log.exists())
        saved = json.loads(self.state.read_text())
        saved["decision"]["targets"]["launch:task:worker"]["since"] = 0
        self.state.write_text(json.dumps(saved))
        self.wake("run")
        self.wake("run")
        events = self.event_log.read_text().splitlines()

        self.assertEqual(len(events), 1)
        self.assertIn("進捗が60分以上確認できません", json.loads(events[0])["prompt"])

    def test_list_reads_while_a_scheduled_run_holds_the_lock_and_changes_nothing(self):
        self.state.write_text(json.dumps({"parent": "parent", "generation": "g", "decision": {
            "parent": "parent", "generation": "g", "observed_at": 0,
            "targets": {"launch:task:worker": {"progress": '["turn","inProgress","same"]', "since": 0}}}}))
        before = self.state.read_bytes()

        with Path(str(self.state) + ".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            listed = self.wake("list", "--actor", "orchestrator")

        rows = json.loads(listed.stdout)["rows"]

        self.assertEqual([(row["task"], row["step"], row["status"]) for row in rows], [("task", "implementation", "stalled")])
        self.assertFalse(self.event_log.exists())
        self.assertEqual(self.state.read_bytes(), before)


SHIM = '''#!/usr/bin/env python3
import json, os, sys, time
args = sys.argv[1:]
if args[:2] == ["observer", "parents"]:
    result = {"outcome": "done", "parents": [{"threadId": "parent", "generation": "g", "repositories": ["a/b"]}]}
elif args[:2] == ["observer", "progress"]:
    result = {"outcome": "done", "childThreadId": "worker", "observedAt": int(time.time() * 1000), "turnId": "turn", "status": "inProgress", "progressToken": "same"}
elif args[:2] == ["observer", "event"]:
    payload = json.load(sys.stdin)
    with open(os.environ["WAKE_TEST_EVENTS"], "a") as output:
        output.write(json.dumps(payload) + "\\n")
    result = {"outcome": "done"}
elif args[:2] == ["autonomy", "history"]:
    result = []
elif args[0] == "state":
    result = {"parentThreadId": "parent", "autonomyGeneration": "g", "sessions": [{"kind": "launch", "taskId": "task", "threadId": "worker", "pending": None, "autonomyBound": True}]}
elif args[0] == "watch":
    result = {"prs": []}
else:
    raise SystemExit(2)
print(json.dumps(result))
'''
