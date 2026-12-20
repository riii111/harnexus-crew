"""Collect one read-only observation for an authorized observer."""

import json
import os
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

    grouped = {task: [] for task in tasks}
    for session in sessions:
        task = session.get("taskId") if isinstance(session, dict) else None
        if not isinstance(task, str) or not task:
            raise ObservationError("invalid crew session identity")
        grouped.setdefault(task, []).append(session)

    targets = {}
    for task, group in grouped.items():
        specification = tasks.get(task)
        reason = scope_error(group, specification)
        if reason:
            targets[f"scope:{task}"] = {"issues": [reason]}
            continue
        worker = specification["worker"]
        if not specification["acknowledged"]:
            matching = {}
            for watch in watches:
                if not isinstance(watch, dict):
                    raise ObservationError("invalid PR watch entry")
                if watch.get("worker") == worker:
                    if not isinstance(watch.get("pr"), str):
                        raise ObservationError("invalid watched PR")
                    matching[watch["pr"]] = watch
            urls = set(specification["prs"]) | set(matching)
            for url in sorted(urls):
                match = PR_URL.fullmatch(url) if isinstance(url, str) else None
                if match is None or f"{match[1]}/{match[2]}".casefold() not in {repo.casefold() for repo in repositories}:
                    raise ObservationError("PR is outside the authorized repositories")
                watch = matching.get(url, {"pr": url, "status": "watching", "reason": "not registered"})
                target = pr_observation(run, watch, clock())
                target["observedAt"] = clock()
                targets[f"pr:{task}:{url}"] = target

    for session in sessions:
        if f"scope:{session['taskId']}" in targets:
            continue
        specification = tasks[session["taskId"]]
        accepted = specification.get("acceptedReviews", [])
        settled = specification.get("acceptedConditions", [])
        kind, task, child = session["kind"], session["taskId"], session.get("threadId")
        key = f"{kind}:{task}:{child or 'missing'}"
        if specification["acknowledged"]:
            request = review_request(session, settled, lambda url: pr_reference(run, url, repositories, clock())) if kind == "review" else None
            # An accepted report ends the watch on the task, but what was left to do after the merge stays listed until it is accepted too.
            if request and any(not condition["accepted"] for condition in request["conditions"]):
                targets[key] = {"progress": "acknowledged", "complete": True, "issues": [], "turn": None, "request": request,
                                "version": {"base": session.get("base"), "head": session.get("head")}}
            continue
        observe_reference = lambda url: pr_reference(run, url, repositories, clock())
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
                targets[key]["request"] = review_request(session, settled, observe_reference)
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
            target["request"] = review_request(session, settled, observe_reference)
            target["complete"] = target["review"]["basis"] is not None
        if kind == "review" and target["progress"] is not None:
            target["progress"] = json.dumps([session.get("base"), session.get("head"), target["progress"]])
        target["issues"].extend(issues)
        targets[key] = target

    if require_parent(run, observer, parent, generation).get("repositories") != repositories:
        raise ObservationError("authorized repositories changed")
    return targets


def scope_error(group, specification):
    launches = [session for session in group if session.get("kind") == "launch"]
    if len(launches) > 1:
        return "task_ambiguous"
    if not group:
        return "session_missing"
    if not isinstance(specification, dict):
        return "task_unregistered"
    if not launches:
        return "launch_missing"
    if not isinstance(specification.get("acknowledged"), bool) or not isinstance(specification.get("prs"), list):
        return "invalid_scope"
    if not all(isinstance(url, str) for url in specification["prs"]):
        return "invalid_scope"
    accepted = specification.get("acceptedReviews", [])
    if not isinstance(accepted, list) or any(
        not isinstance(item, dict) or not isinstance(item.get("base"), str) or not isinstance(item.get("head"), str)
        or not all(isinstance(item.get(key, ""), str) for key in ("reviewer", "returnEventId"))
        for item in accepted
    ):
        return "invalid_reviews"
    settled = specification.get("acceptedConditions", [])
    if not isinstance(settled, list) or not all(isinstance(item, str) for item in settled):
        return "invalid_conditions"
    worker = specification.get("worker")
    if not isinstance(worker, str) or not worker:
        return "worker_missing"
    seen = set()
    for session in group:
        kind, child = session.get("kind"), session.get("threadId")
        if kind not in ("launch", "review") or "pending" not in session or "autonomyBound" not in session:
            return "invalid_session"
        if (child if kind == "launch" else session.get("workerThreadId")) != worker:
            return "worker_mismatch"
        if child is not None and not isinstance(child, str):
            return "invalid_session"
        identity = kind, child or "missing"
        if identity in seen:
            return "task_ambiguous"
        seen.add(identity)
    if specification.get("prsKnown") is not True:
        return "prs_unconfirmed"
    return None


