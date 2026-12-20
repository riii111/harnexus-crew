import fcntl
import json
import subprocess
import sys
import unittest
from pathlib import Path

from harness.cases import REPO
from harness.rig import with_rig
from harness.wake import GENERATION, Monitor, scenario


class WakeCliTest(unittest.TestCase):
    def test_missing_crew_names_the_required_command(self):
        result = subprocess.run([sys.executable, "-m", "scripts.autonomy_wake", "list"],
                                env={"PATH": ""}, cwd=REPO, capture_output=True, text=True)

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("harnexus-crew monitor", result.stderr)
        self.assertIn("PATH", result.stderr)

    def test_scheduled_process_sends_once_only_after_stall(self):
        with_rig(scenario(), self.scheduled)

    def scheduled(self, rig):
        monitor = Monitor(rig)
        monitor.env["TEST_OUTCOME"] = "done"
        monitor.run("init", legacy=True)
        first = monitor.run("run", legacy=True)

        self.assertEqual(first["findings"], [])
        self.assertFalse(monitor.events.exists())
        saved = json.loads(monitor.state.read_text())
        saved["decision"]["targets"]["launch:TR1:w1"]["since"] = 0
        monitor.state.write_text(json.dumps(saved))
        monitor.run("run", legacy=True)
        monitor.run("run")
        event, = monitor.events.read_text().splitlines()

        self.assertIn("進捗が60分以上確認できません", json.loads(event)["prompt"])

    def test_list_reads_legacy_state_while_run_is_locked(self):
        with_rig(scenario(), self.locked)

    def locked(self, rig):
        monitor = Monitor(rig)
        monitor.state.write_text(json.dumps({"parent": "caller", "generation": GENERATION, "decision": {
            "parent": "caller", "generation": GENERATION, "observed_at": 0,
            "targets": {"launch:TR1:w1": {"progress": '["turn", "inProgress", "active"]', "since": 0}}}}))
        before = monitor.state.read_bytes()

        with Path(str(monitor.state) + ".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            blocked = monitor.invoke("run", legacy=True)
            listed = monitor.run("list", "--actor", "orchestrator", legacy=True)

        self.assertNotEqual(blocked.returncode, 0)
        self.assertIn(f"cannot lock {lock.name}", blocked.stderr)
        self.assertEqual([(row["task"], row["step"], row["status"]) for row in listed["rows"]],
                         [("TR1", "implementation", "stalled")])
        self.assertFalse(monitor.events.exists())
        self.assertEqual(monitor.state.read_bytes(), before)
