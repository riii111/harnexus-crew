from . import given as g
from . import recorded as r

ROWS = [
    g.case(
        "watch-in-cloud",
        r.failed(
            "watch needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        argv=g.STATUS,
        env={"HARNEXUS_EXECUTION_ENV": "cloud"},
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-link-not-github",
        r.failed(
            "https://example.com/o/r/pull/3 is not watched: the PR watch needs the URL https://github.com/<owner>/<repo>/pull/<number>"
        ),
        argv=["watch", "--link", "https://example.com/o/r/pull/3"],
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-link",
        r.result(
            0,
            stdout=r.WATCHED,
            commands=[r.command("pr-wake", ["watch", "link", "https://github.com/o/r/pull/3/files?x=y"])],
        ),
        argv=["watch", "--link", "https://github.com/o/r/pull/3/files?x=y"],
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-pr-wake-empty",
        r.failed("pr-wake watch status --json printed no JSON object", commands=r.PR_STATUS),
        argv=g.STATUS,
        commands=g.stub("pr-wake"),
    ),
    g.case(
        "watch-pr-wake-env-absolute",
        r.result(
            0, stdout='{"from":"env"}\n', commands=[r.command("custom-wake", ["watch", "status", "--json"])]
        ),
        argv=g.STATUS,
        env={"HARNEXUS_CREW_PR_WAKE": "{{root}}/bin/custom-wake"},
        commands={"pr-wake": {"stdout": '{"from":"path"}\n'}, "custom-wake": {"stdout": '{"from":"env"}\n'}},
    ),
    g.case(
        "watch-pr-wake-env-empty",
        r.result(0, stdout=r.WATCHED, commands=r.PR_STATUS),
        argv=g.STATUS,
        env={"HARNEXUS_CREW_PR_WAKE": ""},
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-pr-wake-env-missing-file",
        r.failed(
            "cannot run <ROOT>/nowhere/pr-wake; install pr-wake, or set HARNEXUS_CREW_PR_WAKE to its absolute path"
        ),
        argv=g.STATUS,
        env={"HARNEXUS_CREW_PR_WAKE": "{{root}}/nowhere/pr-wake"},
    ),
    g.case(
        "watch-pr-wake-exit-silent",
        r.failed("pr-wake watch status --json failed with exit 2", commands=r.PR_STATUS),
        argv=g.STATUS,
        commands=g.stub("pr-wake", exit=2),
    ),
    g.case(
        "watch-pr-wake-exit",
        r.failed("pr-wake watch status --json failed with exit 3: denied", commands=r.PR_STATUS),
        argv=g.STATUS,
        commands=g.stub("pr-wake", stdout='{"ignored":true}\n', stderr="  denied \n", exit=3),
    ),
    g.case(
        "watch-pr-wake-missing",
        r.failed("cannot run pr-wake; install pr-wake, or set HARNEXUS_CREW_PR_WAKE to its absolute path"),
        argv=g.STATUS,
    ),
    g.case(
        "watch-pr-wake-relative-env",
        r.failed("HARNEXUS_CREW_PR_WAKE must be an absolute path"),
        argv=g.STATUS,
        env={"HARNEXUS_CREW_PR_WAKE": "bin/pr-wake"},
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-status",
        r.result(0, stdout='{"watching":[],"n":1}\n', commands=r.PR_STATUS),
        argv=g.STATUS,
        commands=g.stub("pr-wake", stdout='{"watching":[],"n":1}\n'),
    ),
]
