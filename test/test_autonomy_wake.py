import copy
import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.autonomy_wake import cycle
from scripts.wake_observe import ObservationError
from harness.wake import Fixture


class WakeCycleTest(unittest.TestCase):
    def test_unchanged_work_sends_nothing_then_stall_sends_once(self):
        rig = Rig()
        first = rig.run(0)

        self.assertEqual(first["findings"], [])
        self.assertEqual(rig.events, [])
        second = rig.run(3600)

        self.assertEqual(second["findings"], [("launch:task:worker", "stalled")])
        self.assertEqual(len(rig.events), 1)
        rig.run(5400)

        self.assertEqual(len(rig.events), 1)

    def test_delivery_is_reserved_before_sending(self):
        rig = Rig()
        rig.run(0)
        rig.run(3600)
        saved = rig.saved_at_send[0]["delivery"]["pending"][0]

        self.assertEqual(saved["outcome"], "sending")
        self.assertEqual(saved["event"], rig.events[0])

    def test_unknown_delivery_prevents_a_repeat(self):
        rig = Rig()
        rig.outcome = "unknown"
        rig.run(0)

        self.assertEqual(rig.run(3600)["delivery"], ["unknown"])
        rig.run(5400)

        self.assertEqual(len(rig.events), 1)

    def test_unknown_delivery_does_not_block_a_later_failure(self):
        rig = Rig()
        rig.outcome = "unknown"
        rig.run(0)
        rig.run(3600)
        rig.fixture.progress_status["worker"] = "failed"
        rig.outcome = "done"
        rig.run(5400)

        self.assertEqual(len(rig.events), 2)
        self.assertIn("turnが失敗しました", rig.events[1]["prompt"])

    def test_not_sent_retries_the_same_event(self):
        rig = Rig()
        rig.outcome = "not_sent"
        rig.run(0)
        rig.run(3600)
        rig.outcome = "done"
        rig.run(5400)

        self.assertEqual(len(rig.events), 2)
        self.assertEqual(rig.events[0], rig.events[1])

    def test_generation_change_prevents_delivery(self):
        rig = Rig()
        rig.run(0)
        rig.fixture.remove_after_read = True
        rig.fixture.parent_reads = 0

        with self.assertRaises(ObservationError):
            rig.run(3600)

        self.assertEqual(rig.events, [])

    def test_unavailable_collection_is_reported_once(self):
        rig = Rig()
        rig.fixture.tasks["task"]["prsKnown"] = False

        self.assertEqual(rig.run(0)["coverage"], "incomplete")
        self.assertEqual(len(rig.events), 1)
        self.assertIn("監視対象を取得できません", rig.events[0]["prompt"])
        rig.run(1800)

        self.assertEqual(len(rig.events), 1)

    def test_ci_failure_can_recur_while_pr_watch_is_unreadable(self):
        rig = Rig()
        rig.fixture.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "unreadable", "reason": "invalid"}]
        rig.fixture.failed_checks = 1

        self.assertEqual(rig.run(0)["coverage"], "incomplete")
        self.assertIn("必須CIが失敗しました", rig.events[-1]["prompt"])
        rig.fixture.failed_checks = 0
        rig.run(1800)
        rig.fixture.failed_checks = 1
        rig.run(3600)

        self.assertIn("必須CIが失敗しました", rig.events[-1]["prompt"])

    def test_ci_completion_waits_for_later_checks_and_merge_gate(self):
        rig = Rig()
        rig.fixture.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}]
        rig.fixture.required_passed = 1
        rig.fixture.all_pending = 2
        rig.fixture.merge_state = "BLOCKED"
        rig.run(1)

        self.assertEqual(rig.events, [])
        rig.fixture.all_pending = 0
        rig.fixture.merge_state = "CLEAN"
        rig.run(2)

        self.assertEqual(len(rig.events), 1)
        self.assertIn("必須CIが完了しました", rig.events[0]["prompt"])


class Rig:
    def __init__(self):
        self.fixture = Fixture()
        self.events = []
        self.saved_at_send = []
        self.outcome = "done"
        self.state = {"parent": "parent", "generation": "g1"}
        self.persisted = None
        self.manifest = {"parent": "parent", "generation": "g1", "observer": "watcher",
                         "tasks": self.fixture.tasks, "historyReconciled": "initial", "resolvedEvents": []}

    def call(self, argv, payload):
        if argv[:3] == ["harnexus", "autonomy", "history"]:
            return []

        if argv[:3] == ["harnexus", "observer", "event"]:
            self.events.append(copy.deepcopy(payload))
            self.saved_at_send.append(copy.deepcopy(self.persisted))
            return {"outcome": self.outcome}

        return self.fixture(argv, payload)

    def save(self, state):
        self.persisted = copy.deepcopy(state)

    def run(self, now):
        self.fixture.now = now
        result = cycle(self.manifest, self.state, self.call, self.save, now)
        self.state = copy.deepcopy(self.persisted)
        return result
