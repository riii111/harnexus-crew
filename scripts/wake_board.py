"""Group one observation into rows of task, step and the single party that moves next."""

from scripts.wake_decision import owner
from scripts.wake_observe import TOPICS

STEPS = ["handoff", "implementation", "independent_review", "review_return", "review_threads",
         "conflict", "ci", "merge_condition", "completion", "follow_up", "pr", "all"]
CONDITION_STEP = {"before_merge": "merge_condition", "after_merge": "follow_up"}
SESSION_STEP = {"launch": "implementation", "review": "independent_review"}
SESSION_WORK = {"launch": ("working", "worker"), "review": ("requested", "reviewer")}
SESSION_REASONS = {
    "crew_pending": ("handoff", "pending"),
    "binding_unconfirmed": ("handoff", "unconfirmed"),
}
PR_REASONS = {
    "ci_failed": ("ci", "failed", "worker"),
    "ci_unknown": ("ci", "required_unknown", "orchestrator"),
    "pr_conflict": ("conflict", "conflicting", "worker"),
    "review_unresolved": ("review_threads", "unresolved", "unknown"),
    "pr_merged": ("completion", "report_unconfirmed", "orchestrator"),
    "pr_closed": ("completion", "report_unconfirmed", "orchestrator"),
}


def board(tasks, targets, findings, carried=()):
    missing = {key.removeprefix("scope:"): reason for key, reason in findings if key.startswith("scope:")}
    tasks = {**tasks, **dict.fromkeys(missing)}
    items = []
    heads = {}
    for key, target in (targets or {}).items():
        kind, task, url = owner(key, tasks)
        if kind == "pr":
            heads.setdefault(task, {})[url] = (target.get("pr") or {}).get("head")
    for task, specification in tasks.items():
        if isinstance(specification, dict) and specification.get("acknowledged") is True:
            items.append(item(task, "completion", "accepted", "none", ref={"task": task}))
    for key, target in (targets or {}).items():
        kind, task, subject = owner(key, tasks)
        if kind == "pr":
            items.extend(pr_items(task, subject, target))
        else:
            items.extend(session_items(kind, task, key, target))
            items.extend(condition_items(task, key, target, heads.get(task, {})))
    for carry, source in ((False, findings), (True, carried)):
        for key, reason in source:
            items.append(dict(finding_item(key, reason, tasks, targets or {}), carried=carry))

    overall = {task: overall_status(task, tasks, targets) for task in tasks}
    groups = {}
    for entry in items:
        groups.setdefault((entry["task"], entry["step"], entry["actor"]), []).append(entry)
    rows = []
    for (task, step, actor), entries in groups.items():
        breakdown = {}
        for entry in entries:
            part = breakdown.setdefault((entry["status"], entry["reason"], entry["carried"]), {})
            part[repr(entry["ref"])] = entry
        parts = [{"status": status, "reason": reason, "carried": carry,
                  "count": None if carry else total(part.values()),
                  "refs": [entry["ref"] for entry in part.values()]}
                 for (status, reason, carry), part in breakdown.items()]
        statuses = sorted({part["status"] for part in parts})
        rows.append({"task": task, "overall": overall.get(task, "unknown"), "step": step,
                     "status": statuses[0] if len(statuses) == 1 else "mixed",
                     "count": total(parts), "actor": actor, "breakdown": parts})
    rows.sort(key=lambda row: (row["task"] is None, row["task"] or "", STEPS.index(row["step"]), row["actor"]))
    listed = evidence(tasks, targets or {})
    gaps = [{"scope": "targets", "task": task, "reason": reason} for task, reason in missing.items()]
    return {"tasks": overall, "rows": rows, "evidence": listed,
            "gaps": gaps + version_gaps(tasks, targets or {}, heads) + evidence_gaps(listed)}


def item(task, step, status, actor, *, reason=None, count=1, ref=None):
    return {"task": task, "step": step, "status": status, "actor": actor, "reason": reason,
            "count": count, "ref": ref, "carried": False}


def total(parts):
    counts = [part["count"] for part in parts]
    # An unread count is not zero, so one unknown part makes the sum unknown.
    return None if any(count is None for count in counts) else sum(counts)


