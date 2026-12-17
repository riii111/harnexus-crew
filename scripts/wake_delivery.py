"""Keep an observer event stable across retries and uncertain delivery."""

import hashlib
import json


def prepare(state, *, parent, generation, findings, uncertain_targets=()):
    if state is None:
        state = {"parent": parent, "generation": generation, "sequence": 0,
                 "reported": [], "pending": None}
    if (state["parent"], state["generation"]) != (parent, generation):
        raise ValueError("delivery belongs to a different parent or generation")
    state = json.loads(json.dumps(state))
    pending = state["pending"]
    if pending is not None:
        if pending["outcome"] == "not_sent":
            pending["outcome"] = "sending"
            return state, pending["event"]
        return state, None

    active = {tuple(item) for item in findings}
    uncertain = set(uncertain_targets)
    reported = {tuple(item) for item in state["reported"]}
    reported = {item for item in reported if item in active or item[0] in uncertain}
    state["reported"] = sorted(map(list, reported))
    new = sorted(active - reported)
    if not new:
        return state, None

    state["sequence"] += 1
    identity = json.dumps([parent, generation, state["sequence"]], separators=(",", ":"))
    event_id = "crew-wake-" + hashlib.sha256(identity.encode()).hexdigest()
    lines = [f"- {target}: {reason}" for target, reason in new]
    event = {"threadId": parent, "generation": generation, "eventId": event_id,
             "prompt": "定期観測で確認が必要な状態を検出しました。元の世代と対象を再確認してください。\n" + "\n".join(lines)}
    state["pending"] = {"outcome": "sending", "event": event, "findings": new}
    return state, event


def settle(state, outcome):
    state = json.loads(json.dumps(state))
    pending = state["pending"]
    if pending is None:
        raise ValueError("no event is pending")
    if outcome == "done":
        reported = {tuple(item) for item in state["reported"]}
        reported.update(map(tuple, pending["findings"]))
        state["reported"] = sorted(map(list, reported))
        state["pending"] = None
    elif outcome == "not_sent":
        pending["outcome"] = "not_sent"
    else:
        pending["outcome"] = "unknown"
    return state
