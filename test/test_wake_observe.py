import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_observe import ObservationError, collect
from harness.wake import Fixture


def judge(run, automatic=True):
    observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, automatic=automatic, clock=lambda: run.now)
    return observed["review:task:reviewer"]


def reviewed(delivery, turn="completed"):
    run = Fixture()
    run.sessions.append({"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True, "returnDelivery": delivery})
    run.progress_status["reviewer"] = turn
    return run


class WakeObservationTest(unittest.TestCase):
    def test_observes_only_original_parent_and_child(self):
        run = Fixture()
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertEqual(observed["launch:task:worker"]["issues"], [])
        self.assertEqual(run.progress_inputs, [{"threadId": "parent", "generation": "g1", "childThreadId": "worker"}])
        self.assertEqual(run.parent_reads, 2)

    def test_generation_removed_during_read_prevents_use_of_observation(self):
        run = Fixture()
        run.remove_after_read = True

        with self.assertRaises(ObservationError):
            collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

    def test_unavailable_progress_keeps_pending_issue(self):
        run = Fixture()
        run.progress_fails = True
        run.sessions[0]["pending"] = "unknown"
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertIsNone(observed["launch:task:worker"]["progress"])
        self.assertEqual(observed["launch:task:worker"]["issues"], ["crew_pending"])

    def test_watched_pr_failure_is_reported_for_its_current_head(self):
        run = Fixture()
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}]
        run.failed_checks = 1
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertEqual(observed["pr:task:https://github.com/a/b/pull/1"]["issues"], ["ci_failed:https://github.com/a/b/pull/1:head"])

    def test_pr_read_failure_is_not_an_empty_result(self):
        run = Fixture()
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}]
        run.pr_fails = True
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertEqual(observed["pr:task:https://github.com/a/b/pull/1"]["issues"], ["pr_unavailable:https://github.com/a/b/pull/1"])

    def test_pr_outside_the_grant_is_not_queried(self):
        run = Fixture()
        run.tasks["task"]["prs"] = ["https://github.com/elsewhere/repo/pull/1"]

        with self.assertRaises(ObservationError):
            collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

    def test_pr_head_change_during_read_is_not_reported_as_passed(self):
        run = Fixture()
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}]
        run.head_changes = True
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertEqual(observed["pr:task:https://github.com/a/b/pull/1"]["issues"], ["pr_unavailable:https://github.com/a/b/pull/1"])

    def test_unreadable_watch_is_reported_as_unavailable(self):
        run = Fixture()
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "unreadable", "reason": "invalid record"}]
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertIn("pr_watch_unavailable:https://github.com/a/b/pull/1", observed["pr:task:https://github.com/a/b/pull/1"]["issues"])

    def test_only_accepted_review_for_the_exact_base_and_head_is_complete(self):
        run = Fixture()
        run.sessions.append({"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True})
        run.progress_status["reviewer"] = "completed"
        run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head"}]
        accepted = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertTrue(accepted["review:task:reviewer"]["complete"])
        run.sessions[-1]["head"] = "new-head"
        pending = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)

        self.assertFalse(pending["review:task:reviewer"]["complete"])

    def test_reviewer_stall_is_silenced_only_by_a_return_confirmed_for_the_latest_request(self):
        processed = {"status": "processed", "eventId": "crew-return-2"}
        missing = {"status": "no_record", "eventId": "crew-return-2"}
        legacy = {"status": "not_applicable", "reason": "legacy_request"}
        versions = {"base": "base", "head": "head"}
        manual = {**versions, "reviewer": "reviewer", "returnEventId": "crew-return-2"}
        cases = [
            (processed, "completed", True, None, "automatic"),
            (processed, "inProgress", True, None, None),
            (processed, "completed", False, None, None),
            (processed, "completed", False, versions, None),
            (processed, "completed", False, manual, "manual"),
            (missing, "completed", True, None, None),
            (missing, "completed", True, versions, None),
            (missing, "completed", True, manual, "manual"),
            (missing, "inProgress", True, manual, None),
            (missing, "completed", True, {**manual, "returnEventId": "crew-return-1"}, None),
            (missing, "completed", True, {**manual, "reviewer": "other"}, None),
            (missing, "completed", True, {**manual, "head": "old-head"}, None),
            (legacy, "completed", True, versions, "legacy"),
            (legacy, "completed", True, None, None),
        ]

        for delivery, turn, automatic, record, basis in cases:
            with self.subTest(delivery=delivery, turn=turn, automatic=automatic, record=record):
                run = reviewed(delivery, turn=turn)
                run.tasks["task"]["acceptedReviews"] = [] if record is None else [record]
                target = judge(run, automatic=automatic)

                self.assertEqual(target["review"]["basis"], basis)
                self.assertEqual(target["complete"], basis is not None)
                self.assertEqual(target["review"]["return"], delivery["status"])
                self.assertFalse(target["review"]["reconcile"])

    def test_unsettled_return_needs_reconciliation_whatever_the_manual_record_says(self):
        deliveries = [
            {"status": "pending", "eventId": "crew-return-2"},
            {"status": "not_sent", "eventId": "crew-return-2"},
            {"status": "unknown", "eventId": "crew-return-2"},
            {"status": "unverifiable", "eventId": "crew-return-2", "reason": "request_changed"},
            {"status": "unverifiable", "eventId": "crew-return-2", "reason": "record_invalid"},
            {"status": "unverifiable", "eventId": "crew-return-2", "reason": "history_unavailable"},
        ]

        for delivery in deliveries:
            for automatic in (True, False):
                with self.subTest(delivery=delivery, automatic=automatic):
                    run = reviewed(delivery)
                    run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-2"}]
                    target = judge(run, automatic=automatic)

                    self.assertFalse(target["complete"])
                    self.assertTrue(target["review"]["reconcile"])
