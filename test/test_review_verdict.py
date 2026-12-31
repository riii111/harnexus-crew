import hashlib
import json
import time
import unittest
from pathlib import Path

from harness.rig import with_rig
from harness.wake import GENERATION, Monitor, scenario


class ReviewVerdict(unittest.TestCase):
    def test_only_the_current_request_supplies_the_verdict(self):
        case = scenario()
        case["bridge"].append({"match": {"tool": "autonomy_send"},
                               "answer": {"outcome": "done", "threadId": "r1"}})
        with_rig(case, self.exercise)

    def exercise(self, rig):
        monitor = Monitor(rig)
        monitor.run("init")
        root = Path(monitor.env["XDG_STATE_HOME"])
        ledger = root / "review-metrics/reviews.jsonl"
        ledger.parent.mkdir()
        state, = root.glob("harnexus-crew/review/*/state.json")

        legacy = json.loads(state.read_text())
        legacy.pop("firstRequestedAt")
        legacy["requestedAt"] -= 3600000
        legacy.pop("reviewProtocol")
        state.write_text(json.dumps(legacy))

        def result(verdict, source):
            saved = json.loads(state.read_text())
            candidate = saved["candidate"]
            receipt = {"generation": GENERATION, "caller": "r1", "kind": "event",
                       "eventId": saved["autonomyReturnEventId"], "outcome": "done"}
            monitor.env.update(TEST_HEAD=candidate["head"], TEST_HISTORY=json.dumps([receipt]), TEST_TURN="completed")
            return dict(repo="o/r", manager=candidate["documentRefs"][0], task="TR1", reviewer="r1",
                        base=candidate["base"], head=candidate["head"], source=source, verdict=verdict,
                        at=time.time_ns() // 1000000, body="private findings")

        def check(*records, expected="not_recorded", reason="verdict_missing"):
            ledger.write_text("".join(json.dumps(record) + "\n" for record in records))
            listed = monitor.run("list")
            review, = listed["evidence"][0]["independentReviews"]
            self.assertEqual(review["verdict"], expected, listed)
            self.assertNotIn("private findings", json.dumps(listed))

            if expected == "not_recorded":
                self.assertIsNone(review["source"])
                self.assertIn(reason, [g["reason"] for g in listed["gaps"] if g["scope"] == "independent_review"])

            return review

        first = legacy["requestedAt"]

        def progress():
            listed = monitor.run("list", "--actor", "orchestrator", "--compact")
            return listed["reviewProgress"]["review:TR1:r1"], listed["observedAt"]

        self.assertEqual(progress()[0]["round"], 1)
        changes = result("changes", "first")
        check(changes, expected="changes")
        evidence, = progress()[0]["reviewEvidence"]
        self.assertEqual((evidence["matchesHead"], evidence["verdict"], evidence["source"]),
                         (True, "changes", "first"))
        rig.commit("test: revise candidate", "{{home}}/.codex/worktrees/ab12/repo")
        monitor.env["CODEX_THREAD_ID"] = "w1"
        sent = rig.run(["review", "--request", "review.json", "--autonomy-generation", GENERATION])
        self.assertEqual(sent["code"], 0, sent)
        monitor.env.pop("CODEX_THREAD_ID")
        legacy = json.loads(state.read_text())
        legacy.pop("reviewProtocol")
        state.write_text(json.dumps(legacy))
        current, observed = progress()
        self.assertEqual(current["round"], 2)
        self.assertEqual(current["elapsedSeconds"], int((observed * 1000 - first) / 1000))
        legacy.pop("firstRequestedAt")
        state.write_text(json.dumps(legacy))
        self.assertIsNone(progress()[0]["elapsedSeconds"])
        passed = result("lgtm", "second")
        review = check(changes, passed, expected="lgtm")
        self.assertEqual((review["round"], review["worker"], review["reviewer"], review["source"], review["at"]),
                         (2, "w1", "r1", "second", passed["at"]))
        self.assertEqual(check(changes)["return"], "processed")
        check(changes, dict(passed, at=changes["at"]))
        check(changes, passed, dict(passed, verdict="pending"), reason="ambiguous_verdict")
        check(changes, dict(passed, verdict="pending"), expected="pending")
        check(changes, dict(passed, source="first"), reason="ambiguous_verdict")
        check(changes, dict(passed, verdict="other"), reason="invalid_verdict")

        findings = state.with_name("findings.json")
        findings.write_text("{")

        check(changes, passed, reason="request_unconfirmed")

        findings.unlink()

        for key in ("manager", "task", "repo", "reviewer"):
            check(changes, dict(passed, **{key: "other"}))

        history = monitor.env.pop("TEST_HISTORY")
        check(changes, passed, reason="return_unconfirmed")
        monitor.env["TEST_HISTORY"] = history
        check(changes, dict(passed, base="b" * 40), reason="verdict_version_mismatch")
        monitor.env["TEST_HEAD"] = "c" * 40
        check(changes, passed, reason="version_changed")
        evidence, = progress()[0]["reviewEvidence"]
        self.assertEqual((evidence["currentHead"], evidence["matchesHead"], evidence["verdict"]),
                         ("c" * 40, False, "not_recorded"))
        self.assertFalse(monitor.events.exists())

    def test_structured_verdict_is_shared_and_does_not_need_metrics(self):
        def exercise(rig):
            monitor = Monitor(rig)
            monitor.run("init")
            root = Path(monitor.env["XDG_STATE_HOME"])
            state, = root.glob("harnexus-crew/review/*/state.json")
            saved = json.loads(state.read_text())
            saved["reviewProtocol"] = 1
            state.write_text(json.dumps(saved))
            candidate = saved["candidate"]
            event = saved["autonomyReturnEventId"]
            receipt = {"generation": GENERATION, "caller": "r1", "kind": "event",
                       "eventId": event, "outcome": "done"}
            monitor.env.update(TEST_HEAD=candidate["head"], TEST_HISTORY=json.dumps([receipt]), TEST_TURN="completed")
            returned = {"parentThreadId": "caller", "generation": GENERATION, "eventId": event,
                        "requestEventId": saved["autonomyEventId"], "workerThreadId": "w1",
                        "reviewerThreadId": "r1", "taskId": "TR1", "base": candidate["base"],
                        "head": candidate["head"], "verdict": "lgtm", "findingIds": [],
                        "evidence": "checked", "deliveryOutcome": "done", "at": time.time_ns() // 1000000}
            monitor.env["TEST_VERDICT"] = json.dumps(returned)

            def verdict():
                listed = monitor.run("list")
                review, = listed["evidence"][0]["independentReviews"]
                return review["verdict"]

            self.assertEqual(verdict(), "lgtm")
            monitor.env["TEST_VERDICT"] = json.dumps(dict(returned, findingIds=["B1"]))
            self.assertEqual(verdict(), "not_recorded")
            monitor.env["TEST_VERDICT"] = json.dumps(dict(returned, requestEventId="old-request"))
            self.assertEqual(verdict(), "not_recorded")
            monitor.env["TEST_VERDICT"] = json.dumps(returned)
            monitor.env["TEST_HISTORY"] = "[]"
            self.assertEqual(verdict(), "lgtm")
            calls = root / "calls"

            for path, content in [
                (state, json.dumps(dict(saved, autonomyEventId="another-request"))),
                (state.with_name("pending.json"), json.dumps({"status": "sending"})),
                (state.with_name("findings.json"), json.dumps([{"finding": "B1"}])),
                (state.with_name("findings.json"), "{"),
            ]:
                with self.subTest(path=path.name):
                    calls.write_text("")
                    monitor.env.update(TEST_CALLS=str(calls), TEST_CHANGE=json.dumps([str(path), content]))

                    self.assertEqual(verdict(), "not_recorded")

                    if path == state:
                        state.write_text(json.dumps(saved))
                    else:
                        path.unlink()

            monitor.env.pop("TEST_CHANGE")
            monitor.env["TEST_VERDICT"] = json.dumps(dict(returned, deliveryOutcome="unknown"))
            self.assertEqual(verdict(), "not_recorded")

        with_rig(scenario(), exercise)

    def test_monitor_batches_returns_and_only_lists_submitted_reviews_on_request(self):
        def exercise(rig):
            monitor = Monitor(rig)
            monitor.run("init")
            root = Path(monitor.env["XDG_STATE_HOME"])
            state, = root.glob("harnexus-crew/review/*/state.json")
            saved = json.loads(state.read_text())
            candidate = saved["candidate"]
            calls = root / "calls"
            returns = {}

            for number in range(1, 4):
                reviewer = f"r{number}"
                key = ["caller", GENERATION, "TR1", "w1", number, candidate["base"], candidate["head"]]
                event = "crew-return-" + hashlib.sha256(json.dumps(key, separators=(",", ":")).encode()).hexdigest()
                request = f"request-{number}"
                record = dict(saved, reviewer=reviewer, autonomyReturnRound=number,
                              autonomyReturnEventId=event, autonomyEventId=request)
                path = state if number == 1 else state.parent.parent / reviewer / "state.json"
                path.parent.mkdir(exist_ok=True)
                path.write_text(json.dumps(record))
                returns[event] = dict(parentThreadId="caller", generation=GENERATION, eventId=event,
                                      requestEventId=request, workerThreadId="w1", reviewerThreadId=reviewer,
                                      taskId="TR1", base=candidate["base"], head=candidate["head"],
                                      verdict="lgtm", findingIds=[], evidence="private", deliveryOutcome="done",
                                      at=time.time_ns() // 1000000)

            monitor.env.update(TEST_RETURNS=json.dumps(returns), TEST_HEAD=candidate["head"],
                               TEST_TURN="completed", TEST_CALLS=str(calls))
            listed = monitor.run("list")
            log = calls.read_text().splitlines()

            self.assertEqual(log.count("harnexus autonomy review-status"), 2 * len(returns))
            self.assertEqual(log.count("gh-loupe pr reviews"), 1)
            self.assertEqual([r["verdict"] for r in listed["evidence"][0]["independentReviews"]], ["lgtm"] * 3)
            self.assertNotIn("private", json.dumps(listed))

            calls.write_text("")
            result = monitor.run("run")
            log = calls.read_text().splitlines()

            self.assertNotIn("gh-loupe pr reviews", log)
            self.assertEqual(log.count("gh-loupe pr overview"), 2)
            self.assertEqual(log.count("harnexus autonomy review-status"), len(returns))
            self.assertEqual(len(result["reviews"]), len(returns))

        with_rig(scenario(), exercise)
