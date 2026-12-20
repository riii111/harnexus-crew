from . import given as g
from . import recorded as r

USAGE = {
    "launch": "  harnexus-crew launch --request REQUEST [--model MODEL] [--thinking THINKING] [--autonomy-generation ID] [--retry-refused]",
    "review": "  harnexus-crew review --request REQUEST [--model MODEL] [--thinking THINKING] [--update-base] [--recover discard] [--ask FILE] [--autonomy-generation ID] [--retry-refused]",
    "state": "  harnexus-crew state [--request REQUEST [--compact] | --parent THREAD --generation ID]",
    "resolve": "  harnexus-crew resolve --request REQUEST (--sent | --not-sent) [--thread-id THREAD_ID]",
    "name": "  harnexus-crew name --pr PR",
    "watch": "  harnexus-crew watch (--status | --link PR)",
    "monitor": "  harnexus-crew monitor (init | list | run | accept TASK_ID --worker THREAD_ID) --manifest FILE --state FILE [--actor ACTOR] [--all]",
    "environment": "  harnexus-crew environment",
    "check": "  harnexus-crew check",
}
ALL = "usage:\n" + "\n".join(USAGE.values()) + "\n"
FOOTER = "To report a bug, open an issue at https://github.com/riii111/taskctl/issues with the command you ran and its output.\n"
UNKNOWN = r.result(
    2,
    stderr=ALL
    + "harnexus-crew: expected a subcommand: launch, review, state, resolve, name, watch, monitor, environment, check\n",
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
for command in ["check", "environment", "launch", "name", "resolve", "review", "state", "watch"]:
    text = "usage:\n" + USAGE[command] + "\n" + FOOTER
    ROWS.append(g.help("help-" + command, r.result(0, stdout=text), argv=[command, "--help"]))
