"""Run the same monitor scenarios against a replacement HARNEXUS_CREW_MONITOR command."""

import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import unittest

from harness.cases import REPO
from harness.rig import with_rig

GENERATION = "dc15c29c-c304-463b-bdc2-387bb2b667d4"
PR = "https://github.com/o/r/pull/3"


def scenario():
    launch = json.loads((REPO / "test/cases/launch-creates-worker.json").read_text())
    review = json.loads((REPO / "test/cases/review-creates-reviewer.json").read_text())
    launch.update(name="monitor-contract", argv=[], git=review["git"])
    launch["files"].update(review["files"])
    launch["env"]["FAKE_AUTONOMOUS_WORKER"] = "w1"
    launch["bridge"] = [
        {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "bound": True, "threadId": "w1"}},
        review["bridge"][0],
        {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "bound": True, "threadId": "r1"}},
    ]
    return launch


class MonitorContract(unittest.TestCase):
    def test_review_and_ci_across_monitor_restarts(self):
        with_rig(scenario(), self.exercise)

    def exercise(self, rig):
        env = rig.sandbox.env

        for action, caller in [("launch", "caller"), ("review", "w1")]:
            env["CODEX_THREAD_ID"] = caller
            result = rig.run([action, "--request", f"{action}.json", "--autonomy-generation", GENERATION])
            self.assertEqual(result["code"], 0, result)

        root = Path(rig.sandbox.root)
        commands = root / "bin"
        (commands / "harnexus-crew").symlink_to(Path(rig.cli[0]).resolve())

        for name in ("harnexus", "pr-wake", "gh-loupe"):
            path = commands / name
            path.write_bytes((REPO / "test/harness/monitor_commands.py").read_bytes())
            path.chmod(0o700)

        manifest = root / "manifest.json"
        state = root / "monitor.json"
        events = root / "events"
        manifest.write_text(json.dumps({
            "parent": "caller", "generation": GENERATION, "observer": "watcher",
            "historyReconciled": "reviewed", "resolvedEvents": [],
            "tasks": {"TR1": {"worker": "w1", "prsKnown": True, "prs": [PR], "acknowledged": False}},
        }))
        env.pop("CODEX_THREAD_ID")
        env.update(TEST_PR=PR, TEST_GENERATION=GENERATION, TEST_EVENTS=str(events))
        override = os.environ.get("HARNEXUS_CREW_MONITOR")
        command = shlex.split(override) if override else [sys.executable, "-m", "scripts.autonomy_wake"]

        def monitor(action):
            result = subprocess.run([*command, action, "--manifest", str(manifest), "--state", str(state)],
                                    cwd=REPO, env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)

            if action != "init":
                return json.loads(result.stdout)

        monitor("init")
        normal = monitor("run")
        self.assertEqual(normal["findings"], [])
        self.assertIn(("TR1", "independent_review", "reviewer"),
                      [(row["task"], row["step"], row["actor"]) for row in normal["rows"]])

        env["TEST_FAILED"] = "1"
        before = state.read_bytes()
        listed = monitor("list")
        self.assertIn(("TR1", "ci", "failed"), [(row["task"], row["step"], row["status"]) for row in listed["rows"]])
        self.assertEqual(state.read_bytes(), before)
        self.assertFalse(events.exists())

        for _ in range(2):
            failed = monitor("run")
            self.assertEqual(failed["findings"], [[f"pr:TR1:{PR}", f"ci_failed:{PR}:{'a' * 40}"]])
            self.assertEqual(failed["delivery"], ["unknown"])

        event, = events.read_text().splitlines()
        payload = json.loads(event)
        self.assertEqual((payload["threadId"], payload["generation"]), ("caller", GENERATION))
        self.assertIn(PR, payload["prompt"])
