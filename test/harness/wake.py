from scripts.wake_observe import ObservationError


class Fixture:
    def __init__(self):
        self.parent_reads = 0
        self.now = 1
        self.progress_inputs = []
        self.progress_status = {}
        self.remove_after_read = False
        self.progress_fails = False
        self.pr_fails = False
        self.head_changes = False
        self.pr_reads = 0
        self.failed_checks = 0
        self.all_pending = None
        self.merge_state = "CLEAN"
        self.required_passed = 0
        self.required = 1
        self.pr_state = "OPEN"
        self.threads = []
        self.reviews = []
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

            child = payload["childThreadId"]
            status = self.progress_status.get(child, "inProgress")
            return {"outcome": "done", "observedAt": int(self.now * 1000), "childThreadId": child, "turnId": "turn", "status": status, "progressToken": "token" if status == "inProgress" else None}

        if argv[:3] == ["gh-loupe", "pr", "overview"]:
            if self.pr_fails:
                raise ObservationError("unavailable")

            self.pr_reads += 1
            head = "new-head" if self.head_changes and self.pr_reads == 2 else "head"
            pending = self.required - self.failed_checks - self.required_passed
            all_pending = pending if self.all_pending is None else self.all_pending
            all_checks = {"total": self.required_passed + self.failed_checks + all_pending, "passed": self.required_passed, "pending": all_pending, "failed": self.failed_checks}
            return {"schemaVersion": 1, "data": {"pullRequest": {"url": argv[3], "headRefOid": head, "state": self.pr_state, "mergeStateStatus": self.merge_state}, "checks": {"required": self.required, "passed": self.required_passed, "pending": pending, "failed": self.failed_checks, "all": all_checks}, "reviewThreads": {"unresolved": len(self.threads)}}}

        if argv[:3] == ["gh-loupe", "pr", "reviews"]:
            if self.reviews is None:
                raise ObservationError("unavailable")

            return {"schemaVersion": 1, "data": {"reviews": self.reviews}}

        if argv[:3] == ["gh-loupe", "pr", "review-threads"]:
            return {"schemaVersion": 1, "data": {"reviewThreads": [{"id": thread} for thread in self.threads]}}

        raise AssertionError(argv)
