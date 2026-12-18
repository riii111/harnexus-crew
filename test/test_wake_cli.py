import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class WakeCliTest(unittest.TestCase):
    def test_scheduled_process_sends_once_only_after_stall(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "harnexus").write_text(SHIM)
            (root / "harnexus").chmod(0o755)
            (root / "harnexus-crew").symlink_to(root / "harnexus")
            manifest = root / "manifest.json"
            state = root / "state.json"
            event_log = root / "events"
            manifest.write_text(json.dumps({"parent": "parent", "generation": "g", "observer": "watcher",
                                            "historyReconciled": "reviewed", "resolvedEvents": [],
                                            "tasks": {"task": {"worker": "worker", "prsKnown": True,
                                                               "prs": [], "acknowledged": False}}}))
            environment = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", WAKE_TEST_EVENTS=str(event_log))
            command = [sys.executable, "-m", "scripts.autonomy_wake"]
            options = ["--manifest", str(manifest), "--state", str(state)]
            subprocess.run(command + ["init"] + options, env=environment, cwd=Path(__file__).resolve().parent.parent, check=True, capture_output=True)
            first = subprocess.run(command + ["run"] + options, env=environment, cwd=Path(__file__).resolve().parent.parent, check=True, capture_output=True, text=True)

            self.assertEqual(json.loads(first.stdout)["findings"], [])
            self.assertFalse(event_log.exists())
            saved = json.loads(state.read_text())
            saved["decision"]["targets"]["launch:task:worker"]["since"] = 0
            state.write_text(json.dumps(saved))
            subprocess.run(command + ["run"] + options, env=environment, cwd=Path(__file__).resolve().parent.parent, check=True, capture_output=True)
            subprocess.run(command + ["run"] + options, env=environment, cwd=Path(__file__).resolve().parent.parent, check=True, capture_output=True)
            events = event_log.read_text().splitlines()

            self.assertEqual(len(events), 1)
            self.assertIn("進捗が60分以上確認できません", json.loads(events[0])["prompt"])

    def test_list_reads_while_a_scheduled_run_holds_the_lock_and_changes_nothing(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "harnexus").write_text(SHIM)
            (root / "harnexus").chmod(0o755)
            (root / "harnexus-crew").symlink_to(root / "harnexus")
            manifest = root / "manifest.json"
            state = root / "state.json"
            event_log = root / "events"
            manifest.write_text(json.dumps({"parent": "parent", "generation": "g", "observer": "watcher",
                                            "historyReconciled": "reviewed", "resolvedEvents": [],
                                            "tasks": {"task": {"worker": "worker", "prsKnown": True,
                                                               "prs": [], "acknowledged": False}}}))
            environment = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", WAKE_TEST_EVENTS=str(event_log))
            command = [sys.executable, "-m", "scripts.autonomy_wake"]
            options = ["--manifest", str(manifest), "--state", str(state)]
            repository = Path(__file__).resolve().parent.parent
            subprocess.run(command + ["init"] + options, env=environment, cwd=repository, check=True, capture_output=True)
            subprocess.run(command + ["run"] + options, env=environment, cwd=repository, check=True, capture_output=True)
            saved = json.loads(state.read_text())
            saved["decision"]["targets"]["launch:task:worker"]["since"] = 0
            state.write_text(json.dumps(saved))
            before = state.read_bytes()

            with Path(str(state) + ".lock").open("a") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                listed = subprocess.run(command + ["list", "--actor", "orchestrator"] + options, env=environment, cwd=repository, check=True, capture_output=True, text=True)

            rows = json.loads(listed.stdout)["rows"]

            self.assertEqual([(row["task"], row["step"], row["status"]) for row in rows], [("task", "implementation", "stalled")])
            self.assertFalse(event_log.exists())
            self.assertEqual(state.read_bytes(), before)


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
