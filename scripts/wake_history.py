"""Track uncertain receipts even after they leave the bounded history window."""


def observe(previous, receipts, *, generation, reconciled, resolved):
    if not isinstance(receipts, list) or not isinstance(reconciled, str) or not reconciled:
        raise ValueError("history or reconciliation is unavailable")
    previous = previous or {"window": [], "unknown": [], "gap": False, "reconciled": None}
    current = {}
    for item in receipts:
        if not isinstance(item, dict) or item.get("generation") != generation:
            continue
        identity = (item.get("caller"), item.get("kind"), item.get("eventId"))
        if not all(isinstance(part, str) and part for part in identity):
            raise ValueError("invalid receipt identity")
        if not isinstance(item.get("outcome"), str):
            raise ValueError("invalid receipt outcome")
        current[identity] = item["outcome"]

    previous_window = {tuple(item) for item in previous["window"]}
    gap = previous["gap"]
    if len(receipts) >= 200 and not (previous_window & set(current)):
        gap = True
    if reconciled != previous["reconciled"]:
        gap = False

    unknown = {tuple(item) for item in previous["unknown"]}
    for identity, outcome in current.items():
        if outcome in {"pending", "unknown"}:
            unknown.add(identity)
        elif outcome in {"done", "not_sent"}:
            unknown.discard(identity)
    resolved = {tuple(item) for item in resolved}
    unknown -= resolved
    next_state = {"window": sorted(map(list, current)), "unknown": sorted(map(list, unknown)),
                  "gap": gap, "reconciled": reconciled}
    findings = [("receipt:" + ":".join(item), "delivery_unknown") for item in sorted(unknown)]
    if gap:
        findings.append(("history", "coverage_unknown"))
    return next_state, findings
