import copy
import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_board import board
from scripts.wake_delivery import finding_text
from scripts.autonomy_wake import cycle, overview
from scripts.wake_observe import ObservationError, TOPICS
from harness.wake import Fixture

PR = "https://github.com/a/b/pull/1"
WATCH = {"worker": "worker", "pr": PR, "status": "watching", "reason": None, "pending": 0, "followUp": 0, "handingOver": False, "checkedAt": "1970-01-01T00:00:01Z"}
REVIEW = {"kind": "review", "taskId": "task", "threadId": "reviewer", "workerThreadId": "worker", "base": "base", "head": "head", "pending": None, "autonomyBound": True}


class TurnOverviewTest(unittest.TestCase):
    def test_three_steps_of_one_task_are_three_rows_counted_by_what_is_still_open(self):
        rig = Rig()
        rig.fixture.sessions[0]["autonomyBound"] = None
        rig.fixture.watches = [WATCH]
        rig.fixture.required = 2
        rig.fixture.threads = [f"thread-{number}" for number in range(20)]
        listed = rig.list()

        self.assertEqual(summary(listed), [
            ("handoff", "unconfirmed", 1, "orchestrator"),
            ("review_threads", "unresolved", 20, "unknown"),
            ("ci", "pending", 2, "ci"),
        ])
        self.assertEqual(listed["tasks"], {"task": "working"})
        self.assertEqual(summary(rig.list(actor="orchestrator")), [("handoff", "unconfirmed", 1, "orchestrator")])
        self.assertEqual(rig.run(1)["rows"], listed["rows"])
        self.assertEqual(summary(rig.list()), summary(listed))
        rig.fixture.threads.pop()

        self.assertEqual(summary(rig.list()), [
            ("handoff", "unconfirmed", 1, "orchestrator"),
            ("review_threads", "unresolved", 19, "unknown"),
            ("ci", "pending", 2, "ci"),
        ])

    def test_one_row_keeps_each_reason_apart(self):
        rig = Rig()
        rig.fixture.sessions[0].update(pending="unknown", autonomyBound=None)
        row = rig.list()["rows"][0]

        self.assertEqual((row["step"], row["status"], row["count"]), ("handoff", "mixed", 2))
        self.assertEqual(sorted((part["status"], part["reason"], part["count"]) for part in row["breakdown"]),
                         [("pending", "crew_pending", 1), ("unconfirmed", "binding_unconfirmed", 1)])

    def test_ci_rows_tell_waiting_on_ci_from_the_workers_and_the_orchestrators_turn(self):
        cases = [
            (3, 1, [("ci", "failed", 1, "worker"), ("ci", "pending", 2, "ci")]),
            (0, 0, [("ci", "required_unknown", None, "orchestrator")]),
        ]

        for required, failed, rows in cases:
            with self.subTest(required=required):
                rig = Rig()
                rig.fixture.watches = [WATCH]
                rig.fixture.required = required
                rig.fixture.failed_checks = failed

                self.assertEqual(sorted(summary(rig.list())[1:], key=str), sorted(rows, key=str))

    def test_review_version_follows_the_requested_pr(self):
        other = PR[:-1] + "2"
        for url, unavailable, expected in [(PR, None, False), (PR, other, False), (PR, PR, None),
                                           (None, None, True), (None, other, None)]:
            with self.subTest(url=url, unavailable=unavailable):
                rig = Rig()
                rig.fixture.watches = [WATCH, dict(WATCH, pr=other)]
                condition = dict(id="check", when="before_merge", owner="worker", trigger="now", done="verified")
                rig.fixture.sessions.append(dict(REVIEW, head="old", prUrl=url, impact=dict(conditions=[condition])))
                read = rig.call

                def observe(args, payload):
                    if args[:3] == ["gh-loupe", "pr", "overview"] and args[3] == unavailable:
                        raise ObservationError("unavailable")

                    result = read(args, payload)

                    if args[:4] == ["gh-loupe", "pr", "overview", other]:
                        result["data"]["pullRequest"]["headRefOid"] = "old"

                    return result

                rig.call = observe
                listed = rig.list()
                self.assertIs(of_step(listed, "merge_condition")["current"], expected)
                gaps = [gap for gap in listed["gaps"] if gap["scope"] == "independent_review"]

                if url:
                    self.assertIs(listed["evidence"][0]["independentReviews"][0]["matchesHead"], expected)
                    self.assertEqual(listed["evidence"][1]["independentReviews"], [])
                    self.assertEqual([(gap["pr"], gap["reason"]) for gap in gaps],
                                     [(PR, "version_unknown" if expected is None else "version_changed")])
                else:
                    self.assertEqual(gaps, [])

    def test_review_of_another_head_is_not_taken_as_a_review_of_the_present_head(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.sessions.append(dict(REVIEW, head="old-head", returnDelivery={"status": "processed", "eventId": "crew-return-1"}))
        rig.fixture.progress_status["reviewer"] = "completed"
        rig.manifest["automaticReviewReturn"] = True
        listed = rig.list()

        self.assertIn({"scope": "independent_review", "reason": "version_changed", "task": "task", "reviewed": "old-head", "current": ["head"]}, listed["gaps"])
        self.assertEqual(listed["coverage"], "incomplete")

    def test_approval_is_evidence_for_the_present_head_only(self):
        def review(author, state, commit="head"):
            return {"author": author, "state": state, "commitOid": commit, "submittedAt": "2026-01-01T00:00:00Z"}

        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.required_passed = 1
        rig.fixture.progress_status["worker"] = "completed"
        rig.fixture.reviews = [review("early", "APPROVED", "old-head"), review("present", "APPROVED"),
                               review("present", "COMMENTED"), review("withdrawn", "DISMISSED"),
                               review("unplaced", "APPROVED", None)]
        listed = rig.list(everything=True)
        entry, = listed["evidence"]

        self.assertEqual([(item["author"], item["status"], item["commit"]) for item in entry["reviews"]],
                         [("early", "approved_outdated", "old-head"), ("present", "approved_current", "head"),
                          ("withdrawn", "dismissed", "head"), ("unplaced", "approved_commit_unknown", None)])
        self.assertEqual([(gap["reason"], gap["author"], gap["current"]) for gap in listed["gaps"] if gap["scope"] == "pr_review"],
                         [("approved_outdated", "early", "head"), ("dismissed", "withdrawn", "head"),
                          ("approved_commit_unknown", "unplaced", "head")])
        self.assertEqual(listed["coverage"], "incomplete")
        self.assertEqual(summary(listed), [("ci", "passed", 1, "none")])

    def test_a_confirmed_return_is_shown_apart_from_the_verdict_and_from_what_could_not_be_read(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.required_passed = 1
        rig.fixture.reviews = None
        rig.fixture.progress_status.update(worker="completed", reviewer="completed")
        rig.manifest["automaticReviewReturn"] = True
        rig.fixture.sessions.append(dict(REVIEW, round=2, prUrl=PR, documentRefs=["/missing/impact.md", "https://example.com/task"],
                                         returnDelivery={"status": "processed", "eventId": "crew-return-1"}))
        listed = rig.list(everything=True)
        entry, = listed["evidence"]

        self.assertEqual((entry["head"], entry["checks"]["passed"], entry["unavailable"]), ("head", 1, ["reviews"]))
        self.assertEqual(entry["independentReviews"], [{
            "session": "review:task:reviewer", "round": 2, "base": "base", "head": "head", "matchesHead": True,
            "return": "processed", "returnConfirmed": True, "verdict": "not_recorded",
            "documentRefs": ["/missing/impact.md", "https://example.com/task"], "unreadableDocuments": ["/missing/impact.md"],
            "impact": {"topics": {name: {"status": "not_recorded"} for name in TOPICS}, "conditions": []}}])
        self.assertEqual([(gap["scope"], gap["reason"]) for gap in listed["gaps"] if gap["scope"] != "stall"],
                         [("pr_review", "unavailable"), ("impact", "not_recorded_for_head"), ("review_material", "unreadable")])
        self.assertIn(("ci", "passed", 1, "none"), summary(listed))
        rig.fixture.pr_fails = True
        entry, = rig.list()["evidence"]

        self.assertEqual((entry["unavailable"], entry.get("head"), entry["independentReviews"][0]["matchesHead"]), (["pr"], None, None))

    def test_findings_fill_a_topic_only_for_the_head_they_were_written_for(self):
        rig = Rig()
        rig.fixture.watches = [WATCH]
        rig.fixture.sessions.append(dict(REVIEW, impact={"topics": {
            "rollout": {"applies": False, "basis": "no deploy starts on merge"},
            "spillover": {"applies": True, "basis": "the shared check runs on every PR", "refs": ["docs/ci.md"]}}}))
        listed = rig.list()
        topics = listed["evidence"][0]["independentReviews"][0]["impact"]["topics"]

        self.assertEqual({name: topic["status"] for name, topic in topics.items()},
                         {"protection": "not_recorded", "rollout": "not_applicable", "spillover": "applies", "prerequisite": "not_recorded"})
        self.assertEqual(topics["rollout"]["basis"], "no deploy starts on merge")
        self.assertEqual([gap["topics"] for gap in listed["gaps"] if gap["scope"] == "impact"], [["prerequisite", "protection"]])
        rig.fixture.sessions[1]["head"] = "old-head"
        listed = rig.list()

        self.assertEqual(listed["evidence"][0]["independentReviews"][0]["matchesHead"], False)
        self.assertEqual([gap["topics"] for gap in listed["gaps"] if gap["scope"] == "impact"], [sorted(TOPICS)])

    def test_what_is_left_after_the_merge_stays_listed_until_it_is_accepted(self):
        other = "https://github.com/a/b/pull/2"
        rig = Rig()
        rig.fixture.watches = [dict(WATCH, status="ended")]
        rig.fixture.pr_state = "MERGED"
        rig.fixture.required_passed = 1
        rig.fixture.progress_status.update(worker="completed", reviewer="completed")
        rig.fixture.sessions.append(dict(REVIEW, impact={"conditions": [
            {"id": "data", "when": "before_merge", "owner": "owner", "trigger": "the data refresh is scheduled",
             "done": "the owner accepts the gap until then", "refs": [other, "https://github.com/x/y/pull/3"]},
            {"id": "screen", "when": "after_merge", "owner": "worker", "trigger": "next data refresh",
             "done": "the screen shows the expected values"}]}))
        conditions = lambda listed: [(row["step"], row["status"], row["actor"], row["breakdown"][0]["refs"][0]["condition"])
                                     for row in listed["rows"] if row["step"] in {"merge_condition", "follow_up"}]
        listed = rig.list()
        waiting = [("merge_condition", "open", "owner", "data"), ("follow_up", "open", "worker", "screen")]

        self.assertEqual(conditions(listed), waiting)
        ref = of_step(listed, "merge_condition")

        self.assertEqual((ref["trigger"], ref["recordedFor"], ref["current"]), ("the data refresh is scheduled", "head", True))
        self.assertEqual([(seen["pr"], seen.get("state"), seen.get("unavailable")) for seen in ref["observed"]],
                         [(other, "MERGED", None), ("https://github.com/x/y/pull/3", None, "outside_repositories")])
        self.assertEqual(conditions(rig.list(actor="worker")), waiting[1:])
        rig.fixture.tasks["task"]["acknowledged"] = True
        closed = rig.list()

        self.assertEqual((closed["tasks"], conditions(closed)), ({"task": "finished"}, waiting))
        self.assertEqual(of_step(closed, "follow_up")["current"], None)
        self.assertEqual(rig.run(1)["findings"], [])
        rig.fixture.tasks["task"]["acceptedConditions"] = ["data", "screen"]

        self.assertEqual(conditions(rig.list()), [])

    def test_merged_pr_waits_for_the_orchestrator_until_the_report_is_accepted(self):
        rig = Rig()
        rig.fixture.watches = [dict(WATCH, status="ended")]
        rig.fixture.pr_state = "MERGED"
        rig.fixture.required_passed = 1
        rig.fixture.progress_status["worker"] = "completed"
        listed = rig.list()

        self.assertEqual(summary(listed), [("completion", "report_unconfirmed", 1, "orchestrator")])
        self.assertEqual(listed["tasks"], {"task": "waiting"})
        rig.fixture.tasks["task"]["acknowledged"] = True

        self.assertEqual(rig.list()["rows"], [])
        self.assertEqual(summary(rig.list(everything=True)), [("completion", "accepted", 1, "none")])

    def test_unreadable_sources_are_named_as_unread_ranges(self):
        rig = Rig()
        rig.receipts = "unreadable"
        del rig.manifest["observer"]
        listed = rig.list()

        self.assertEqual(listed["gaps"], [{"scope": "targets", "reason": "collection_unavailable"}, {"scope": "history", "reason": "unavailable"}])
        self.assertEqual({(row["task"], row["status"], row["actor"]) for row in listed["rows"]}, {(None, "unobservable", "orchestrator")})
        self.assertEqual(listed["tasks"], {"task": "unknown"})

    def test_stall_is_told_only_from_an_earlier_scheduled_run(self):
        rig = Rig()

        self.assertEqual(rig.list()["gaps"], [{"scope": "stall", "reason": "first_observation"}])
        rig.run(0)
        listed = rig.list(3600)

        self.assertEqual(listed["gaps"], [])
        self.assertEqual(summary(listed), [("implementation", "stalled", 1, "orchestrator"), ("implementation", "working", 1, "worker")])

    def test_missing_scope_is_local_and_does_not_select_a_worker(self):
        for reason in ("prs_unconfirmed", "task_unregistered", "worker_mismatch", "task_ambiguous", "session_missing"):
            with self.subTest(reason=reason):
                rig = Rig()
                fixture = rig.fixture
                fixture.watches = [WATCH, dict(WATCH, worker="other", pr=PR[:-1] + "2")]
                fixture.failed_checks = 1
                other = dict(fixture.sessions[0], threadId="other", taskId="B")

                if reason != "session_missing":
                    fixture.sessions.append(other)

                if reason != "task_unregistered":
                    fixture.tasks["B"] = dict(fixture.tasks["task"], worker="other", prsKnown=reason != "prs_unconfirmed")

                if reason == "worker_mismatch":
                    fixture.sessions.append(dict(REVIEW, taskId="B"))

                if reason == "task_ambiguous":
                    fixture.sessions.append(dict(other, threadId="another"))

                listed = rig.list()
                self.assertEqual(listed["tasks"], {"task": "working", "B": "unknown"})
                self.assertIn({"scope": "targets", "task": "B", "reason": reason}, listed["gaps"])
                self.assertEqual([entry["pr"] for entry in listed["evidence"]], [PR])
                self.assertEqual([row["status"] for row in listed["rows"] if row["task"] == "B"], ["unobservable"])
                result = rig.run(1)
                self.assertEqual(result["coverage"], "incomplete")
                self.assertIn((f"pr:task:{PR}", f"ci_failed:{PR}:head"), result["findings"])
                self.assertIn(("scope:B", reason), result["findings"])
                self.assertEqual({entry["childThreadId"] for entry in fixture.progress_inputs}, {"worker"})

    def test_colon_task_and_prefix_keep_distinct_sessions_and_prs(self):
        rig = Rig()
        fixture = rig.fixture
        fixture.tasks["team"] = fixture.tasks.pop("task")
        fixture.sessions[0]["taskId"] = "team"
        fixture.tasks["team:42"] = dict(fixture.tasks["team"], worker="other")
        fixture.sessions.extend([dict(fixture.sessions[0], taskId="team:42", threadId="other"),
                                 dict(REVIEW, taskId="team:42", workerThreadId="other")])
        fixture.progress_status.update(worker="failed", other="failed", reviewer="failed")
        fixture.watches = [dict(WATCH, worker="other")]
        fixture.failed_checks = 1
        listed = rig.list()

        self.assertEqual([(row["task"], row["step"]) for row in listed["rows"]],
                         [("team", "implementation"), ("team:42", "implementation"),
                          ("team:42", "independent_review"), ("team:42", "ci")])
        self.assertEqual({finding_text(*item) for item in rig.run(1)["findings"]}, {
            "turnが失敗しました: team（ワーカー: worker）",
            "turnが失敗しました: team:42（ワーカー: other）",
            "turnが失敗しました: team:42（レビュアー: reviewer）",
            f"必須CIが失敗しました（対象版: head）: team:42（PR: {PR}）",
        })

    def test_carried_identity_survives_missing_manifest_and_unreadable_crew(self):
        for prior_gap in (False, True):
            with self.subTest(prior_gap=prior_gap):
                rig = Rig()
                fixture = rig.fixture
                fixture.tasks["team"] = fixture.tasks.pop("task")
                fixture.sessions[0]["taskId"] = "team"
                fixture.tasks["team:42"] = dict(fixture.tasks["team"], worker="other")
                fixture.sessions.extend([dict(fixture.sessions[0], taskId="team:42", threadId="other"),
                                         dict(REVIEW, taskId="team:42", workerThreadId="other")])
                fixture.progress_status.update(other="failed", reviewer="failed")
                fixture.watches = [dict(WATCH, worker="other")]
                fixture.failed_checks = 1
                rig.run(1)
                del fixture.tasks["team:42"]

                if prior_gap:
                    rig.run(2)

                read = rig.call

                def offline(args, payload):
                    if args[:2] == ["harnexus-crew", "state"]:
                        raise ObservationError("offline")

                    return read(args, payload)

                rig.call = offline
                for result in (rig.list(3), rig.run(3)):
                    failures = [(row["task"], part["refs"]) for row in result["rows"]
                                for part in row["breakdown"] if part["carried"] and part["status"] == "failed"]

                    self.assertEqual(failures, [
                        ("team:42", [{"session": "launch:team:42:other"}]),
                        ("team:42", [{"session": "review:team:42:reviewer"}]),
                        ("team:42", [{"pr": PR, "head": "head"}]),
                    ])

    def test_carried_findings_keep_their_references_until_recovery(self):
        cases = [
            ("review_threads", "unresolved", {"threads": ["a", "b"]}, 2),
            ("conflict", "conflicting", {"merge_state": "DIRTY"}, 1),
            ("ci", "failed", {"failed_checks": 1}, 1),
        ]

        for step, status, inputs, count in cases:
            for loss in ("pr_fails", "head_changes", "targets"):
                with self.subTest(step=step, loss=loss):
                    rig = Rig()
                    rig.fixture.watches = [WATCH]
                    vars(rig.fixture).update(inputs)
                    initial = next(row for row in rig.run(1)["rows"] if row["step"] == step)
                    part, = initial["breakdown"]
                    self.assertEqual((part["status"], part["carried"], part["count"]), (status, False, count))

                    if loss == "targets":
                        rig.fixture.tasks["task"]["prsKnown"] = False
                    else:
                        setattr(rig.fixture, loss, True)

                    for observe in (rig.list, rig.run):
                        rig.fixture.pr_reads = 0
                        row = next(row for row in observe(2)["rows"] if row["step"] == step)
                        self.assertIsNone(row["count"])
                        self.assertEqual(row["breakdown"], [dict(part, carried=True, count=None)])

                    rig.fixture = Fixture()
                    rig.fixture.watches = [WATCH]
                    rig.manifest["tasks"] = rig.fixture.tasks
                    self.assertNotIn(status, [row["status"] for row in rig.run(3)["rows"]])

    def test_carried_threads_make_only_the_total_and_their_own_count_unknown(self):
        other = "https://github.com/a/b/pull/2"
        current = [(f"pr:task:{PR}", f"review_unresolved:{PR}:a")]
        carried = [(f"pr:task:{other}", f"review_unresolved:{other}:b")]
        row, = board({"task": {}}, {}, current, carried)["rows"]

        self.assertIsNone(row["count"])
        self.assertEqual({part["carried"]: part["count"] for part in row["breakdown"]}, {False: 1, True: None})

    def test_review_moves_from_the_reviewer_to_the_orchestrator_until_its_return_is_confirmed(self):
        rig = Rig()
        rig.manifest["automaticReviewReturn"] = True
        rig.fixture.sessions[0]["autonomyBound"] = None
        rig.fixture.sessions.append(dict(REVIEW, returnDelivery={"status": "no_record", "eventId": "crew-return-1"}))
        handoff = ("handoff", "unconfirmed", 1, "orchestrator")

        self.assertEqual(summary(rig.list()), [handoff, ("independent_review", "requested", 1, "reviewer")])
        rig.fixture.progress_status["reviewer"] = "completed"

        self.assertEqual(summary(rig.list()), [handoff, ("review_return", "unconfirmed", 1, "orchestrator")])
        rig.fixture.sessions[1]["returnDelivery"] = {"status": "processed", "eventId": "crew-return-1"}

        self.assertEqual(summary(rig.list()), [handoff])
        self.assertEqual(summary(rig.list(everything=True)), [handoff, ("review_return", "processed", 1, "none")])


def of_step(listed, step):
    return next(row for row in listed["rows"] if row["step"] == step)["breakdown"][0]["refs"][0]


def summary(listed):
    return [(row["step"], row["status"], row["count"], row["actor"]) for row in listed["rows"]]


class Rig:
    def __init__(self):
        self.fixture = Fixture()
        self.receipts = []
        self.state = {"parent": "parent", "generation": "g1"}
        self.manifest = {"parent": "parent", "generation": "g1", "observer": "watcher",
                         "tasks": self.fixture.tasks, "historyReconciled": "initial", "resolvedEvents": []}

    def call(self, argv, payload):
        if argv[:3] == ["harnexus", "autonomy", "history"]:
            return self.receipts

        if argv[:3] == ["harnexus", "observer", "event"]:
            return {"outcome": "done"}

        return self.fixture(argv, payload)

    def save(self, state):
        self.state = copy.deepcopy(state)

    def run(self, now):
        self.fixture.now = now
        return cycle(self.manifest, copy.deepcopy(self.state), self.call, self.save, now)

    def list(self, now=1, **options):
        self.fixture.now = now
        return overview(self.manifest, self.state, self.call, now, **options)


if __name__ == "__main__":
    unittest.main()