TOPICS = ("protection", "rollout", "spillover", "prerequisite")
PR_URL = re.compile(r"https://github\.com/([^/]+)/([^/]+)/pull/([1-9][0-9]*)")


def pr_reference(run, url, repositories, now):
    match = PR_URL.fullmatch(url)
    if f"{match[1]}/{match[2]}".casefold() not in {repo.casefold() for repo in repositories}:
        return {"pr": url, "observedAt": now, "unavailable": "outside_repositories"}
    try:
        pr = run(["gh-loupe", "pr", "overview", url], None)["data"]["pullRequest"]
        if pr["url"] != url or not isinstance(pr["state"], str) or not isinstance(pr["headRefOid"], str):
            raise ObservationError("referenced PR unavailable")
        return {"pr": url, "observedAt": now, "state": pr["state"], "head": pr["headRefOid"]}
    except (KeyError, TypeError, AttributeError, ObservationError):
        return {"pr": url, "observedAt": now, "unavailable": "unreadable"}


def impact_notes(session, settled, observe_reference):
    impact = session.get("impact")
    impact = impact if isinstance(impact, dict) else {}
    recorded = impact.get("topics")
    recorded = recorded if isinstance(recorded, dict) else {}
    topics = {}
    for name in TOPICS:
        topic = recorded.get(name)
        if not isinstance(topic, dict) or type(topic.get("applies")) is not bool:
            # A topic nobody answered is not a topic that does not apply, so it keeps a status of its own.
            topics[name] = {"status": "not_recorded"}
        else:
            topics[name] = {"status": "applies" if topic["applies"] else "not_applicable",
                            "basis": topic.get("basis"), "refs": topic.get("refs", [])}
    conditions = []
    listed = impact.get("conditions")
    for condition in listed if isinstance(listed, list) else []:
        if not isinstance(condition, dict) or not isinstance(condition.get("id"), str):
            raise ObservationError("invalid recorded condition")
        refs = [ref for ref in condition.get("refs") or [] if isinstance(ref, str)]
        accepted = condition["id"] in settled
        conditions.append({"id": condition["id"], "when": condition.get("when"), "owner": condition.get("owner"),
                           "trigger": condition.get("trigger"), "done": condition.get("done"), "refs": refs,
                           "accepted": accepted,
                           # Whether a condition holds is not decided here, so a reference only gains what was seen of it and when.
                           "observed": [] if accepted else [observe_reference(ref) for ref in refs if PR_URL.fullmatch(ref)]})
    return topics, conditions


def review_request(session, settled=(), observe_reference=None):
    topics, conditions = impact_notes(session, settled, observe_reference)
    refs = session.get("documentRefs")
    if not isinstance(refs, list) or not all(isinstance(ref, str) for ref in refs):
        refs = None
    # A reference outside this machine cannot be probed, so only an absolute path that is gone counts as unreadable.
    unreadable = None if refs is None else [ref for ref in refs if ref.startswith("/") and not os.access(ref, os.R_OK)]
    round_number = session.get("round")
    url = session.get("prUrl")
    return {"round": round_number if type(round_number) is int else None, "pr": url if isinstance(url, str) else None,
            "documentRefs": refs, "unreadableDocuments": unreadable, "topics": topics, "conditions": conditions}


