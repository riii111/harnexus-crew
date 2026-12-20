from . import given as g
from . import recorded as r

ROWS = [
    g.case(
        "watch-dry-run-prs",
        r.result(
            0,
            stdout='{"prs":["a"]}\n',
            commands=[
                r.command(
                    "pr-wake", ["watch", "dry-run", "--pr", "a", "--pr", "https://github.com/o/r/pull/3"]
                )
            ],
        ),
        argv=["watch", "--dry-run", "--pr", "a", "--pr", "https://github.com/o/r/pull/3"],
        commands=g.stub("pr-wake", stdout='{"prs":["a"]}\n'),
    ),
    g.case(
        "watch-dry-run",
        r.result(0, stdout='{"prs":[]}\n', commands=[r.command("pr-wake", ["watch", "dry-run"])]),
        argv=["watch", "--dry-run"],
        commands=g.stub("pr-wake", stdout='{"prs":[]}\n'),
    ),
    g.case(
        "watch-engine-exit",
        r.result(
            1,
            stdout="engine output\n",
            stderr="harnexus-crew: <ROOT>/bin/pr-wake-engine watch exited with 4\n",
            commands=r.ENGINE,
        ),
        compare=g.EXACT,
        argv=["watch"],
        commands={"pr-wake": {}, "pr-wake-engine": {"stdout": "engine output\n", "exit": 4}},
    ),
    g.case(
        "watch-engine-missing-beside",
        r.failed("cannot run <ROOT>/nowhere/pr-wake-engine"),
        compare=g.EXACT,
        argv=["watch"],
        env={"HARNEXUS_CREW_PR_WAKE": "{{root}}/nowhere/pr-wake"},
        commands=g.stub("pr-wake"),
    ),
    g.case(
        "watch-engine-missing-pr-wake",
        r.failed(
            "pr-wake is not on PATH; install pr-wake, or set HARNEXUS_CREW_PR_WAKE to its absolute path"
        ),
        compare=g.EXACT,
        argv=["watch"],
    ),
    g.case(
        "watch-engine-relative-env",
        r.failed("HARNEXUS_CREW_PR_WAKE must be an absolute path"),
        compare=g.EXACT,
        argv=["watch"],
        env={"HARNEXUS_CREW_PR_WAKE": "pr-wake"},
        commands={"pr-wake": {}, "pr-wake-engine": {}},
    ),
    g.case(
        "watch-engine",
        r.result(
            0, stdout='engine output\n{"watch":"stopped"}\n', stderr="engine notice\n", commands=r.ENGINE
        ),
        compare=g.EXACT,
        argv=["watch"],
        commands={
            "pr-wake": {},
            "pr-wake-engine": {"stdout": "engine output\n", "stderr": "engine notice\n"},
        },
    ),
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
        r.failed("pr-wake watch sender failed with exit 2", commands=r.SENDER),
        argv=["watch", "--sender"],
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
        "watch-release",
        r.result(
            0,
            stdout=r.WATCHED,
            commands=[r.command("pr-wake", ["watch", "release", "https://github.com/o/r/pull/3"])],
        ),
        argv=["watch", "--release", "https://github.com/o/r/pull/3"],
        commands=g.WATCH_DETAILS,
    ),
    g.case(
        "watch-sender",
        r.result(0, stdout='{"sender":"ok"}\n', commands=r.SENDER),
        argv=["watch", "--sender"],
        commands=g.stub("pr-wake", stdout='{"sender":"ok"}\n'),
    ),
    g.case(
        "watch-status",
        r.result(0, stdout='{"watching":[],"n":1}\n', commands=r.PR_STATUS),
        argv=g.STATUS,
        commands=g.stub("pr-wake", stdout='{"watching":[],"n":1}\n'),
    ),
]
