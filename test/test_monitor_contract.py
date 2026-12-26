import json
import fcntl
import unittest
from pathlib import Path

from harness.rig import with_rig
from harness.wake import GENERATION, PR, Monitor, scenario


class MonitorContract(unittest.TestCase):
    def test_recovery_and_recurrence_while_pr_scope_is_unknown(self):
        with_rig(scenario(), self.recovery_with_unknown_prs)

    def recovery_with_unknown_prs(self, rig):
        monitor = Monitor(rig)
        manifest = json.loads(monitor.manifest.read_text())
        manifest["tasks"] = {}
        monitor.manifest.write_text(json.dumps(manifest))
        monitor.run("init")
        monitor.env.update(TEST_TURN="failed", TEST_FAILED="1", TEST_OUTCOME="done")
        monitor.run("run")
        self.assertEqual(len(monitor.events.read_text().splitlines()), 1)

        monitor.env.update(TEST_TURN="inProgress", TEST_FAILED="0")
        monitor.run("run")
        listed = monitor.run("list", "--all")
        self.assertFalse(any(row["status"] == "failed" for row in listed["rows"]))
        self.assertTrue(any(row["status"] == "working" for row in listed["rows"]))
        self.assertTrue(any(row["status"] == "passed" for row in listed["rows"]))

        monitor.env.update(TEST_TURN="failed", TEST_FAILED="1")
        monitor.run("run")
        self.assertEqual(len(monitor.events.read_text().splitlines()), 2)

    def test_discovered_worker_acceptance_and_identity(self):
        with_rig(scenario(), self.acceptance)

    def acceptance(self, rig):
        monitor = Monitor(rig)
        manifest = json.loads(monitor.manifest.read_text())
        manifest["tasks"] = {}
        monitor.manifest.write_text(json.dumps(manifest))
        monitor.run("init")
        monitor.env["TEST_TURN"] = "completed"
        before = monitor.state.read_bytes()
        listed = monitor.run("list")
        self.assertEqual(monitor.state.read_bytes(), before)
        self.assertIn(("TR1", "completion", "confirmation_needed"),
                      [(row["task"], row["step"], row["status"]) for row in listed["rows"]])
        self.assertTrue(any(gap.get("reason") == "prs_unconfirmed" for gap in listed["gaps"]))

        compact = monitor.run("list", "--actor", "orchestrator", "--compact")

        self.assertNotIn("tasks", compact)
        self.assertNotIn("evidence", compact)
        self.assertTrue(all(row["actor"] == "orchestrator" for row in compact["rows"]))
        completion, = [row for row in compact["rows"] if row["step"] == "completion"]
        part, = completion["breakdown"]
        self.assertEqual(part["nextAction"], "verify_completion")
        self.assertEqual(part["refs"][0]["session"], "launch:TR1:w1")
        self.assertEqual(compact["coverage"], "incomplete")
        self.assertTrue(any(gap["reason"] == "prs_unconfirmed" for gap in compact["gaps"]))
        self.assertEqual(monitor.state.read_bytes(), before)

        denied = monitor.invoke("accept", "TR1", "--worker", "w1")
        self.assertNotEqual(denied.returncode, 0)
        self.assertEqual(monitor.state.read_bytes(), before)
        monitor.env["CODEX_THREAD_ID"] = "caller"
        denied = monitor.invoke("accept", "TR1", "--worker", "wrong")
        self.assertNotEqual(denied.returncode, 0)
        self.assertEqual(monitor.state.read_bytes(), before)

        with monitor.state.with_name(monitor.state.name + ".lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            denied = monitor.invoke("accept", "TR1", "--worker", "w1")
            self.assertNotEqual(denied.returncode, 0)
            self.assertEqual(monitor.state.read_bytes(), before)

        manifest["generation"] = "another-generation"
        monitor.manifest.write_text(json.dumps(manifest))
        denied = monitor.invoke("accept", "TR1", "--worker", "w1")
        self.assertNotEqual(denied.returncode, 0)
        self.assertEqual(monitor.state.read_bytes(), before)
        manifest["generation"] = GENERATION
        monitor.manifest.write_text(json.dumps(manifest))
        accepted = monitor.run("accept", "TR1", "--worker", "w1")
        self.assertTrue(accepted["accepted"])
        saved = monitor.state.read_bytes()
        monitor.run("accept", "TR1", "--worker", "w1")
        self.assertEqual(monitor.state.read_bytes(), saved)
        listed = monitor.run("list", "--all")
        self.assertEqual(listed["tasks"]["TR1"], "finished")
        self.assertFalse(any(row["status"] == "confirmation_needed" for row in listed["rows"]))
        self.assertFalse(any(gap.get("reason") == "prs_unconfirmed" for gap in listed["gaps"]))
        self.assertEqual(monitor.state.read_bytes(), saved)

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

    def test_corrupt_review_state_preserves_collection_gaps(self):
        def exercise(rig):
            monitor = Monitor(rig)
            monitor.run("init")
            root = Path(monitor.env["XDG_STATE_HOME"])
            state, = root.glob("harnexus-crew/review/*/state.json")
            state.write_text("{")

            for args in [(), ("--actor", "orchestrator", "--compact")]:
                with self.subTest(args=args):
                    listed = monitor.run("list", *args)

                    self.assertEqual(listed["coverage"], "incomplete")
                    self.assertIn("collection_unavailable", [gap["reason"] for gap in listed["gaps"]])
                    self.assertFalse(listed.get("evidence"))

        with_rig(scenario(), exercise)

    def test_collection_diagnostics_change_without_exposing_stderr_or_notifying_twice(self):
        with_rig(scenario(), self.diagnostics)

    def diagnostics(self, rig):
        monitor = Monitor(rig)
        monitor.run("init")
        monitor.env.update(TEST_WATCH_ERROR="1", TEST_OUTCOME="done")
        listed = monitor.run("list")
        gap, = [item for item in listed["gaps"] if item["reason"] == "collection_unavailable"]
        self.assertEqual(gap["detail"], "PR watch state unavailable")
        self.assertEqual(monitor.run("run")["collectionError"], gap["detail"])
        event, = monitor.events.read_text().splitlines()

        del monitor.env["TEST_WATCH_ERROR"]
        manifest = json.loads(monitor.manifest.read_text())
        manifest["tasks"]["TR1"]["prs"] = ["https://github.com/outside/repo/pull/1"]
        monitor.manifest.write_text(json.dumps(manifest))
        changed = monitor.run("run")

        self.assertEqual(changed["collectionError"], "PR is outside the authorized repositories")
        self.assertEqual(monitor.events.read_text().splitlines(), [event])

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