def session_items(kind, task, key, target):
    ref = {"session": key}
    if "version" in target:
        ref.update(target["version"])
    turn = target.get("turn")
    handed_over = not any(issue in SESSION_REASONS for issue in target["issues"])
    # The orchestrator moves next until the handoff is confirmed, so a running turn is not listed as the child's.
    if turn == "inProgress" and handed_over:
        status, actor = SESSION_WORK[kind]
        yield item(task, SESSION_STEP[kind], status, actor, ref=ref)
    review = target.get("review")
    if review is not None and turn == "completed":
        if review["basis"] is not None:
            yield item(task, "review_return", "processed", "none", reason=review["basis"], ref=ref)
        else:
            reason = ":".join(filter(None, [review["return"], review.get("reason")]))
            yield item(task, "review_return", "unconfirmed", "orchestrator", reason=reason, ref=ref)


def condition_items(task, key, target, heads):
    request = target.get("request")
    if not request:
        return
    heads = current_heads(heads, request)
    for condition in request["conditions"]:
        reviewed = target["version"]["head"]
        ref = {"session": key, "condition": condition["id"], "trigger": condition["trigger"], "done": condition["done"],
               "refs": condition["refs"], "observed": condition["observed"], "recordedFor": reviewed,
               "current": None if not reviewed or heads is None else reviewed in heads}
        step = CONDITION_STEP.get(condition["when"], "follow_up")
        if condition["accepted"]:
            yield item(task, step, "accepted", "none", ref=ref)
        else:
            owner_name = condition["owner"] if condition["owner"] in {"worker", "orchestrator", "owner"} else "unknown"
            yield item(task, step, "open", owner_name, ref=ref)


def current_heads(by_url, request):
    url = request["pr"]
    heads = list(by_url.values()) if url is None else [by_url.get(url)]
    return heads if heads and all(heads) else None


def pr_items(task, url, target):
    facts = target.get("pr")
    if facts is None:
        return
    checks = facts["checks"]
    ref = {"pr": url, "head": facts["head"]}
    if checks["required"] and checks["pending"]:
        yield item(task, "ci", "pending", "ci", count=checks["pending"], ref=ref)
    elif checks["required"] and not checks["failed"]:
        yield item(task, "ci", "passed", "none", count=checks["passed"], ref=ref)


def finding_item(key, reason, tasks, targets):
    kind, task, subject = owner(key, tasks)
    if kind == "scope":
        return item(task, "all", "unobservable", "orchestrator", reason=reason, ref={"task": task})
    name, _, detail = reason.partition(":")
    if kind == "pr":
        value = detail[len(subject) + 1:] if detail.startswith(subject + ":") else None
        if name == "review_unresolved":
            return item(task, "review_threads", "unresolved", "unknown", ref={"pr": subject, "thread": value})
        ref = {"pr": subject} if value is None else {"pr": subject, "head": value}
        if name in PR_REASONS:
            step, status, actor = PR_REASONS[name]
            facts = targets.get(key, {}).get("pr")
            if name == "ci_failed":
                # Failed checks are counted only in the observation that read this head, so a carried failure has no count.
                count = facts["checks"]["failed"] if facts and facts["head"] == value else None
            else:
                count = None if name == "ci_unknown" else 1
            return item(task, step, status, actor, reason=name, count=count, ref=ref)
        return item(task, "pr", "unobservable", "orchestrator", reason=name, ref=ref)
    if kind in SESSION_STEP:
        ref = {"session": key}
        if name in SESSION_REASONS:
            step, status = SESSION_REASONS[name]
            return item(task, step, status, "orchestrator", reason=name, ref=ref)
        status = name if name in {"stalled", "failed", "interrupted"} else "unobservable"
        return item(task, SESSION_STEP[kind], status, "orchestrator", reason=name, ref=ref)
    return item(None, "all", "unobservable", "orchestrator", reason=reason, ref={"record": key})


