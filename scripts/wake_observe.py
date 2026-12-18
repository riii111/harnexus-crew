"""Collect one read-only observation for an authorized observer."""

import json
import re
import subprocess
import time
from datetime import datetime

from scripts.wake_decision import review_judgement, target_from_progress


class ObservationError(Exception):
    pass


def collect(run, *, observer, parent, generation, tasks, automatic=False, clock=time.time):
    registration = require_parent(run, observer, parent, generation)
    repositories = registration.get("repositories")
    if not isinstance(repositories, list) or not all(isinstance(repo, str) for repo in repositories):
        raise ObservationError("authorized repositories unavailable")
    state = run(["harnexus-crew", "state", "--parent", parent, "--generation", generation], None)
    if not isinstance(state, dict):
        raise ObservationError("crew state unavailable")
    if state.get("parentThreadId") != parent or state.get("autonomyGeneration") != generation:
        raise ObservationError("crew state identity mismatch")
    sessions = state.get("sessions")
    if not isinstance(sessions, list):
        raise ObservationError("crew sessions unavailable")

    watch_result = run(["harnexus-crew", "watch", "--status"], None)
    watches = watch_result.get("prs") if isinstance(watch_result, dict) else None
    if not isinstance(watches, list):
        raise ObservationError("PR watch state unavailable")

    targets = {}
    seen_tasks = set()
    for session in sessions:
        if not isinstance(session, dict):
            raise ObservationError("invalid crew session")
        if "pending" not in session or "autonomyBound" not in session:
            raise ObservationError("crew session status unavailable")
        kind, task, child = session.get("kind"), session.get("taskId"), session.get("threadId")
        if not all(isinstance(value, str) and value for value in (kind, task)):
            raise ObservationError("invalid crew session identity")
        specification = tasks.get(task)
        if not isinstance(specification, dict) or specification.get("prsKnown") is not True:
            raise ObservationError("task scope or PR list is not confirmed")
        if not isinstance(specification.get("acknowledged"), bool) or not isinstance(specification.get("prs"), list):
            raise ObservationError("invalid task scope")
        accepted = specification.get("acceptedReviews", [])
        if not isinstance(accepted, list) or any(
            not isinstance(item, dict) or not isinstance(item.get("base"), str) or not isinstance(item.get("head"), str)
            or not all(isinstance(item.get(key, ""), str) for key in ("reviewer", "returnEventId"))
            for item in accepted
        ):
            raise ObservationError("invalid accepted reviews")
        worker = specification.get("worker")
        if not isinstance(worker, str) or not worker:
            raise ObservationError("invalid task worker")
        owner = child if kind == "launch" else session.get("workerThreadId")
        if owner != worker:
            raise ObservationError("task worker differs from crew state")
        seen_tasks.add(task)
        if specification["acknowledged"]:
            continue
        key = f"{kind}:{task}:{child or 'missing'}"
        if key in targets:
            raise ObservationError("duplicate crew session identity")
        issues = []
        if session.get("pending") is not None:
            issues.append("crew_pending")
        if session.get("autonomyBound") is not True:
            issues.append("binding_unconfirmed")
        if not isinstance(child, str) or not child:
            targets[key] = {"progress": None, "complete": False, "issues": issues, "turn": None}
            if kind == "review":
                targets[key]["review"] = review_judgement(session, None, accepted, automatic)
                targets[key]["version"] = {"base": session.get("base"), "head": session.get("head")}
            continue

        payload = {"threadId": parent, "generation": generation, "childThreadId": child}
        try:
            result = run(["harnexus", "observer", "progress", observer], payload)
            target = target_from_progress(child, result, int(clock() * 1000)) if isinstance(result, dict) else None
            turn = result.get("status") if target is not None else None
        except ObservationError:
            target = None
            turn = None
        if target is None:
            target = {"progress": None, "complete": False, "issues": []}
        target["turn"] = turn
        if kind == "review":
            target["review"] = review_judgement(session, turn, accepted, automatic)
            target["version"] = {"base": session.get("base"), "head": session.get("head")}
            target["complete"] = target["review"]["basis"] is not None
        if kind == "review" and target["progress"] is not None:
            target["progress"] = json.dumps([session.get("base"), session.get("head"), target["progress"]])
        target["issues"].extend(issues)
        targets[key] = target

    if set(tasks) != seen_tasks:
        raise ObservationError("task list differs from crew state")
    for task, specification in tasks.items():
        if specification["acknowledged"]:
            continue
        matching = {}
        for watch in watches:
            if not isinstance(watch, dict):
                raise ObservationError("invalid PR watch entry")
            if watch.get("worker") == specification["worker"]:
                matching[watch.get("pr")] = watch
        for url in set(specification["prs"]) | set(matching):
            match = re.fullmatch(r"https://github\.com/([^/]+)/([^/]+)/pull/([1-9][0-9]*)", url) if isinstance(url, str) else None
            if match is None or f"{match[1]}/{match[2]}".casefold() not in {repo.casefold() for repo in repositories}:
                raise ObservationError("PR is outside the authorized repositories")
            watch = matching.get(url, {"pr": url, "status": "watching", "reason": "not registered"})
            targets[f"pr:{task}:{url}"] = pr_observation(run, watch, clock())

    require_parent(run, observer, parent, generation)
    return targets


