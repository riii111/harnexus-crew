"""Classify normalized observations for an autonomous parent's next check."""

import json


def missing_scopes(findings):
    return {key.removeprefix("scope:"): reason for key, reason in findings if key.startswith("scope:")}


def owner(key, tasks=()):
    kind, _, rest = key.partition(":")
    if kind == "scope":
        return kind, rest, None
    if kind not in {"launch", "review", "pr"}:
        return None, None, key
    for task in sorted(tasks, key=len, reverse=True):
        if rest.startswith(task + ":"):
            return kind, task, rest[len(task) + 1:]
    # Without a manifest only the final thread ID or GitHub URL delimits the task.
    task, separator, suffix = rest.rpartition(":https://github.com/" if kind == "pr" else ":")
    if separator:
        return kind, task, separator[1:] + suffix
    return None, None, key


def target_from_progress(child, result, now_ms):
    if result.get("outcome") != "done" or result.get("childThreadId") != child:
        return None
    observed_at = result.get("observedAt")
    if type(observed_at) is not int or not now_ms - 120000 <= observed_at <= now_ms + 30000:
        return None
    turn = result.get("turnId")
    status = result.get("status")
    if not isinstance(turn, str) or not turn or status not in {
        "inProgress", "completed", "failed", "interrupted"
    }:
        return None
    token = result.get("progressToken")
    issues = [status] if status in {"failed", "interrupted"} else []
    if status == "inProgress" and (not isinstance(token, str) or not token):
        return {"progress": None, "complete": False, "issues": issues}
    progress = json.dumps([turn, status, token], separators=(",", ":"))
    return {"progress": progress, "complete": False, "issues": issues}


def review_judgement(session, turn, accepted, automatic):
    delivery = session.get("returnDelivery", {"status": "not_applicable", "reason": "legacy_request"})
    if not isinstance(delivery, dict) or not isinstance(delivery.get("status"), str):
        delivery = {"status": "unverifiable", "reason": "state_invalid"}
    status = delivery["status"]
    completed = turn == "completed"

    def same_version(item):
        return item["base"] == session.get("base") and item["head"] == session.get("head")

    # The same base and head can be requested again, so a manual record counts only with this request's return ID and reviewer.
    event = delivery.get("eventId")
    confirmed = isinstance(event, str) and any(
        same_version(item) and item.get("reviewer") == session.get("threadId") and item.get("returnEventId") == event
        for item in accepted
    )

    basis = None
    if not completed:
        pass
    elif status == "not_applicable":
        if any(same_version(item) for item in accepted):
            basis = "legacy"
    elif status == "processed" and automatic:
        basis = "automatic"
    elif status in {"processed", "no_record"} and confirmed:
        basis = "manual"

    judgement = {
        "return": status,
        "turn": turn,
        "basis": basis,
        "automaticMatch": status == "processed" and completed,
        "reconcile": status not in {"processed", "no_record", "not_applicable"},
    }
    if isinstance(delivery.get("reason"), str):
        judgement["reason"] = delivery["reason"]
    return judgement


def evaluate(previous, *, parent, generation, now, targets):
    if previous is not None:
        if (previous["parent"], previous["generation"]) != (parent, generation):
            raise ValueError("observation belongs to a different parent or generation")
        if now < previous["observed_at"]:
            raise ValueError("observation time moved backwards")

    old_targets = {} if previous is None else previous["targets"]
    next_targets = {}
    findings = []
    for target, observation in sorted(targets.items()):
        if observation is not None:
            findings.extend((target, issue) for issue in sorted(set(observation["issues"])))
        if observation is None or observation.get("progress") is None:
            if observation is None or not any(issue.startswith("pr_unavailable:") for issue in observation["issues"]):
                findings.append((target, "unavailable"))
            continue

        progress = observation["progress"]
        old = old_targets.get(target)
        since = old["since"] if old and old["progress"] == progress else now
        next_targets[target] = {"progress": progress, "since": since}
        if not observation["complete"] and now - since >= 3600:
            findings.append((target, "stalled"))

    return {
        "parent": parent,
        "generation": generation,
        "observed_at": now,
        "targets": next_targets,
    }, findings