def submitted_reviews(run, url, head):
    response = run(["gh-loupe", "pr", "reviews", url], None)
    items = response["data"]["reviews"]
    if response.get("schemaVersion") != 1 or not isinstance(items, list) or response["data"].get("truncated"):
        raise ObservationError("PR reviews unavailable")
    latest = {}
    for position, item in enumerate(items):
        author, state, commit = item["author"], item["state"], item["commitOid"]
        if not isinstance(state, str) or not all(value is None or isinstance(value, str) for value in (author, commit)):
            raise ObservationError("invalid PR review")
        # A comment leaves the reviewer's earlier approval or change request standing, so it is not their latest stance.
        if state in {"APPROVED", "CHANGES_REQUESTED", "DISMISSED"}:
            # Reviews without an author cannot be told apart, so each one stays its own entry.
            latest[author if author is not None else position] = item
    reviews = []
    for item in latest.values():
        if item["state"] == "APPROVED":
            status = ("approved_commit_unknown" if item["commitOid"] is None else
                      "approved_current" if item["commitOid"] == head else "approved_outdated")
        else:
            status = item["state"].lower()
        reviews.append({"author": item["author"], "status": status, "commit": item["commitOid"],
                        "submittedAt": item.get("submittedAt")})
    return reviews


def require_parent(run, observer, parent, generation):
    answer = run(["harnexus", "observer", "parents", observer], None)
    if not isinstance(answer, dict):
        raise ObservationError("observer parents unavailable")
    parents = answer.get("parents")
    if answer.get("outcome") != "done" or not isinstance(parents, list):
        raise ObservationError("observer parents unavailable")
    for item in parents:
        if isinstance(item, dict) and item.get("threadId") == parent and item.get("generation") == generation:
            repositories = item.get("repositories")
            if not isinstance(repositories, list) or not all(isinstance(repo, str) and repo for repo in repositories):
                raise ObservationError("authorized repositories unavailable")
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
        try:
            reviews = submitted_reviews(run, url, pr["headRefOid"])
        except (KeyError, TypeError, AttributeError, ObservationError):
            # CI and conflicts stay usable without the reviews, so only the reviews are marked unread.
            reviews = None
        confirmed = run(["gh-loupe", "pr", "overview", url], None)
        confirmed_data = confirmed["data"]
        confirmed_pr = confirmed_data["pullRequest"]
        if confirmed.get("schemaVersion") != 1 or any(confirmed_pr[key] != pr[key] for key in ("url", "headRefOid", "state", "mergeStateStatus")) or confirmed_data["checks"] != checks or confirmed_data["reviewThreads"] != threads:
            raise ObservationError("PR changed during observation")
        progress = json.dumps([pr["headRefOid"], pr["state"], pr["mergeStateStatus"], checks, threads], sort_keys=True)
        issues.extend(observed_issues)
        facts = {"head": pr["headRefOid"], "state": pr["state"],
                 "checks": {key: checks[key] for key in ("required", "passed", "pending", "failed")},
                 "allChecks": {key: all_checks[key] for key in ("total", "passed", "pending", "failed")},
                 "base": text_or_none(pr.get("baseRefOid")), "draft": pr.get("isDraft") if type(pr.get("isDraft")) is bool else None,
                 "mergeState": pr["mergeStateStatus"], "reviewDecision": text_or_none(pr.get("reviewDecision")),
                 "unresolvedThreads": threads["unresolved"], "reviews": reviews}
    except (KeyError, TypeError, AttributeError, ObservationError):
        issues.append(f"pr_unavailable:{url}")
        progress = None
        facts = None
    return {"progress": progress, "complete": True, "issues": issues, "pr": facts}


def text_or_none(value):
    return value if isinstance(value, str) else None


def run_command(argv, payload):
    try:
        result = subprocess.run(argv, input=None if payload is None else json.dumps(payload),
                                text=True, capture_output=True, timeout=30, check=False)
        value = json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, ValueError) as exc:
        raise ObservationError(f"{argv[0]} observation failed") from exc
    return value
