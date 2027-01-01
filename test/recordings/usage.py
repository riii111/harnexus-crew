from . import given as g
from . import recorded as r

USAGE = {
    "launch": "  harnexus-crew launch --request REQUEST [--model MODEL] [--thinking THINKING] [--autonomy-generation ID] [--retry-refused]",
    "review": "  harnexus-crew review --request REQUEST [--model MODEL] [--thinking THINKING] [--update-base] [--recover discard] [--ask FILE] [--autonomy-generation ID] [--retry-refused] [--replace-return EVENT]",
    "review-record": "  harnexus-crew review-record --request REQUEST --event ID [--review-event ID] --finding ID --base SHA --head SHA --decision accepted|rejected|deferred|unknown --resolution resolved|unresolved|unknown\n    For structured reviews, obtain the return ID from state --request and pass it as --review-event; keep the original finding ID, return ID, base and head for later updates. Before the next review, register undecided findings with unknown.\n    Use a new event ID for each change; retry with the same ID and fields. Use unknown for missing values.",
    "review-status": "  harnexus-crew review-status (--task TASK | --task-id ID) --worker THREAD --head SHA [--pr URL]",
    "reports": "  harnexus-crew reports [--parent THREAD --generation ID [--task-id ID [--draft-candidates]]]",
    "draft-measurements": "  harnexus-crew draft-measurements --parent THREAD --generation ID",
    "report-write": "  harnexus-crew report-write --input JSON",
    "report-patch": "  harnexus-crew report-patch --input JSON [--retry]",
    "state": "  harnexus-crew state [--request REQUEST [--compact] | --issue OWNER/REPO#123 | --parent THREAD --generation ID]",
    "resolve": "  harnexus-crew resolve --request REQUEST (--sent | --not-sent) [--thread-id THREAD_ID]",
    "name": "  harnexus-crew name --pr PR",
    "watch": "  harnexus-crew watch (--status | --link PR)",
    "monitor": "  harnexus-crew monitor (init | list [--compact] | run | accept TASK_ID --worker THREAD_ID | reserve-delivery --input FILE | record-delivery --input FILE | list-deliveries [--input FILE]) --manifest FILE --state FILE [--actor ACTOR] [--all]",
    "bind-observer": "  harnexus-crew bind-observer --generation ID",
    "dispatch-state": "  harnexus-crew dispatch-state ITEM",
    "dispatch-purpose": "  harnexus-crew dispatch-purpose",
    "dispatch-check": "  harnexus-crew dispatch-check",
    "environment": "  harnexus-crew environment",
    "check": "  harnexus-crew check",
    "record-rework": "  harnexus-crew record-rework --input JSONL",
    "codex-cloud-worker": "  harnexus-crew codex-cloud-worker (get | prepare | cancel | attach) OWNER/REPO TASK_ID [THREAD_ID]",
}
ALL = "usage:\n" + "\n".join(USAGE.values()) + "\n"
FOOTER = "To report a bug, open an issue at https://github.com/riii111/taskctl/issues with the command you ran and its output.\n"
UNKNOWN = r.result(
    2,
    stderr=ALL
    + "harnexus-crew: expected a subcommand: launch, review, review-record, review-status, reports, draft-measurements, report-write, report-patch, state, resolve, name, watch, monitor, bind-observer, dispatch-state, dispatch-purpose, dispatch-check, environment, check, record-rework, codex-cloud-worker\n",
)

ROWS = [
    g.help("help", r.result(0, stdout=ALL + FOOTER), argv=["--help"]),
    g.help("usage-no-subcommand", UNKNOWN, argv=[]),
    g.help("usage-unknown-subcommand", UNKNOWN, argv=["bogus"]),
    g.help(
        "usage-launch-missing-request",
        r.result(2, stderr="usage:\n" + USAGE["launch"] + "\nharnexus-crew: --request is required\n"),
        argv=["launch"],
    ),
]
for command in ["check", "environment", "launch", "name", "resolve", "review", "review-record", "reports", "draft-measurements", "report-write", "report-patch", "state", "watch"]:
    text = "usage:\n" + USAGE[command] + "\n" + FOOTER
    ROWS.append(g.help("help-" + command, r.result(0, stdout=text), argv=[command, "--help"]))
