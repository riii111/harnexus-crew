import json
import unittest

from harness.rig import with_rig
from harness.wake import GENERATION, PR, Monitor, scenario


class MonitorContract(unittest.TestCase):
    def test_review_and_ci_across_monitor_restarts(self):
        with_rig(scenario(), self.exercise)

    def exercise(self, rig):
        monitor = Monitor(rig)
        monitor.run("init")
        normal = monitor.run("run")
        self.assertEqual(normal["findings"], [])
        self.assertIn(("TR1", "independent_review", "reviewer"),
                      [(row["task"], row["step"], row["actor"]) for row in normal["rows"]])

        before = monitor.state.read_bytes()
        repeated = monitor.invoke("init")
        self.assertNotEqual(repeated.returncode, 0)
        self.assertIn("monitor state already exists", repeated.stderr)
        self.assertEqual(monitor.state.read_bytes(), before)

        default = monitor.run("list")
        self.assertNotIn("none", [row["actor"] for row in default["rows"]])
        self.assertEqual(monitor.state.read_bytes(), before)
        passed = monitor.run("list", "--all")
        self.assertIn(("TR1", "ci", "passed", "none"),
                      [(row["task"], row["step"], row["status"], row["actor"]) for row in passed["rows"]])
        self.assertEqual(monitor.state.read_bytes(), before)

        monitor.env["TEST_FAILED"] = "1"
        listed = monitor.run("list")
        self.assertIn(("TR1", "ci", "failed"), [(row["task"], row["step"], row["status"]) for row in listed["rows"]])
        self.assertEqual(monitor.state.read_bytes(), before)
        self.assertFalse(monitor.events.exists())

        for _ in range(2):
            failed = monitor.run("run")
            self.assertEqual(failed["findings"], [[f"pr:TR1:{PR}", f"ci_failed:{PR}:{'a' * 40}"]])
            self.assertEqual(failed["delivery"], ["unknown"])

        event, = monitor.events.read_text().splitlines()
        payload = json.loads(event)
        self.assertEqual((payload["threadId"], payload["generation"]), ("caller", GENERATION))
        self.assertIn(PR, payload["prompt"])
        receipt = {"generation": GENERATION, "caller": "observer:watcher", "kind": "event",
                   "eventId": payload["eventId"], "outcome": "unknown"}
        monitor.env["TEST_HISTORY"] = json.dumps([receipt])
        monitor.run("run")

        self.assertEqual(monitor.events.read_text().splitlines(), [event])
        monitor.env["TEST_HISTORY"] = json.dumps([receipt, dict(receipt, caller="w1")])
        other = monitor.run("run")

        self.assertIn([f"receipt:w1:event:{payload['eventId']}", "delivery_unknown"], other["findings"])
        self.assertEqual(len(monitor.events.read_text().splitlines()), 2)

    def test_unsent_failure_survives_scope_gap_until_recovery(self):
        with_rig(scenario(), self.retry)

    def retry(self, rig):
        monitor = Monitor(rig)
        monitor.run("init")
        monitor.env.update(TEST_FAILED="1", TEST_OUTCOME="not_sent")
        history = []

        def new_events():
            events = [json.loads(line) for line in monitor.events.read_text().splitlines()]
            self.assertEqual(events[:len(history)], history)
            added = events[len(history):]
            history.extend(added)
            return added

        monitor.run("run")
        original, = new_events()
        manifest = json.loads(monitor.manifest.read_text())
        manifest["tasks"]["TR1"]["prsKnown"] = False
        monitor.manifest.write_text(json.dumps(manifest))
        monitor.env["TEST_OUTCOME"] = "done"
        gap = monitor.run("run")

        self.assertEqual(gap["coverage"], "incomplete")
        self.assertIn(["scope:TR1", "prs_unconfirmed"], gap["findings"])
        notice, = new_events()
        self.assertNotEqual(notice["eventId"], original["eventId"])

        manifest["tasks"]["TR1"]["prsKnown"] = True
        monitor.manifest.write_text(json.dumps(manifest))
        monitor.run("run")
        self.assertEqual(new_events(), [original])

        monitor.env["TEST_FAILED"] = "0"
        monitor.run("run")
        self.assertEqual(new_events(), [])

        monitor.env["TEST_FAILED"] = "1"
        monitor.run("run")
        recurrence, = new_events()
        self.assertNotEqual(recurrence["eventId"], original["eventId"])
