"""Keep an observer event stable across retries and uncertain delivery."""

import hashlib
import json

from scripts.wake_decision import owner


def prepare(state, *, parent, generation, findings, uncertain_findings=(), tasks=()):
    if state is None:
        state = {"parent": parent, "generation": generation, "sequence": 0,
                 "reported": [], "pending": []}
    if (state["parent"], state["generation"]) != (parent, generation):
        raise ValueError("delivery belongs to a different parent or generation")
    state = json.loads(json.dumps(state))
    active = {tuple(item) for item in findings}
    uncertain = {tuple(item) for item in uncertain_findings}
    unread = uncertain - active
    retained = []
    held = set()
    for pending in state["pending"]:
        batch = set(map(tuple, pending["findings"]))
        if pending["outcome"] != "not_sent" or batch <= active or batch <= unread:
            retained.append(pending)
        else:
            # A changed batch needs a fresh ID, so reserve the unread part separately from current findings.
            held.update(batch & unread)
    state["pending"] = retained
    if held:
        reserve(state, sorted(held), tasks, "not_sent")
    reported = {tuple(item) for item in state["reported"]}
    reported = {item for item in reported if item in active or item in uncertain}
    state["reported"] = sorted(map(list, reported))
    reserved = {tuple(item) for pending in state["pending"] for item in pending["findings"]}
    new = sorted(active - reported - reserved)
    if not new:
        for pending in state["pending"]:
            if pending["outcome"] == "not_sent" and set(map(tuple, pending["findings"])) <= active:
                pending["outcome"] = "sending"
                return state, pending["event"]
        return state, None

    return state, reserve(state, new, tasks, "sending")


def reserve(state, findings, tasks, outcome):
    state["sequence"] += 1
    parent, generation = state["parent"], state["generation"]
    identity = json.dumps([parent, generation, state["sequence"]], separators=(",", ":"))
    event_id = "crew-wake-" + hashlib.sha256(identity.encode()).hexdigest()
    lines = [f"- {finding_text(target, reason, tasks)}" for target, reason in findings]
    event = {"threadId": parent, "generation": generation, "eventId": event_id,
             "prompt": "\n".join(lines) + "\n\n元の世代と対象を再確認してください。"}
    state["pending"].append({"outcome": outcome, "event": event, "findings": findings})
    return event


def finding_text(target, reason, tasks=()):
    source, task, reference = owner(target, tasks)
    if source == "scope":
        return f"監視対象を取得できません（{reason}）: {task}"
    if source in {"launch", "review"}:
        role = "ワーカー" if source == "launch" else "レビュアー"
        subject = f"{task}（{role}: {reference}）"
    elif source == "pr":
        subject = f"{task}（PR: {reference}）"
    else:
        subject = target

    kind, _, detail = reason.partition(":")
    descriptions = {
        "stalled": "進捗が60分以上確認できません",
        "failed": "turnが失敗しました",
        "interrupted": "turnが中断されました",
        "unavailable": "進捗を取得できません",
        "collection_unavailable": "監視対象を取得できません",
        "crew_pending": "Crewの操作に未確定の記録があります",
        "binding_unconfirmed": "委任の紐付けを確認できません",
        "delivery_unknown": "送達を確認できません",
        "coverage_unknown": "送達履歴の確認が途切れています",
        "ci_failed": "必須CIが失敗しました",
        "ci_unknown": "必須CIを判定できません",
        "pr_watch_unavailable": "PRの監視を確認できません",
        "pr_notice_pending": "PRの指摘が未処理です",
        "pr_unavailable": "PRを取得できません",
        "pr_conflict": "PRにコンフリクトがあります",
        "pr_closed": "PRがクローズされました",
        "pr_merged": "PRがマージされました",
        "review_unresolved": "未解決のレビュー指摘があります",
    }
    message = descriptions.get(kind, reason)
    if source == "pr":
        url = reference
        if detail == url:
            detail = ""
        elif detail.startswith(url + ":"):
            value = detail[len(url) + 1:]
            label = "指摘" if kind == "review_unresolved" else "対象版"
            detail = f"{label}: {value}"
    if detail:
        message += f"（{detail}）"
    return f"{message}: {subject}"


def settle(state, event_id, outcome):
    state = json.loads(json.dumps(state))
    pending = next((item for item in state["pending"] if item["event"]["eventId"] == event_id), None)
    if pending is None:
        raise ValueError("no event is pending")
    if outcome == "done":
        reported = {tuple(item) for item in state["reported"]}
        reported.update(map(tuple, pending["findings"]))
        state["reported"] = sorted(map(list, reported))
        state["pending"].remove(pending)
    elif outcome == "not_sent":
        pending["outcome"] = "not_sent"
    else:
        pending["outcome"] = "unknown"
    return state


def reconcile(state, receipts, observer, resolved):
    if state is None:
        return None
    source = f"observer:{observer}"
    explicit = {tuple(item) for item in resolved}
    for pending in list(state["pending"]):
        event_id = pending["event"]["eventId"]
        identity = (source, "event", event_id)
        matching = [item for item in receipts if isinstance(item, dict)
                    and (item.get("caller"), item.get("kind"), item.get("eventId")) == identity
                    and item.get("generation") == state["generation"]]
        if identity in explicit or any(item.get("outcome") == "done" for item in matching):
            state = settle(state, event_id, "done")
        elif any(item.get("outcome") == "not_sent" for item in matching):
            state = settle(state, event_id, "not_sent")
    return state
