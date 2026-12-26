"""Exercise the read-only review-status contract through the native CLI."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from harness.binaries import require_binary


BASE = "a" * 40
HEAD = "b" * 40
PR = "https://github.com/o/r/pull/12"
TASK = "gh:o/r#7"
WORKER = "worker"
REVIEWER = "reviewer"
PROMPT = f"review {WORKER} {BASE}...{HEAD}"


class ReviewStatus(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.state = self.root / "state/harnexus-crew/review/key"
        self.state.mkdir(parents=True)
        self.metrics_enabled = True
        self.metrics = self.root / "state/review-metrics/reviews.jsonl"
        self.metrics.parent.mkdir(parents=True)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        bridge = self.bin / "harnexus"
        bridge.write_text("""#!/usr/bin/env python3
import json, os, sys
if sys.argv[1:] == ["autonomy", "history", "parent"]:
    print(os.environ["TEST_HISTORY"])
elif sys.argv[1:] == ["autonomy", "review-status"]:
    json.load(sys.stdin)
    if os.environ.get("TEST_VERDICT_FAILURE"):
        sys.exit(1)
    if os.environ.get("TEST_CHANGE_STATE"):
        with open(os.environ["TEST_CHANGE_STATE"], "w") as state:
            state.write(os.environ["TEST_CHANGED_RECORD"])
    print(os.environ["TEST_VERDICT"])
else:
    request = json.load(sys.stdin)
    assert sys.argv[1:] == ["call"] and request["tool"] == "read_thread"
    data = json.load(open(os.environ["BRIDGE_RESPONSE"]))
    print(json.dumps({"outcome": "done", "result": {"structuredContent": data}}))
