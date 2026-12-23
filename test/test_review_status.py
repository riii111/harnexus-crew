"""Exercise the read-only review-status contract through the native CLI."""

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
        self.metrics = self.root / "state/review-metrics/reviews.jsonl"
        self.metrics.parent.mkdir(parents=True)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        bridge = self.bin / "harnexus"
        bridge.write_text("""#!/usr/bin/env python3
import json, os, sys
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

    def query(self, records=None, pr=PR):
        (self.state / "state.json").write_text(json.dumps(self.record))
        self.bridge_response.write_text(json.dumps(self.thread))
        self.metrics.write_text("".join(json.dumps(m) + "\n" for m in (records or [self.metric])))
        args = [require_binary("HARNEXUS_CREW_NATIVE"), "review-status", "--task", TASK,
                "--worker", WORKER, "--head", HEAD]

        if pr is not None:
            args += ["--pr", pr]

        result = subprocess.run(args, env=self.env, capture_output=True, text=True, check=True)
        return json.loads(result.stdout)

    def test_confirmed_review_and_latest_metric(self):
        result = self.query()

        self.assertEqual(result, {"status": "answered", "verdict": "lgtm", "reviewer": REVIEWER,
                                  "base": BASE, "head": HEAD, "worker": WORKER, "task": TASK, "pr": PR})
        self.assertEqual(self.query([self.metric, dict(self.metric, at=13000, verdict="changes")])["verdict"], "changes")
        self.assertEqual(self.query([self.metric, dict(self.metric, at=13000, reviewer="other", verdict="changes")])["verdict"], "unknown")
        self.assertEqual(self.query([self.metric, dict(self.metric, at=13000)])["verdict"], "lgtm")
        self.assertEqual(self.query([self.metric, dict(self.metric)])["verdict"], "unknown")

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