def overall_status(task, tasks, targets):
    specification = tasks[task]
    if isinstance(specification, dict) and specification.get("acknowledged") is True:
        return "finished"
    if targets is None:
        return "unknown"
    turns = [target.get("turn") for key, target in targets.items()
             if owner(key, tasks)[:2] in {("launch", task), ("review", task)}]
    if "inProgress" in turns:
        return "working"
    if turns and None not in turns:
        return "waiting"
    return "unknown"


def version_gaps(tasks, targets, heads):
    gaps = []
    for key, target in sorted(targets.items()):
        kind, task, _ = owner(key, tasks)
        if kind != "review" or "version" not in target or "review" not in target:
            continue
        request = target["request"]
        current = current_heads(heads.get(task, {}), request)
        reviewed = target["version"]["head"]
        where = {"scope": "independent_review", "task": task, "reviewed": reviewed}
        if request["pr"] is not None:
            where["pr"] = request["pr"]
        if not reviewed or (request["pr"] is not None and not current):
            gaps.append(dict(where, reason="version_unknown"))
        elif current and reviewed not in current:
            gaps.append(dict(where, reason="version_changed", current=sorted(current)))
    return gaps


def evidence(tasks, targets):
    reviews = {}
    for key, target in sorted(targets.items()):
        kind, task, _ = owner(key, tasks)
        if kind == "review" and "version" in target:
            reviews.setdefault(task, []).append((key, target))
    entries = []
    for key, target in sorted(targets.items()):
        kind, task, url = owner(key, tasks)
        if kind != "pr":
            continue
        facts = target.get("pr")
        entry = {"task": task, "pr": url, "observedAt": target.get("observedAt"), "unavailable": []}
        if facts is None:
            entry["unavailable"].append("pr")
        else:
            entry.update({name: facts[name] for name in ("head", "base", "state", "draft", "mergeState", "reviewDecision",
                                                         "checks", "allChecks", "unresolvedThreads", "reviews")})
            if facts["reviews"] is None:
                entry["unavailable"].append("reviews")
        entry["independentReviews"] = [
            independent_review(session, review, None if facts is None else facts["head"])
            for session, review in reviews.get(task, [])
            # A request names its PR once one exists, so a review of another PR of the same task is left out.
            if review["request"]["pr"] in {None, url}
        ]
        entries.append(entry)
    return entries


def independent_review(session, target, head):
    request = target["request"]
    return {"session": session, "round": request["round"], "base": target["version"]["base"],
            "head": target["version"]["head"],
            "matchesHead": None if not head or not target["version"]["head"] else target["version"]["head"] == head,
            "return": target["review"]["return"], "returnConfirmed": target["review"]["basis"] is not None,
            # The reviewer's verdict stays in its thread, so a confirmed return never stands for a pass.
            "verdict": "not_recorded",
            "documentRefs": request["documentRefs"], "unreadableDocuments": request["unreadableDocuments"],
            "impact": {"topics": request["topics"], "conditions": request["conditions"]}}


def evidence_gaps(entries):
    gaps = []
    for entry in entries:
        where = {"task": entry["task"], "pr": entry["pr"]}
        if "reviews" in entry["unavailable"]:
            gaps.append(dict(where, scope="pr_review", reason="unavailable"))
        for review in entry.get("reviews") or []:
            if review["status"] in {"approved_outdated", "approved_commit_unknown", "dismissed"}:
                gaps.append(dict(where, scope="pr_review", reason=review["status"], author=review["author"],
                                 reviewed=review["commit"], current=entry["head"]))
        if "pr" not in entry["unavailable"]:
            present = [review["impact"]["topics"] for review in entry["independentReviews"] if review["matchesHead"]]
            missing = sorted(name for name in TOPICS
                             if all(topics[name]["status"] == "not_recorded" for topics in present))
            if missing:
                # Findings written for another version say nothing of this head, so only a review of the present head fills a topic.
                gaps.append(dict(where, scope="impact", reason="not_recorded_for_head", topics=missing, current=entry["head"]))
        for review in entry["independentReviews"]:
            if review["unreadableDocuments"]:
                gaps.append(dict(where, scope="review_material", reason="unreadable", session=review["session"],
                                 refs=review["unreadableDocuments"]))
    return gaps
