"""Run a generation-bound observer check from a scheduler."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import tempfile
import time

from scripts.wake_board import board
from scripts.wake_decision import evaluate, missing_scopes, owner
from scripts.wake_delivery import prepare, reconcile, settle
from scripts.wake_history import observe
from scripts.wake_observe import ObservationError, collect, require_parent, run_command


def cycle(manifest, state, run, save, now, clock=None):
    parent = manifest["parent"]
    generation = manifest["generation"]
    observer = manifest["observer"]
    if state["parent"] != parent or state["generation"] != generation:
        raise ObservationError("state belongs to another parent or generation")
    prior_delivery = state.get("delivery") or {}
    known = list(prior_delivery.get("reported", []))
    known.extend(item for pending in prior_delivery.get("pending", []) for item in pending["findings"])
    registration = require_parent(run, observer, parent, generation)
    targets, decision, findings, uncertain_targets = survey(manifest, state, run, now, clock, known)
    reviews = {key: target["review"] for key, target in (targets or {}).items() if "review" in target}
    try:
        receipts = run(["harnexus", "autonomy", "history", parent], None)
        history, history_findings = observe(state.get("history"), receipts, generation=generation,
                                            reconciled=manifest["historyReconciled"],
                                            resolved=manifest["resolvedEvents"])
        own_pending = {item["event"]["eventId"] for item in prior_delivery.get("pending", [])}
        own_findings = {("receipt:" + ":".join((f"observer:{observer}", "event", event_id)), "delivery_unknown")
                        for event_id in own_pending}
        findings.extend(item for item in history_findings if item not in own_findings)
        state["delivery"] = reconcile(state.get("delivery"), receipts, observer, manifest["resolvedEvents"])
    except (ObservationError, ValueError):
        history = state.get("history")
        findings.append(("history", "unavailable"))
        uncertain_targets.update({item[0]: None for item in known
                                  if item[0].startswith("receipt:") or item[0] == "history"})
    uncertain = unconfirmed(known, uncertain_targets)
    task_ids = manifest["tasks"].keys() | missing_scopes(findings).keys()
    delivery, event = prepare(state.get("delivery"), parent=parent, generation=generation,
                              findings=findings, uncertain_findings=uncertain, tasks=task_ids)
    state.update({"decision": decision, "history": history, "delivery": delivery})
    save(state)
    if event is not None:
        try:
            if require_parent(run, observer, parent, generation)["repositories"] != registration["repositories"]:
                raise ObservationError("authorized repositories changed")
        except ObservationError:
            state["delivery"] = settle(delivery, event["eventId"], "not_sent")
            save(state)
            raise
        try:
            answer = run(["harnexus", "observer", "event", observer], event)
            outcome = answer.get("outcome") if isinstance(answer, dict) else "unknown"
        except ObservationError:
            outcome = "unknown"
        state["delivery"] = settle(delivery, event["eventId"], outcome)
        save(state)
    pending = state["delivery"]["pending"]
    incomplete = bool(any(value is None or value for value in uncertain_targets.values()) or history is None or history["gap"] or history["unknown"] or pending or any(
        key.startswith("scope:") or reason in {"collection_unavailable", "unavailable", "binding_unconfirmed"}
        or reason.startswith("ci_unknown:") for key, reason in findings
    ))
    return {"findings": findings, "delivery": [item["outcome"] for item in pending], "reviews": reviews,
            "rows": visible(board(manifest["tasks"], targets, findings, carried(uncertain, findings))["rows"]),
            "coverage": "incomplete" if incomplete else "observed"}


def survey(manifest, state, run, now, clock, known):
    parent = manifest["parent"]
    generation = manifest["generation"]
    observer = manifest["observer"]
    automatic = manifest.get("automaticReviewReturn", False)
    if not isinstance(automatic, bool):
        raise ObservationError("invalid automatic review return setting")
    uncertain_targets = {}
    try:
        targets = collect(run, observer=observer, parent=parent, generation=generation,
                          tasks=manifest["tasks"], automatic=automatic, clock=clock or (lambda: now))
        missing = {key[6:]: targets.pop(key)["issues"][0] for key in sorted(targets) if key.startswith("scope:")}
        decision, findings = evaluate(state.get("decision"), parent=parent, generation=generation,
                                      now=now, targets=targets)
        if missing:
            tasks = manifest["tasks"].keys() | missing.keys()
            findings.extend((f"scope:{task}", reason) for task, reason in missing.items())
            for key, _ in known:
                if owner(key, tasks)[1] in missing and not key.startswith("scope:"):
                    uncertain_targets[key] = None
            # A missing scope provides no progress sample, so retain only the previous clock.
            for key, timer in (state.get("decision") or {}).get("targets", {}).items():
                if owner(key, tasks)[1] in missing:
                    decision["targets"][key] = timer
        for key, target in targets.items():
            categories = set()
            if target["progress"] is None:
                categories.update({"stalled", "failed", "interrupted"} if not key.startswith("pr:") else
                                  {"ci_failed", "ci_unknown", "review_unresolved", "pr_conflict", "pr_closed", "pr_merged"})
            if any(issue.startswith("pr_watch_unavailable:") for issue in target["issues"]):
                categories.add("pr_notice_pending")
            uncertain_targets[key] = categories
    except ObservationError:
        require_parent(run, observer, parent, generation)
        targets = None
        decision = state.get("decision")
        findings = [("observer", "collection_unavailable")]
        uncertain_targets = {item[0]: None for item in known
                             if not item[0].startswith("receipt:") and item[0] != "history"}
    return targets, decision, findings, uncertain_targets


def unconfirmed(known, uncertain_targets):
    return [item for item in known
            if item[0] in uncertain_targets and (uncertain_targets[item[0]] is None or
               item[1].partition(":")[0] in uncertain_targets[item[0]])]


def carried(uncertain, findings):
    return [tuple(item) for item in uncertain if tuple(item) not in set(findings)]


def overview(manifest, state, run, now, clock=None, *, actor=None, everything=False):
    parent = manifest["parent"]
    generation = manifest["generation"]
    tasks = manifest["tasks"]
    if state["parent"] != parent or state["generation"] != generation:
        raise ObservationError("state belongs to another parent or generation")
    delivery = state.get("delivery") or {}
    known = [tuple(item) for item in delivery.get("reported", [])]
    known.extend(tuple(item) for pending in delivery.get("pending", []) for item in pending["findings"])
    gaps = []
    try:
        if not isinstance(manifest.get("observer"), str):
            raise ObservationError("observer is not configured")
        require_parent(run, manifest["observer"], parent, generation)
        targets, _, findings, uncertain_targets = survey(manifest, state, run, now, clock, known)
    except ObservationError:
        targets = None
        findings = [("observer", "collection_unavailable")]
        uncertain_targets = {item[0]: None for item in known
                             if not item[0].startswith("receipt:") and item[0] != "history"}
    if targets is None:
        gaps.append({"scope": "targets", "reason": "collection_unavailable"})
    elif state.get("decision") is None:
        gaps.append({"scope": "stall", "reason": "first_observation"})
    try:
        receipts = run(["harnexus", "autonomy", "history", parent], None)
        _, history_findings = observe(state.get("history"), receipts, generation=generation,
                                      reconciled=manifest["historyReconciled"],
                                      resolved=manifest["resolvedEvents"])
        findings.extend(history_findings)
        if ("history", "coverage_unknown") in history_findings:
            gaps.append({"scope": "history", "reason": "coverage_unknown"})
    except (ObservationError, ValueError):
        findings.append(("history", "unavailable"))
        gaps.append({"scope": "history", "reason": "unavailable"})
        uncertain_targets.update({item[0]: None for item in known
                                  if item[0].startswith("receipt:") or item[0] == "history"})
    result = board(tasks, targets, findings, carried(unconfirmed(known, uncertain_targets), findings))
    gaps.extend(result["gaps"])
    rows = result["rows"] if everything else visible(result["rows"])
    unobserved = any(part["status"] == "unobservable" for row in result["rows"] for part in row["breakdown"])
    previous = (state.get("decision") or {}).get("observed_at")
    return {"parent": parent, "generation": generation, "observedAt": now, "previousObservedAt": previous,
            "coverage": "incomplete" if gaps or unobserved else "observed", "gaps": gaps,
            "tasks": result["tasks"],
            "rows": [row for row in rows if actor is None or row["actor"] == actor],
            "evidence": result["evidence"]}


def visible(rows):
    return [row for row in rows if row["actor"] != "none"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["init", "run", "list"])
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--state", required=True, type=Path)
    parser.add_argument("--actor", choices=["orchestrator", "worker", "reviewer", "ci", "owner", "unknown", "none"])
    parser.add_argument("--all", action="store_true")
    args = parser.parse_args()
    try:
        manifest = json.loads(args.manifest.read_text())
        if args.action == "init":
            initial = {"parent": manifest["parent"], "generation": manifest["generation"]}
            descriptor = os.open(args.state, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(descriptor, "w") as file:
                json.dump(initial, file)
                file.flush()
                os.fsync(file.fileno())
            return
        if args.action == "list":
            # A scheduled run holds the lock for its whole observation, so the list reads the atomically replaced state without the lock.
            state = json.loads(args.state.read_text())
            result = overview(manifest, state, run_command, time.time(), clock=time.time,
                              actor=args.actor, everything=args.all or args.actor == "none")
            print(json.dumps(result, ensure_ascii=False))
            return
        with args.state.with_suffix(args.state.suffix + ".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            if args.state.is_symlink() or not args.state.is_file():
                raise ObservationError("state must be a regular file")
            state = json.loads(args.state.read_text())
            result = cycle(manifest, state, run_command, lambda value: save_state(args.state, value),
                           time.time(), clock=time.time)
            print(json.dumps(result, ensure_ascii=False))
    except (OSError, ValueError, KeyError, TypeError, ObservationError) as exc:
        parser.exit(1, f"autonomy wake: {exc}\n")


def save_state(path, state):
    fd, name = tempfile.mkstemp(prefix=".wake-", dir=path.parent)
    try:
        with os.fdopen(fd, "w") as file:
            json.dump(state, file, ensure_ascii=False)
            file.flush()
            os.fsync(file.fileno())
        os.replace(name, path)
        directory = os.open(path.parent, os.O_RDONLY)
        try:
            os.fsync(directory)
        finally:
            os.close(directory)
    finally:
        if os.path.exists(name):
            os.unlink(name)


if __name__ == "__main__":
    main()
