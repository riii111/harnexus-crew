#!/usr/bin/env python3
"""Stand-ins for the three external commands used by the monitor."""

import json
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path


def respond(command, args):
    url = os.environ["TEST_PR"]

    if command == "harnexus":
        if args == ["observer", "parents", "watcher"]:
            return {"outcome": "done", "parents": [{"threadId": "caller", "generation": os.environ["TEST_GENERATION"],
                                                    "repositories": ["o/r"]}]}

        if args == ["observer", "progress", "watcher"]:
            child = json.load(sys.stdin)["childThreadId"]
            return {"outcome": "done", "childThreadId": child, "observedAt": int(time.time() * 1000),
                    "turnId": "turn", "status": "inProgress", "progressToken": "active"}

        if args == ["observer", "event", "watcher"]:
            with Path(os.environ["TEST_EVENTS"]).open("a") as log:
                print(json.dumps(json.load(sys.stdin)), file=log)

            return {"outcome": "unknown"}

        if args[:2] == ["autonomy", "history"]:
            return []

    if command == "pr-wake" and args == ["watch", "status", "--json"]:
        return {"prs": [{"worker": "w1", "pr": url, "status": "watching", "pending": 0, "followUp": 0,
                         "handingOver": False, "checkedAt": datetime.now(timezone.utc).isoformat()}]}

    if command == "gh-loupe":
        if args == ["pr", "reviews", url]:
            return {"schemaVersion": 1, "data": {"reviews": []}}

        if args == ["pr", "overview", url]:
            failed = int(os.environ.get("TEST_FAILED", "0"))
            counts = {"failed": failed, "passed": 1 - failed, "pending": 0}
            return {"schemaVersion": 1, "data": {
                "pullRequest": {"url": url, "state": "OPEN", "headRefOid": "a" * 40, "mergeStateStatus": "CLEAN"},
                "checks": {"required": 1, **counts, "all": {"total": 1, **counts}},
                "reviewThreads": {"unresolved": 0}}}

    raise SystemExit(f"unexpected command: {command} {args}")


if __name__ == "__main__":
    print(json.dumps(respond(Path(sys.argv[0]).name, sys.argv[1:])))
