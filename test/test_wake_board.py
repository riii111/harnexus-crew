import copy
import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.autonomy_wake import cycle, overview
from harness.wake import Fixture

PR = "https://github.com/a/b/pull/1"
WATCH = {"worker": "worker", "pr": PR, "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}
REVIEW = {"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True}


class TurnOverviewTest(unittest.TestCase):
    def test_three_steps_of_one_task_are_three_rows_and_the_orchestrators_row_is_selectable(self):
        rig = parallel_steps()
        rows = rig.list()["rows"]

        self.assertEqual([(row["overall"], row["step"], row["status"], row["count"], row["actor"]) for row in rows], [
            ("working", "handoff", "unconfirmed", 1, "orchestrator"),
            ("working", "review_threads", "unresolved", 20, "unknown"),
            ("working", "ci", "pending", 2, "ci"),
        ])
        self.assertEqual([row["step"] for row in rig.list(actor="orchestrator")["rows"]], ["handoff"])

    def test_threads_read_again_keep_their_count_and_a_resolved_one_leaves_the_other_rows(self):
        rig = parallel_steps()
        rig.list()

        self.assertEqual(steps(rig.list())["review_threads"]["count"], 20)
        rig.fixture.threads.pop()
        rows = steps(rig.list())

        self.assertEqual(rows["review_threads"]["count"], 19)
        self.assertEqual(sorted(rows), ["ci", "handoff", "review_threads"])

    def test_one_row_keeps_each_reason_apart(self):
        rig = Rig()
        rig.fixture.sessions[0].update(pending="unknown", autonomyBound=None)
        row = steps(rig.list())["handoff"]

        self.assertEqual(row["status"], "mixed")
        self.assertEqual(sorted((part["status"], part["reason"], part["count"]) for part in row["breakdown"]),
                         [("pending", "crew_pending", 1), ("unconfirmed", "binding_unconfirmed", 1)])

    def test_same_step_of_another_actor_is_another_row(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.required = 3
        rig.fixture.failed_checks = 1
        rows = [(row["status"], row["count"], row["actor"]) for row in rig.list()["rows"] if row["step"] == "ci"]

        self.assertEqual(sorted(rows), [("failed", 1, "worker"), ("pending", 2, "ci")])

    def test_unreadable_required_checks_have_no_count_and_wait_for_the_orchestrator(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.required = 0
        row = steps(rig.list())["ci"]

        self.assertEqual((row["status"], row["count"], row["actor"]), ("required_unknown", None, "orchestrator"))

    def test_review_of_another_head_is_not_taken_as_a_review_of_the_present_head(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.sessions.append(dict(REVIEW, head="old-head", returnDelivery={"status": "processed", "eventId": "crew-return-1"}))
        rig.fixture.progress_status["reviewer"] = "completed"
        rig.manifest["automaticReviewReturn"] = True
        listed = rig.list(everything=True)

        self.assertEqual(steps(listed)["review_return"]["breakdown"][0]["refs"], [{"session": "review:task:reviewer", "base": "base", "head": "old-head"}])
        self.assertIn({"scope": "independent_review", "reason": "version_changed", "task": "task", "reviewed": "old-head", "current": ["head"]}, listed["gaps"])
        self.assertEqual(listed["coverage"], "incomplete")

    def test_merged_pr_without_an_accepted_report_is_not_listed_as_accepted(self):
        rig = Rig()
        rig.fixture.watches = [dict(WATCH, status="ended")]
        rig.fixture.pr_state = "MERGED"
        rig.fixture.required_passed = 1
        rig.fixture.progress_status["worker"] = "completed"
        listed = rig.list()
        row = steps(listed)["completion"]

        self.assertEqual((row["status"], row["actor"]), ("report_unconfirmed", "orchestrator"))
        self.assertEqual(listed["tasks"], {"task": "waiting"})
        rig.fixture.tasks["task"]["acknowledged"] = True
        accepted = rig.list(everything=True)

        self.assertEqual([(row["status"], row["actor"]) for row in accepted["rows"]], [("accepted", "none")])
        self.assertEqual(accepted["tasks"], {"task": "finished"})
        self.assertEqual(rig.list()["rows"], [])

    def test_unconfigured_observer_is_listed_as_an_unread_range(self):
        rig = Rig()
        del rig.manifest["observer"]
        listed = rig.list()

        self.assertEqual(listed["gaps"], [{"scope": "targets", "reason": "collection_unavailable"}])
        self.assertEqual([(row["task"], row["status"], row["actor"]) for row in listed["rows"]], [(None, "unobservable", "orchestrator")])
        self.assertEqual(listed["tasks"], {"task": "unknown"})

    def test_first_observation_cannot_tell_a_stall(self):
        rig = Rig()

        self.assertEqual(rig.list()["gaps"], [{"scope": "stall", "reason": "first_observation"}])
        rig.run(0)
        listed = rig.list(3600)

        self.assertEqual(listed["gaps"], [])
        self.assertEqual(listed["previousObservedAt"], 0)
        self.assertEqual([(row["status"], row["actor"]) for row in listed["rows"]], [("stalled", "orchestrator"), ("working", "worker")])

    def test_broken_history_is_listed_as_an_unread_range(self):
        rig = Rig()
        rig.run(0)
        rig.receipts = "unreadable"

        self.assertIn({"scope": "history", "reason": "unavailable"}, rig.list()["gaps"])
        rig.receipts = [{"generation": "g1", "caller": "other", "kind": "event", "eventId": str(number), "outcome": "done"} for number in range(200)]
        rig.state["history"] = {"window": [["other", "event", "older"]], "unknown": [], "gap": False, "reconciled": "initial"}

        self.assertIn({"scope": "history", "reason": "coverage_unknown"}, rig.list()["gaps"])

    def test_confirmed_ci_failure_stays_while_the_pr_watch_is_unreadable(self):
        rig = Rig()
        rig.fixture.watches = [{"worker": "worker", "pr": PR, "status": "unreadable", "reason": "invalid"}]
        rig.fixture.failed_checks = 1
        rows = {(row["step"], row["status"], row["actor"]) for row in rig.list()["rows"]}

        self.assertLessEqual({("ci", "failed", "worker"), ("pr", "unobservable", "orchestrator")}, rows)

    def test_failure_reported_before_is_carried_without_a_count_when_nothing_can_be_read(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.failed_checks = 1
        rig.run(1)
        rig.fixture.tasks["task"]["prsKnown"] = False

        for listed in (rig.list(2), rig.run(2)):
            with self.subTest(listed=listed):
                part = steps(listed)["ci"]["breakdown"][0]

                self.assertEqual((part["status"], part["carried"], part["count"]), ("failed", True, None))

    def test_failure_reported_before_is_carried_by_both_when_only_its_pr_cannot_be_read(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.failed_checks = 1
        rig.run(1)
        rig.fixture.pr_fails = True

        for rows in (rig.list(2)["rows"], rig.run(2)["rows"]):
            with self.subTest(rows=rows):
                part = next(row for row in rows if row["step"] == "ci")["breakdown"][0]

                self.assertEqual((part["status"], part["carried"], part["count"]), ("failed", True, None))
                self.assertIn(("pr", "unobservable"), [(row["step"], row["status"]) for row in rows])

    def test_listing_neither_sends_nor_saves(self):
        rig = Rig()
        rig.run(0)
        before = copy.deepcopy(rig.state)
        saves = rig.saves
        rig.list(3600)

        self.assertEqual(rig.events, [])
        self.assertEqual(rig.state, before)
        self.assertEqual(rig.saves, saves)
        rig.run(3600)

        self.assertEqual(len(rig.events), 1)

    def test_thread_left_after_a_fix_is_not_given_to_the_worker(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.threads = ["thread-1"]
        rig.fixture.progress_status["worker"] = "completed"
        row = steps(rig.list())["review_threads"]

        self.assertEqual(row["actor"], "unknown")
        self.assertEqual(row["breakdown"][0]["refs"], [{"pr": PR, "thread": "thread-1"}])

    def test_unconfirmed_return_is_the_orchestrators_and_a_processed_one_hides_only_itself(self):
        rig = Rig()
        rig.fixture.sessions.append(dict(REVIEW, returnDelivery={"status": "no_record", "eventId": "crew-return-1"}))
        rig.fixture.progress_status["reviewer"] = "completed"
        rig.fixture.sessions[0]["autonomyBound"] = None
        row = steps(rig.list(actor="orchestrator"))["review_return"]

        self.assertEqual((row["status"], row["breakdown"][0]["reason"]), ("unconfirmed", "no_record"))
        rig.fixture.sessions[1]["returnDelivery"] = {"status": "processed", "eventId": "crew-return-1"}
        rig.manifest["automaticReviewReturn"] = True

        self.assertEqual([row["step"] for row in rig.list()["rows"]], ["handoff"])
        self.assertEqual(steps(rig.list(everything=True))["review_return"]["actor"], "none")

    def test_reviewer_at_work_is_the_reviewers_turn(self):
        rig = Rig()
        rig.fixture.sessions.append(dict(REVIEW, returnDelivery={"status": "no_record", "eventId": "crew-return-1"}))
        rows = [(row["step"], row["status"], row["actor"]) for row in rig.list()["rows"]]

        self.assertEqual(rows, [("implementation", "working", "worker"), ("independent_review", "requested", "reviewer")])

    def test_scheduled_run_reports_the_same_rows(self):
        rig = parallel_steps()

        self.assertEqual(rig.run(1)["rows"], rig.list(1)["rows"])


def parallel_steps():
    rig = Rig()
    rig.fixture.sessions[0]["autonomyBound"] = None
    rig.fixture.watches = [WATCH]
    rig.fixture.required = 2
    rig.fixture.threads = [f"thread-{number}" for number in range(20)]
    return rig


def steps(listed):
    return {row["step"]: row for row in listed["rows"]}


class Rig:
    def __init__(self):
        self.fixture = Fixture()
        self.events = []
        self.receipts = []
        self.saves = 0
        self.state = {"parent": "parent", "generation": "g1"}
        self.manifest = {"parent": "parent", "generation": "g1", "observer": "watcher",
                         "tasks": self.fixture.tasks, "historyReconciled": "initial", "resolvedEvents": []}

    def call(self, argv, payload):
        if argv[:3] == ["harnexus", "autonomy", "history"]:
            return self.receipts

        if argv[:3] == ["harnexus", "observer", "event"]:
            self.events.append(payload)
            return {"outcome": "done"}

        return self.fixture(argv, payload)

    def save(self, state):
        self.saves += 1
        self.state = copy.deepcopy(state)

    def run(self, now):
        self.fixture.now = now
        return cycle(self.manifest, copy.deepcopy(self.state), self.call, self.save, now)

    def list(self, now=1, **options):
        self.fixture.now = now
        return overview(self.manifest, self.state, self.call, now, **options)


if __name__ == "__main__":
    unittest.main()
