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

    if "TEST_CALLS" in os.environ:
        with Path(os.environ["TEST_CALLS"]).open("a") as log:
            print(" ".join([command, *args[:2]]), file=log)

    if command == "harnexus":
        if args == ["autonomy", "review-capabilities"]:
            return {"reviewProtocol": 1, "sendProtocol": 1}

        if args == ["autonomy", "review-register"]:
            json.load(sys.stdin)
            return {"registered": True}

        if args == ["autonomy", "review-status"]:
            request = json.load(sys.stdin)

            if "TEST_CHANGE" in os.environ:
                log = Path(os.environ["TEST_CALLS"]).read_text().splitlines()

                if log.count("harnexus autonomy review-status") == 2:
                    path, content = json.loads(os.environ["TEST_CHANGE"])
                    Path(path).write_text(json.dumps(content))

            if "TEST_RETURNS" in os.environ:
                return json.loads(os.environ["TEST_RETURNS"])[request["eventId"]]

            return json.loads(os.environ["TEST_VERDICT"])

        if args == ["observer", "parents", "watcher"]:
            return {"outcome": "done", "parents": [{"threadId": "caller", "generation": os.environ["TEST_GENERATION"],
                                                    "repositories": ["o/r"]}]}

        if args == ["observer", "progress", "watcher"]:
            child = json.load(sys.stdin)["childThreadId"]
            return {"outcome": "done", "childThreadId": child, "observedAt": int(time.time() * 1000),
                    "turnId": "turn", "status": os.environ.get("TEST_TURN", "inProgress"), "progressToken": "active"}

        if args == ["observer", "event", "watcher"]:
            event = json.load(sys.stdin)
            pending = json.loads(Path(os.environ["TEST_STATE"]).read_text())["delivery"]["pending"]

            if not any(item["outcome"] == "sending" and item["event"] == event for item in pending):
                raise SystemExit("missing reservation")

            with Path(os.environ["TEST_EVENTS"]).open("a") as log:
                print(json.dumps(event), file=log)

            return {"outcome": os.environ.get("TEST_OUTCOME", "unknown")}

        if args == ["autonomy", "origin", "w1"]:
            return {"threadId": "w1", "delegated": True}

        if args[:2] == ["autonomy", "history"]:
            return json.loads(os.environ.get("TEST_HISTORY", "[]"))

    if command == "pr-wake" and args == ["watch", "status", "--json"]:
        if os.environ.get("TEST_WATCH_ERROR"):
            raise SystemExit("private watch diagnostic")

        return {"prs": [{"worker": "w1", "pr": url, "status": "watching", "pending": 0, "followUp": 0,
                         "handingOver": False, "checkedAt": datetime.now(timezone.utc).isoformat()}]}

    if command == "gh-loupe":
        if args == ["pr", "reviews", url]:
            return {"schemaVersion": 1, "data": {"reviews": []}}

        if args == ["pr", "overview", url]:
            failed = int(os.environ.get("TEST_FAILED", "0"))
            counts = {"failed": failed, "passed": 1 - failed, "pending": 0}
            return {"schemaVersion": 1, "data": {
                "pullRequest": {"url": url, "state": "OPEN", "headRefOid": os.environ.get("TEST_HEAD", "a" * 40), "mergeStateStatus": "CLEAN"},
                "checks": {"required": 1, **counts, "all": {"total": 1, **counts}},
                "reviewThreads": {"unresolved": 0}}}

    raise SystemExit(f"unexpected command: {command} {args}")


if __name__ == "__main__":
    print(json.dumps(respond(Path(sys.argv[0]).name, sys.argv[1:])))
