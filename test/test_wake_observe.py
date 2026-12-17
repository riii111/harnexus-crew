import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_observe import ObservationError, collect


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
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "checkedAt": "1970-01-01T00:00:01Z"}]
        run.failed_checks = 1
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)
        self.assertEqual(observed["pr:task:https://github.com/a/b/pull/1"]["issues"], ["ci_failed:https://github.com/a/b/pull/1:head"])

    def test_pr_read_failure_is_not_an_empty_result(self):
        run = Fixture()
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "checkedAt": "1970-01-01T00:00:01Z"}]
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
        run.watches = [{"worker": "worker", "pr": "https://github.com/a/b/pull/1", "status": "watching", "reason": None, "checkedAt": "1970-01-01T00:00:01Z"}]
        run.head_changes = True
        observed = collect(run, observer="watcher", parent="parent", generation="g1", tasks=run.tasks, clock=lambda: run.now)
        self.assertEqual(observed["pr:task:https://github.com/a/b/pull/1"]["issues"], ["pr_unavailable:https://github.com/a/b/pull/1"])


class Fixture:
    def __init__(self):
        self.parent_reads = 0
        self.now = 1
        self.progress_inputs = []
        self.remove_after_read = False
        self.progress_fails = False
        self.pr_fails = False
        self.head_changes = False
        self.pr_reads = 0
        self.failed_checks = 0
        self.sessions = [{"kind": "launch", "taskId": "task", "threadId": "worker", "pending": None, "autonomyBound": True}]
        self.watches = []
        self.tasks = {"task": {"worker": "worker", "prsKnown": True, "prs": [], "acknowledged": False}}

    def __call__(self, argv, payload):
        if argv[:3] == ["harnexus", "observer", "parents"]:
            self.parent_reads += 1
            parents = [] if self.remove_after_read and self.parent_reads >= 2 else [{"threadId": "parent", "generation": "g1", "repositories": ["a/b"]}]
            return {"outcome": "done", "parents": parents}
        if argv[:2] == ["harnexus-crew", "state"]:
            return {"parentThreadId": "parent", "autonomyGeneration": "g1", "sessions": self.sessions}
        if argv[:2] == ["harnexus-crew", "watch"]:
            return {"prs": self.watches}
        if argv[:3] == ["harnexus", "observer", "progress"]:
            self.progress_inputs.append(payload)
            if self.progress_fails:
                raise ObservationError("unavailable")
            return {"outcome": "done", "observedAt": int(self.now * 1000), "childThreadId": "worker", "turnId": "turn", "status": "inProgress", "progressToken": "token"}
        if argv[:3] == ["gh-loupe", "pr", "overview"]:
            if self.pr_fails:
                raise ObservationError("unavailable")
            self.pr_reads += 1
            head = "new-head" if self.head_changes and self.pr_reads == 2 else "head"
            return {"schemaVersion": 1, "data": {"pullRequest": {"url": argv[3], "headRefOid": head, "state": "OPEN", "mergeStateStatus": "CLEAN"}, "checks": {"required": 1, "passed": 0, "pending": 1 - self.failed_checks, "failed": self.failed_checks}, "reviewThreads": {"unresolved": 0}}}
        raise AssertionError(argv)