""")
        bridge.chmod(0o755)
        self.bridge_response = self.root / "thread.json"
        self.env = dict(os.environ, HOME=str(self.root), XDG_STATE_HOME=str(self.root / "state"),
                        PATH=str(self.bin) + os.pathsep + os.environ["PATH"],
                        BRIDGE_RESPONSE=str(self.bridge_response))
        self.record = {
            "reviewer": REVIEWER,
            "candidate": {"taskId": "7", "workerChatId": WORKER, "base": BASE, "head": HEAD,
                          "prUrl": None, "documentRefs": ["manager", "https://github.com/o/r/issues/7"]},
            "sent": {"tool": "send_message_to_thread", "prompt": PROMPT,
                     "answer": {"outcome": "done", "result": {
                         "structuredContent": {"threadId": REVIEWER, "turnId": "turn-1"}}}},
        }
        self.thread = {"thread": {"id": REVIEWER}, "page": {"hasMore": False}, "turns": [{
            "id": "turn-1", "startedAt": 10, "status": "completed", "items": [
                {"type": "userMessage", "content": [{"type": "text", "text": PROMPT}]},
                {"type": "agentMessage", "phase": "final_answer", "text": f"LGTM {BASE} {HEAD}"},
            ]}]}
        self.metric = {"repo": "o/r", "manager": "manager", "task": "7", "reviewer": REVIEWER,
                       "base": BASE, "head": HEAD, "at": 12000, "source": "Codex /root/review",
                       "verdict": "lgtm"}

    def query(self, records=None, pr=PR, task=TASK, option="--task"):
        (self.state / "state.json").write_text(json.dumps(self.record))
        self.bridge_response.write_text(json.dumps(self.thread))

        if self.metrics_enabled:
            self.metrics.write_text("".join(json.dumps(m) + "\n" for m in (records or [self.metric])))
        else:
            self.metrics.unlink(missing_ok=True)

        args = [require_binary("HARNEXUS_CREW_NATIVE"), "review-status", option, task,
                "--worker", WORKER, "--head", HEAD]

        if pr is not None:
            args += ["--pr", pr]

        result = subprocess.run(args, env=self.env, capture_output=True, text=True, check=True)
        return json.loads(result.stdout)

    def test_confirmed_review_and_latest_metric(self):
        result = self.query()

        self.assertEqual(result, {"status": "answered", "verdict": "lgtm", "reviewer": REVIEWER,
                                  "base": BASE, "head": HEAD, "worker": WORKER, "task": TASK, "pr": PR})

        for latest, expected in [
            (dict(self.metric, at=13000, verdict="changes"), "changes"),
            (dict(self.metric, at=13000, reviewer="other", verdict="changes"), "unknown"),
            (dict(self.metric, at=13000), "lgtm"),
            (dict(self.metric), "unknown"),
        ]:
            with self.subTest(latest=latest):
                self.assertEqual(self.query([self.metric, latest])["verdict"], expected)

    def test_repeated_head_needs_a_verdict_after_this_request(self):
        turn = self.thread["turns"][0]
        turn["items"][1]["text"] = f"Changes requested {BASE} {HEAD}"
        turn["startedAt"] = 13

        self.assertEqual(self.query()["verdict"], "unknown")
        self.assertEqual(self.query([dict(self.metric, at=13001)])["verdict"], "unknown")

        del turn["startedAt"]

        self.assertEqual(self.query()["verdict"], "unknown")

        self.record["requestedAt"] = 13000

        self.assertEqual(self.query()["verdict"], "unknown")
        self.assertEqual(self.query([dict(self.metric, at=13001, verdict="changes")])["verdict"], "changes")

    def test_delivery_version_and_findings_are_required(self):
        self.record["sent"]["answer"]["result"]["structuredContent"]["turnId"] = "other"

        self.assertEqual(self.query()["status"], "unknown")

        self.record["sent"]["answer"]["result"]["structuredContent"]["turnId"] = "turn-1"
        self.thread["turns"][0]["status"] = "inProgress"

        self.assertEqual(self.query()["status"], "waiting")

        self.thread["turns"][0]["status"] = "completed"
        finding = {"taskId": "7", "worker": WORKER, "reviewer": REVIEWER, "finding": "B1",
                   "at": "2026-12-22T00:00:00.000Z", "decision": "accepted", "resolution": "unresolved"}
        (self.state / "findings.json").write_text(json.dumps([finding]))

        self.assertEqual(self.query()["verdict"], "changes")

        (self.state / "findings.json").write_text(json.dumps([finding, dict(finding, resolution="resolved")]))

        self.assertEqual(self.query()["verdict"], "unknown")

    def prepare_structured_review(self, *, history_available=False):
        self.metrics_enabled = False
        self.thread["turns"][0]["items"][1]["text"] = "返却済み"

        parent, generation, task, project = "parent", "generation", "7", "project"
        round_number = 2
        key = json.dumps([parent, generation, task, WORKER, round_number, BASE, HEAD], separators=(",", ":"))
        event = "crew-return-" + hashlib.sha256(key.encode()).hexdigest()
        request_event = "request-2"
        self.record.update(parentThreadId=parent, autonomyGeneration=generation,
                           autonomyReturnEventId=event, autonomyReturnRound=round_number,
                           autonomyEventId=request_event, autonomyBound=True, reviewProtocol=1)
        self.record["candidate"]["projectId"] = project

        launch_key = hashlib.sha256(f"{project}\n{task}".encode()).hexdigest()[:16]
        launch = self.root / "state/harnexus-crew/launch" / launch_key
        launch.mkdir(parents=True)
        (launch / "state.json").write_text(json.dumps({"threadId": WORKER, "parentThreadId": parent,
                                                       "autonomyGeneration": generation}))

        self.env["TEST_HISTORY"] = json.dumps([
            {"generation": generation, "eventId": request_event, "caller": WORKER,
             "kind": "continue", "outcome": "done"},
            {"generation": generation, "eventId": event, "caller": REVIEWER,
             "kind": "event", "outcome": "done"},
        ])

        returned = {"parentThreadId": parent, "generation": generation, "eventId": event,
                    "requestEventId": request_event, "workerThreadId": WORKER,
                    "reviewerThreadId": REVIEWER, "taskId": task, "base": BASE, "head": HEAD,
                    "verdict": "lgtm", "findingIds": [], "evidence": "checked", "deliveryOutcome": "done", "at": 12000}
        self.env["TEST_VERDICT"] = json.dumps(returned)

        if not history_available:
            self.thread = {"error": "history unavailable"}

        return returned

    def test_structured_review_without_metrics_or_turn_history(self):
        self.prepare_structured_review(history_available=True)

        self.assertEqual(self.query(pr=None)["verdict"], "lgtm")
        self.assertEqual(self.query(pr=None, task="7", option="--task-id")["verdict"], "lgtm")

        # Real continuations may have no userMessage, or no accessible turn history.
        self.thread["turns"][0]["items"] = [{"type": "functionCallOutput", "output": "sent"}]

        self.assertEqual(self.query(pr=None)["verdict"], "lgtm")

        self.thread = {"error": "history unavailable"}

        self.assertEqual(self.query(pr=None)["verdict"], "lgtm")

    def test_structured_review_requires_supported_protocol_and_matching_reviewer(self):
        self.prepare_structured_review()
        self.record["reviewProtocol"] = 2

        unsupported = self.query(pr=None)

        self.assertEqual((unsupported["status"], unsupported["verdict"]), ("unknown", "unknown"))

        self.record["reviewProtocol"] = 1
        self.record["sent"]["tool"] = "create_thread"

        self.assertEqual(self.query(pr=None)["verdict"], "lgtm")

        self.record["sent"]["tool"] = "send_message_to_thread"
        self.record["sent"]["answer"]["result"]["structuredContent"]["threadId"] = "other"

        self.assertEqual(self.query(pr=None)["verdict"], "unknown")

    def test_structured_verdict_failures(self):
        returned = self.prepare_structured_review()

        for failure, verdict, reason in [
            ("1", returned, "verdict_unavailable"),
            ("", dict(returned, verdict="not_recorded"), "verdict_missing"),
        ]:
            with self.subTest(reason=reason):
                self.env["TEST_VERDICT_FAILURE"] = failure
                self.env["TEST_VERDICT"] = json.dumps(verdict)

                result = self.query(pr=None)

                self.assertEqual((result["status"], result["verdict"], result["reason"]),
                                 ("unknown", "unknown", reason))

    def test_same_head_repeat_invalidates_previous_return(self):
        returned = self.prepare_structured_review()
        self.env["TEST_CHANGE_STATE"] = str(self.state / "state.json")
        self.env["TEST_CHANGED_RECORD"] = json.dumps(dict(self.record, autonomyEventId="new-request"))

        self.assertEqual(self.query(pr=None)["verdict"], "unknown")

        del self.env["TEST_CHANGE_STATE"]
        del self.env["TEST_CHANGED_RECORD"]
        (self.state / "pending.json").write_text(json.dumps({"candidate": self.record["candidate"]}))

        self.assertEqual(self.query(pr=None)["verdict"], "unknown")

        (self.state / "pending.json").unlink()
        self.env["TEST_VERDICT"] = json.dumps(dict(returned, requestEventId="request-1"))

        self.assertEqual(self.query(pr=None)["verdict"], "unknown")

    def test_findings_must_be_resolved_for_this_return(self):
        returned = self.prepare_structured_review()
        self.env["TEST_VERDICT"] = json.dumps(dict(returned, findingIds=["B1"]))

        missing = self.query(pr=None)

        self.assertEqual((missing["verdict"], missing["reason"]), ("unknown", "finding_record_missing"))

        old_finding = {"taskId": "7", "worker": WORKER, "reviewer": REVIEWER, "finding": "B1",
                       "base": BASE, "head": HEAD, "reviewEventId": "old-return", "decision": "accepted",
                       "resolution": "resolved", "at": "2026-12-22T00:00:00.000Z"}
        current = dict(old_finding, reviewEventId=returned["eventId"])
        findings = self.state / "findings.json"

        for records, expected in [
            ([old_finding], "unknown"),
            ([old_finding, current], "lgtm"),
            ([old_finding, dict(current, resolution="unresolved")], "changes"),
        ]:
            with self.subTest(verdict=expected):
                findings.write_text(json.dumps(records))

                self.assertEqual(self.query(pr=None)["verdict"], expected)

        self.env["TEST_HISTORY"] = "[]"
        self.env["TEST_VERDICT"] = json.dumps(returned)
        findings.write_text(json.dumps([old_finding, current]))

        self.assertEqual(self.query(pr=None)["verdict"], "lgtm")

        self.env["TEST_VERDICT"] = json.dumps(dict(returned, deliveryOutcome="pending"))

        pending = self.query(pr=None)

        self.assertEqual((pending["verdict"], pending["reason"]), ("unknown", "return_unconfirmed"))

    def test_exact_task_id_is_distinct_from_task_keys_and_requires_one_match(self):
        self.assertEqual(self.query(task="gh:o/r#7", option="--task-id")["verdict"], "unknown")
        self.assertEqual(self.query()["verdict"], "lgtm")

        self.record["candidate"]["taskId"] = "AU-S2"
        self.metric["task"] = "AU-S2"

        self.assertEqual(self.query(task="AU-S2", option="--task-id")["verdict"], "lgtm")
        self.assertEqual(self.query(task="AU-S3", option="--task-id")["verdict"], "unknown")

        self.record["candidate"]["workerChatId"] = "other-worker"

        self.assertEqual(self.query(task="AU-S2", option="--task-id")["verdict"], "unknown")

        self.record["candidate"]["workerChatId"] = WORKER
        self.record["candidate"]["taskId"] = "manual:ops"
        self.metric["task"] = "manual:ops"

        self.assertEqual(self.query(task="manual:ops", option="--task-id")["verdict"], "lgtm")
        self.assertEqual(self.query(task="manual:ops")["verdict"], "unknown")

        self.record["candidate"]["taskId"] = "AU-S2"
        self.metric["task"] = "AU-S2"
        duplicate = self.state.parent / "other"
        duplicate.mkdir()
        (duplicate / "state.json").write_text(json.dumps(self.record))

        self.assertEqual(self.query(task="AU-S2", option="--task-id")["verdict"], "unknown")

        args = [require_binary("HARNEXUS_CREW_NATIVE"), "review-status", "--task", TASK,
                "--task-id", "AU-S2", "--worker", WORKER, "--head", HEAD]
        result = subprocess.run(args, env=self.env, capture_output=True, text=True)

        self.assertNotEqual(result.returncode, 0)

    def test_pending_only_and_pr_mismatch(self):
        (self.state / "state.json").unlink(missing_ok=True)
        (self.state / "pending.json").write_text(json.dumps({"candidate": self.record["candidate"], "status": "refused"}))
        self.bridge_response.write_text(json.dumps(self.thread))

        args = [require_binary("HARNEXUS_CREW_NATIVE"), "review-status", "--task", TASK,
                "--worker", WORKER, "--head", HEAD, "--pr", PR]
        result = subprocess.run(args, env=self.env, capture_output=True, text=True, check=True)

        self.assertEqual(json.loads(result.stdout)["status"], "failed")

        (self.state / "pending.json").unlink()
        self.record["candidate"]["prUrl"] = "https://github.com/o/r/pull/13"

        self.assertEqual(self.query()["status"], "unknown")


if __name__ == "__main__":
    unittest.main()
