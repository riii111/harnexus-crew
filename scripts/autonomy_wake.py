"""Run a generation-bound observer check from a scheduler."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import tempfile
import time

from scripts.wake_decision import evaluate
from scripts.wake_delivery import prepare, settle
from scripts.wake_history import observe
from scripts.wake_observe import ObservationError, collect, require_parent, run_command


def cycle(manifest, state, run, save, now, clock=None):
    parent = manifest["parent"]
    generation = manifest["generation"]
    observer = manifest["observer"]
    if state["parent"] != parent or state["generation"] != generation:
        raise ObservationError("state belongs to another parent or generation")
    require_parent(run, observer, parent, generation)
    uncertain = set()
    findings = []
    try:
        targets = collect(run, observer=observer, parent=parent, generation=generation,
                          tasks=manifest["tasks"], clock=clock or (lambda: now))
        decision, findings = evaluate(state.get("decision"), parent=parent, generation=generation,
                                      now=now, targets=targets)
        uncertain = {key for key, target in targets.items() if target["progress"] is None or any(
            issue.startswith(("pr_unavailable:", "pr_watch_unavailable:")) for issue in target["issues"]
        )}
    except ObservationError:
        require_parent(run, observer, parent, generation)
        decision = state.get("decision")
        findings = [("observer", "collection_unavailable")]
        uncertain.update(item[0] for item in (state.get("delivery") or {}).get("reported", []))
    try:
        receipts = run(["harnexus", "autonomy", "history", parent], None)
        history, history_findings = observe(state.get("history"), receipts, generation=generation,
                                            reconciled=manifest["historyReconciled"],
                                            resolved=manifest["resolvedEvents"])
        findings.extend(history_findings)
    except (ObservationError, ValueError):
        history = state.get("history")
        findings.append(("history", "unavailable"))
        uncertain.update(item[0] for item in (state.get("delivery") or {}).get("reported", []))
    delivery, event = prepare(state.get("delivery"), parent=parent, generation=generation,
                              findings=findings, uncertain_targets=uncertain)
    state.update({"decision": decision, "history": history, "delivery": delivery})
    save(state)
    if event is not None:
        try:
            require_parent(run, observer, parent, generation)
        except ObservationError:
            state["delivery"] = settle(delivery, "not_sent")
            save(state)
            raise
        try:
            answer = run(["harnexus", "observer", "event", observer], event)
            outcome = answer.get("outcome") if isinstance(answer, dict) else "unknown"
        except ObservationError:
            outcome = "unknown"
        state["delivery"] = settle(delivery, outcome)
        save(state)
    pending = state["delivery"]["pending"]
    incomplete = bool(uncertain or history is None or history["gap"] or pending or any(
        reason in {"collection_unavailable", "unavailable"} for _, reason in findings
    ))
    return {"findings": findings, "delivery": pending["outcome"] if pending else None,
            "coverage": "incomplete" if incomplete else "observed"}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["init", "run"])
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--state", required=True, type=Path)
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
