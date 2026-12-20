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

    def test_processed_review_return_silences_only_the_reviewer(self):
        rig = Rig()
        rig.manifest["automaticReviewReturn"] = True
        rig.fixture.sessions.append({"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True, "returnDelivery": {"status": "processed", "eventId": "crew-return-1"}})
        rig.fixture.progress_status["reviewer"] = "completed"
        rig.run(0)
        result = rig.run(3600)

        self.assertEqual(result["findings"], [("launch:task:worker", "stalled")])
        self.assertEqual(result["reviews"]["review:task:reviewer"]["basis"], "automatic")

    def test_same_version_requested_again_is_watched_again(self):
        rig = Rig()
        rig.manifest["automaticReviewReturn"] = True
        session = {"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True, "returnDelivery": {"status": "processed", "eventId": "crew-return-1"}}
        rig.fixture.sessions.append(session)
        rig.fixture.progress_status["reviewer"] = "completed"
        rig.run(0)
        session["returnDelivery"] = {"status": "no_record", "eventId": "crew-return-2"}
        result = rig.run(3600)

        self.assertIn(("review:task:reviewer", "stalled"), result["findings"])
        self.assertIsNone(result["reviews"]["review:task:reviewer"]["basis"])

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
        rig.run(7200)
        rig.run(9000)

        self.assertEqual(len(rig.events), 1)

    def test_another_callers_unknown_delivery_is_reported(self):
        rig = Rig()
        rig.receipts.append({"generation": "g1", "caller": "other-worker", "kind": "event", "eventId": "other", "outcome": "unknown"})
        result = rig.run(0)

        self.assertEqual(result["coverage"], "incomplete")
        self.assertEqual(len(rig.events), 1)
        self.assertIn("other-worker", rig.events[0]["prompt"])

    def test_unsent_stall_is_dropped_after_task_is_acknowledged(self):
        rig = Rig()
        rig.outcome = "not_sent"
        rig.run(0)
        rig.run(3600)
        rig.fixture.tasks["task"]["acknowledged"] = True
        rig.outcome = "done"
        rig.run(5400)

        self.assertEqual(len(rig.events), 1)
        self.assertEqual(rig.state["delivery"]["pending"], [])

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

    def test_repository_grant_lost_before_delivery_stops_the_whole_event(self):
        rig = Rig()
        rig.fixture.progress_status["worker"] = "failed"
        read = rig.call

        def revoke(args, payload):
            result = read(args, payload)

            if args[:3] == ["harnexus", "observer", "parents"] and rig.fixture.parent_reads == 4:
                result["parents"][0]["repositories"] = []

            return result

        rig.call = revoke

        with self.assertRaises(ObservationError):
            rig.run(1)

        self.assertEqual(rig.events, [])
        self.assertEqual(rig.persisted["delivery"]["pending"][0]["outcome"], "not_sent")

    def test_unavailable_collection_is_reported_once(self):
        rig = Rig()
        rig.fixture.tasks["task"]["prsKnown"] = False

        self.assertEqual(rig.run(0)["coverage"], "incomplete")
        self.assertEqual(len(rig.events), 1)
        self.assertIn("監視対象を取得できません", rig.events[0]["prompt"])
        rig.run(1800)

        self.assertEqual(len(rig.events), 1)

    def test_mixed_unsent_event_does_not_block_a_confirmed_ci_failure(self):
        rig = Rig()
        fixture = rig.fixture
        fixture.tasks["team"] = fixture.tasks.pop("task")
        fixture.sessions[0]["taskId"] = "team"
        fixture.sessions.append(dict(fixture.sessions[0], taskId="team:42", threadId="other"))
        fixture.tasks["team:42"] = dict(fixture.tasks["team"], worker="other")
        fixture.progress_status["other"] = "failed"
        fixture.tasks["team"]["prs"] = ["https://github.com/a/b/pull/1"]
        fixture.failed_checks = 1
        rig.outcome = "not_sent"
        rig.run(1)
        original, = rig.events

        self.assertIn("必須CI", original["prompt"])
        self.assertIn("turnが失敗", original["prompt"])
        rig.outcome = "done"
        removed = fixture.tasks.pop("team:42")
        rig.run(2)
        held = rig.run(3)

        self.assertEqual(len(rig.events), 2)
        self.assertNotEqual(rig.events[-1]["eventId"], original["eventId"])
        self.assertIn("必須CI", rig.events[-1]["prompt"])
        self.assertNotIn("turnが失敗", rig.events[-1]["prompt"])
        self.assertTrue(any(row["task"] == "team:42" and row["status"] == "failed"
                            and row["breakdown"][0]["carried"] for row in held["rows"]))
        fixture.tasks["team:42"] = removed
        rig.run(4)
        rig.run(5)

        self.assertEqual(len(rig.events), 3)
        self.assertEqual(len({event["eventId"] for event in rig.events}), 3)
        self.assertIn("turnが失敗しました: team:42（ワーカー: other）", rig.events[-1]["prompt"])
        self.assertNotIn("必須CI", rig.events[-1]["prompt"])

    def test_partial_scope_retains_unsent_failure_and_rearms_after_resolution(self):
        rig = Rig()
        fixture = rig.fixture
        fixture.sessions.append(dict(fixture.sessions[0], taskId="B", threadId="other"))
        fixture.tasks["B"] = dict(fixture.tasks["task"], worker="other")
        fixture.tasks["task"]["prs"] = ["https://github.com/a/b/pull/1"]
        fixture.failed_checks = 1
        rig.outcome = "not_sent"
        rig.run(1)
        original, = rig.events
        rig.outcome = "done"
        fixture.tasks["task"]["prsKnown"] = False
        rig.run(2)
        rig.run(3)

        self.assertEqual(len(rig.events), 2)
        self.assertIn("prs_unconfirmed", rig.events[-1]["prompt"])
        self.assertEqual(rig.state["decision"]["targets"]["launch:task:worker"]["since"], 1)
        fixture.tasks["task"]["prsKnown"] = True
        rig.run(4)

        self.assertEqual(rig.events[-1], original)
        fixture.tasks["B"]["prsKnown"] = False
        rig.run(5)
        fixture.failed_checks = 0
        rig.run(6)
        fixture.failed_checks = 1
        rig.run(7)

        self.assertEqual(len(rig.events), 5)
        self.assertIn("必須CI", rig.events[-1]["prompt"])
        self.assertNotIn("prs_unconfirmed", rig.events[-1]["prompt"])
        self.assertNotEqual(original["eventId"], rig.events[-1]["eventId"])

    def test_ci_failure_can_recur_while_pr_watch_is_unreadable(self):
        rig = Rig()
        rig.fixture.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "unreadable", "reason": "invalid"}]
        rig.fixture.failed_checks = 1

        self.assertEqual(rig.run(0)["coverage"], "incomplete")
        self.assertIn("必須CIが失敗しました", rig.events[-1]["prompt"])
        rig.fixture.failed_checks = 0
        rig.run(1800)
        count_before_recurrence = len(rig.events)
        rig.fixture.failed_checks = 1
        rig.run(3600)

        self.assertEqual(len(rig.events), count_before_recurrence + 1)
        self.assertIn("必須CIが失敗しました", rig.events[-1]["prompt"])

    def test_normal_ci_completion_does_not_wake_parent(self):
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

        self.assertEqual(rig.events, [])

    def test_unavailable_pr_is_reported_without_a_duplicate_progress_error(self):
        rig = Rig()
        rig.fixture.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}]
        rig.fixture.pr_fails = True
        rig.run(1)

        self.assertEqual(len(rig.events), 1)
        self.assertIn("PRを取得できません", rig.events[0]["prompt"])
        self.assertNotIn("進捗を取得できません", rig.events[0]["prompt"])


class Rig:
    def __init__(self):
        self.fixture = Fixture()
        self.events = []
        self.receipts = []
        self.saved_at_send = []
        self.outcome = "done"
        self.state = {"parent": "parent", "generation": "g1"}
        self.persisted = None
        self.manifest = {"parent": "parent", "generation": "g1", "observer": "watcher",
                         "tasks": self.fixture.tasks, "historyReconciled": "initial", "resolvedEvents": []}

    def call(self, argv, payload):
        if argv[:3] == ["harnexus", "autonomy", "history"]:
            return self.receipts

        if argv[:3] == ["harnexus", "observer", "event"]:
            self.events.append(copy.deepcopy(payload))
            self.saved_at_send.append(copy.deepcopy(self.persisted))

            if self.outcome == "unknown":
                self.receipts.insert(0, {"generation": "g1", "caller": "observer:watcher", "kind": "event", "eventId": payload["eventId"], "outcome": "unknown"})

            return {"outcome": self.outcome}

        return self.fixture(argv, payload)

    def save(self, state):
        self.persisted = copy.deepcopy(state)

    def run(self, now):
        self.fixture.now = now
        result = cycle(self.manifest, self.state, self.call, self.save, now)
        self.state = copy.deepcopy(self.persisted)
        return result
