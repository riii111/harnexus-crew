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
    session = {"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True}

    if delivery is not None:
        session["returnDelivery"] = delivery

    run.sessions.append(session)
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

    def test_processed_return_of_a_finished_reviewer_is_complete_without_a_manual_record(self):
        target = judge(reviewed({"status": "processed", "eventId": "crew-return-1"}))

        self.assertTrue(target["complete"])
        self.assertEqual(target["review"], {"return": "processed", "turn": "completed", "basis": "automatic", "automaticMatch": True, "reconcile": False})

    def test_processed_return_waits_for_the_reviewers_turn_to_finish(self):
        target = judge(reviewed({"status": "processed", "eventId": "crew-return-1"}, turn="inProgress"))

        self.assertFalse(target["complete"])
        self.assertIsNone(target["review"]["basis"])

    def test_processed_return_needs_a_manual_record_of_that_request_while_automatic_judgement_is_off(self):
        records = [
            (None, None),
            ({"base": "base", "head": "head"}, None),
            ({"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-0"}, None),
            ({"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-1"}, "manual"),
        ]

        for record, basis in records:
            with self.subTest(record=record):
                run = reviewed({"status": "processed", "eventId": "crew-return-1"})
                run.tasks["task"]["acceptedReviews"] = [] if record is None else [record]
                target = judge(run, automatic=False)

                self.assertEqual(target["review"]["basis"], basis)
                self.assertTrue(target["review"]["automaticMatch"])

    def test_unsettled_returns_need_reconciliation_and_ignore_manual_records(self):
        deliveries = [
            {"status": "pending", "eventId": "crew-return-1"},
            {"status": "not_sent", "eventId": "crew-return-1"},
            {"status": "unknown", "eventId": "crew-return-1"},
            {"status": "unverifiable", "eventId": "crew-return-1", "reason": "request_changed"},
            {"status": "unverifiable", "eventId": "crew-return-1", "reason": "record_invalid"},
            {"status": "unverifiable", "eventId": "crew-return-1", "reason": "history_unavailable"},
            {"status": "unverifiable", "eventId": "crew-return-1", "reason": "history_out_of_range"},
            "processed",
        ]

        for delivery, automatic in [(delivery, automatic) for delivery in deliveries for automatic in (True, False)]:
            with self.subTest(delivery=delivery, automatic=automatic):
                run = reviewed(delivery)
                run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-1"}]
                target = judge(run, automatic=automatic)

                self.assertFalse(target["complete"])
                self.assertTrue(target["review"]["reconcile"])

    def test_missing_return_record_is_complete_only_with_a_manual_record_of_that_request(self):
        records = [
            ({"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-2"}, True),
            ({"base": "base", "head": "head"}, False),
            ({"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-1"}, False),
            ({"base": "base", "head": "head", "reviewer": "other", "returnEventId": "crew-return-2"}, False),
            ({"base": "base", "head": "old-head", "reviewer": "reviewer", "returnEventId": "crew-return-2"}, False),
        ]

        for record, complete, automatic in [(*item, automatic) for item in records for automatic in (True, False)]:
            with self.subTest(record=record, automatic=automatic):
                run = reviewed({"status": "no_record", "eventId": "crew-return-2"})
                run.tasks["task"]["acceptedReviews"] = [record]
                target = judge(run, automatic=automatic)

                self.assertEqual(target["complete"], complete)
                self.assertEqual(target["review"]["basis"], "manual" if complete else None)
                self.assertEqual(target["review"]["return"], "no_record")

    def test_manual_record_waits_for_the_reviewers_turn_to_finish(self):
        run = reviewed({"status": "no_record", "eventId": "crew-return-2"}, turn="inProgress")
        run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head", "reviewer": "reviewer", "returnEventId": "crew-return-2"}]

        self.assertFalse(judge(run)["complete"])

    def test_request_without_a_return_id_keeps_using_the_base_and_head_record(self):
        for delivery in ({"status": "not_applicable", "reason": "legacy_request"}, None):
            with self.subTest(delivery=delivery):
                run = reviewed(delivery)
                run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head"}]
                target = judge(run)

                self.assertTrue(target["complete"])
                self.assertEqual(target["review"]["basis"], "legacy")

    def test_reviewer_that_only_finished_its_turn_is_not_complete(self):
        target = judge(reviewed({"status": "no_record", "eventId": "crew-return-1"}))

        self.assertFalse(target["complete"])
        self.assertEqual(target["review"]["turn"], "completed")

    def test_unreadable_reviewer_is_not_complete_even_with_a_processed_return(self):
        run = reviewed({"status": "processed", "eventId": "crew-return-1"})
        run.progress_fails = True
        target = judge(run)

        self.assertFalse(target["complete"])
        self.assertIsNone(target["review"]["turn"])

    def test_manual_record_with_a_malformed_reviewer_is_refused(self):
        run = reviewed({"status": "no_record", "eventId": "crew-return-1"})
        run.tasks["task"]["acceptedReviews"] = [{"base": "base", "head": "head", "reviewer": 1}]

        with self.assertRaises(ObservationError):
            judge(run)