def require_parent(run, observer, parent, generation):
    answer = run(["harnexus", "observer", "parents", observer], None)
    if not isinstance(answer, dict):
        raise ObservationError("observer parents unavailable")
    parents = answer.get("parents")
    if answer.get("outcome") != "done" or not isinstance(parents, list):
        raise ObservationError("observer parents unavailable")
    for item in parents:
        if isinstance(item, dict) and item.get("threadId") == parent and item.get("generation") == generation:
            return item
    raise ObservationError("parent or generation is not authorized")


def pr_observation(run, watch, now):
    url = watch.get("pr")
    if not isinstance(url, str) or not url.startswith("https://github.com/"):
        raise ObservationError("invalid watched PR")
    issues = []
    try:
        checked = datetime.fromisoformat(watch["checkedAt"].replace("Z", "+00:00"))
        if checked.tzinfo is None:
            raise ValueError("watch timestamp has no timezone")
        checked_at = checked.timestamp()
        fresh = 0 <= now - checked_at <= 600
    except (KeyError, AttributeError, TypeError, ValueError, OverflowError):
        fresh = False
    status = watch.get("status")
    counts_valid = all(type(watch.get(key)) is int and watch[key] >= 0 for key in ("pending", "followUp"))
    if (status not in {"watching", "ended"} or not counts_valid or watch.get("handingOver") is not False
            or (status == "watching" and (watch.get("reason") or not fresh))):
        issues.append(f"pr_watch_unavailable:{url}")
    if watch.get("pending", 0) or watch.get("followUp", 0):
        issues.append(f"pr_notice_pending:{url}")
    observed_issues = []
    try:
        result = run(["gh-loupe", "pr", "overview", url], None)
        if result.get("schemaVersion") != 1:
            raise ObservationError("unsupported PR schema")
        data = result["data"]
        pr = data["pullRequest"]
        checks = data["checks"]
        all_checks = checks["all"]
        threads = data["reviewThreads"]
        if pr["url"] != url or not isinstance(pr["headRefOid"], str) or pr["state"] not in {"OPEN", "CLOSED", "MERGED"}:
            raise ObservationError("PR head unavailable")
        if not isinstance(pr["mergeStateStatus"], str):
            raise ObservationError("PR merge state unavailable")
        if status == "ended" and pr["state"] == "OPEN":
            issues.append(f"pr_watch_unavailable:{url}")
        if any(type(checks[key]) is not int or checks[key] < 0 for key in ("required", "passed", "pending", "failed")) or type(threads["unresolved"]) is not int:
            raise ObservationError("PR checks unavailable")
        if sum(checks[key] for key in ("passed", "pending", "failed")) != checks["required"] or threads["unresolved"] < 0:
            raise ObservationError("inconsistent PR checks")
        if (not isinstance(all_checks, dict) or any(type(all_checks.get(key)) is not int or all_checks[key] < 0
            for key in ("total", "passed", "pending", "failed")) or
            sum(all_checks[key] for key in ("passed", "pending", "failed")) != all_checks["total"]):
            raise ObservationError("all PR checks unavailable")
        if pr["state"] != "OPEN":
            observed_issues.append(f"pr_{pr['state'].lower()}:{url}:{pr['headRefOid']}")
        if pr["mergeStateStatus"] == "DIRTY":
            observed_issues.append(f"pr_conflict:{url}:{pr['headRefOid']}")
        if checks["failed"]:
            observed_issues.append(f"ci_failed:{url}:{pr['headRefOid']}")
        elif not checks["required"]:
            observed_issues.append(f"ci_unknown:{url}:{pr['headRefOid']}")
        if threads["unresolved"]:
            response = run(["gh-loupe", "pr", "review-threads", url], None)
            items = response["data"]["reviewThreads"]
            if response.get("schemaVersion") != 1 or not isinstance(items, list) or len(items) != threads["unresolved"]:
                raise ObservationError("PR review threads unavailable")
            for item in items:
                if not isinstance(item, dict) or not isinstance(item.get("id"), str):
                    raise ObservationError("PR review thread identity unavailable")
                observed_issues.append(f"review_unresolved:{url}:{item['id']}")
        confirmed = run(["gh-loupe", "pr", "overview", url], None)
        confirmed_data = confirmed["data"]
        confirmed_pr = confirmed_data["pullRequest"]
        if confirmed.get("schemaVersion") != 1 or any(confirmed_pr[key] != pr[key] for key in ("url", "headRefOid", "state", "mergeStateStatus")) or confirmed_data["checks"] != checks or confirmed_data["reviewThreads"] != threads:
            raise ObservationError("PR changed during observation")
        progress = json.dumps([pr["headRefOid"], pr["state"], pr["mergeStateStatus"], checks, threads], sort_keys=True)
        issues.extend(observed_issues)
        facts = {"head": pr["headRefOid"], "state": pr["state"],
                 "checks": {key: checks[key] for key in ("required", "passed", "pending", "failed")}}
    except (KeyError, TypeError, AttributeError, ObservationError):
        issues.append(f"pr_unavailable:{url}")
        progress = None
        facts = None
    return {"progress": progress, "complete": True, "issues": issues, "pr": facts}


def run_command(argv, payload):
    try:
        result = subprocess.run(argv, input=None if payload is None else json.dumps(payload),
                                text=True, capture_output=True, timeout=30, check=False)
        value = json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, ValueError) as exc:
        raise ObservationError(f"{argv[0]} observation failed") from exc
    return value
