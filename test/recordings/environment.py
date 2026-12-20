from . import given as g
from . import recorded as r

ROWS = [
    g.case(
        "environment-detects-t3-before-codex",
        r.result(
            0,
            stdout='{"environment":"local","source":"T3CODE_THREAD_ID","app":"t3","note":"T3 Code sets T3CODE_THREAD_ID for its agents and the commands they run"}\n',
        ),
        argv=["environment"],
        env={"T3CODE_THREAD_ID": "caller", "CODEX_THREAD_ID": "fallback"},
        compare=g.EXACT,
    ),
    g.case(
        "environment-socket-accepted",
        r.result(
            0,
            stdout='{"environment":"local","source":"harnexus-socket","app":"codex","note":"the harnexus call socket accepted a connection"}\n',
            requests=[""],
        ),
        argv=["environment"],
        env=g.SOCKET,
        bridge=[{"answer": "silent"}],
        compare=g.EXACT,
    ),
    g.case(
        "environment-undeclared",
        r.result(
            0,
            stdout='{"environment":"unknown","source":"none","note":"no HARNEXUS_EXECUTION_ENV, no CODEX_ENVIRONMENT_ID, no CLAUDE_CODE_REMOTE=true and no harnexus call socket; set HARNEXUS_EXECUTION_ENV=cloud|local"}\n',
        ),
        argv=["environment"],
        compare=g.EXACT,
    ),
]
