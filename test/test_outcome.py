"""Outcome commands across separate processes, alongside the real launch state machine."""

import json
import unittest

from harness.rig import with_rig
from test_session import ENV, LAUNCH, answer, launch_fields


A = "a" * 40
B = "b" * 40
OPEN = {
    "grantRef": "owner-scope.md",
    "grantVersion": "first",
    "planRef": "working-plan.md",
    "round": "baseline",
    "candidate": A,
}
FIRST = {"round": "baseline", "candidate": A, "status": "blocked", "evidence": "comparison.md"}
REVISE = {
    "round": "baseline",
    "candidate": A,
    "verdict": "revise",
    "reason": "Record cache condition",
    "nextRound": "candidate",
    "nextCandidate": B,
}
SECOND = {"round": "candidate", "candidate": B, "status": "ready", "evidence": "comparison-v2.md"}
ACCEPT = {"round": "candidate", "candidate": B, "verdict": "accept", "reason": "Same cache condition"}


class OutcomeCommands(unittest.TestCase):
    def test_parent_accepts_only_current_ready_evidence_and_keeps_history(self):
        fields = {
            "name": "outcome-revise",
            **launch_fields([answer("create_thread", {"outcome": "done", "threadId": "worker"})]),
            "env": {**ENV, "CODEX_THREAD_ID": "parent"},
        }

        def run(rig):
            return [
                rig.run([*LAUNCH, "--record-parent"]),
                invoke(rig, "worker", "open", OPEN),
                invoke(rig, "other", "open", OPEN),
                invoke(rig, "parent", "open", OPEN),
                invoke(rig, "parent", "open", {**OPEN, "grantVersion": "unapproved"}),
                invoke(rig, "other", "report", FIRST),
                invoke(rig, "worker", "report", FIRST),
                invoke(rig, "parent", "decide", {k: v for k, v in REVISE.items() if not k.startswith("next")} | {"verdict": "accept"}),
                invoke(rig, "parent", "decide", REVISE),
                invoke(rig, "parent", "decide", REVISE),
                invoke(rig, "worker", "report", FIRST),
                invoke(rig, "worker", "report", {**SECOND, "candidate": A}),
                invoke(rig, "worker", "report", SECOND),
                invoke(rig, "worker", "decide", ACCEPT),
                invoke(rig, "parent", "decide", ACCEPT),
                invoke(rig, "other", "show"),
                invoke(rig, "parent", "show"),
            ]

        seen = with_rig(fields, run)
        steps = seen.result

        self.assertEqual([0, 1, 1, 0, 1, 1, 0, 1, 0, 0, 1, 1, 0, 1, 0, 1, 0], [a["code"] for a in steps])
        self.assertFalse(json.loads(steps[9]["stdout"])["changed"])
        outcome = json.loads(steps[-1]["stdout"])["outcome"]

        self.assertEqual("accept", outcome["closed"])
        self.assertEqual([FIRST, SECOND], [item["result"]["report"] for item in outcome["decisions"]])
        self.assertEqual("not_attempted", outcome["result"]["delivery"])
        self.assertEqual(OPEN, outcome["opened"])
        self.assertEqual(1, len(seen.requests))

    def test_two_concurrent_reports_are_written_once_and_stop_is_not_accept(self):
        fields = {"name": "outcome-concurrent", **launch_fields([answer("create_thread", {"outcome": "done", "threadId": "worker"})]),
                  "env": {**ENV, "CODEX_THREAD_ID": "parent"}}

        def run(rig):
            launch = rig.run([*LAUNCH, "--record-parent"])
            opened = invoke(rig, "parent", "open", OPEN)
            stopped = {**FIRST, "status": "stopped"}
            argv = command(rig, "worker", "report", stopped)
            contenders = [rig.start(argv), rig.start(argv)]
            reports = [contender.wait_for_end() for contender in contenders]
            decision = invoke(rig, "parent", "decide", {
                "round": "baseline", "candidate": A, "verdict": "stop", "reason": "Budget reached",
            })
            return [launch, opened, *reports, decision]

        seen = with_rig(fields, run)

        self.assertEqual([0, 0, 0, 0, 0], [a["code"] for a in seen.result])
        self.assertEqual([False, True], sorted(json.loads(a["stdout"])["changed"] for a in seen.result[2:4]))
        self.assertEqual("stop", json.loads(seen.result[-1]["stdout"])["outcome"]["closed"])
        self.assertEqual(1, len(seen.requests))

    def test_a_legacy_launch_cannot_be_rebound_or_launched_again(self):
        fields = {
            "name": "outcome-legacy",
            **launch_fields([answer("create_thread", {"outcome": "done", "threadId": "worker"})]),
            "env": {**ENV, "CODEX_THREAD_ID": "parent"},
        }

        def run(rig):
            return [
                rig.run(LAUNCH),
                rig.run([*LAUNCH, "--record-parent"]),
                invoke(rig, "parent", "open", OPEN),
                rig.run(LAUNCH),
            ]

        seen = with_rig(fields, run)

        self.assertEqual([0, 1, 1, 0], [a["code"] for a in seen.result])
        self.assertIn("already launched without a recorded parent", seen.result[1]["stderr"])
        self.assertIn("outcome requires a launch with a recorded parent", seen.result[2]["stderr"])
        self.assertEqual("worker", json.loads(seen.result[3]["stdout"])["existing"])
        self.assertEqual(1, len(seen.requests))

    def test_pending_launch_is_not_retried_and_has_no_result(self):
        fields = {"name": "outcome-pending", **launch_fields([answer("create_thread", {"outcome": "unknown", "error": "lost"})]),
                  "env": {**ENV, "CODEX_THREAD_ID": "parent"}}
        seen = with_rig(fields, lambda rig: [rig.run([*LAUNCH, "--record-parent"]), invoke(rig, "parent", "open", OPEN)])

        self.assertEqual([1, 1], [a["code"] for a in seen.result])
        self.assertIn("unresolved send", seen.result[-1]["stderr"])
        self.assertEqual(1, len(seen.requests))
        self.assertTrue(any(path.endswith("/pending.json") for path in seen.files))
        self.assertFalse(any("/outcome/" in path for path in seen.files))


def command(rig, caller, operation, value=None):
    rig.sandbox.env["CODEX_THREAD_ID"] = caller
    argv = ["outcome", "--request", "launch.json", "--operation", operation]

    if value is not None:
        rig.write_work("outcome-input.json", json.dumps(value))
        argv += ["--input", "outcome-input.json"]

    return argv


def invoke(rig, caller, operation, value=None):
    return rig.run(command(rig, caller, operation, value))
