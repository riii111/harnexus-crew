from . import given as g
from . import recorded as r

ROWS = [
    g.cloud(
        "cloud-answer-chat-not-opened",
        r.failed(
            "cloud_open chat_not_opened (never resend; check the app): the session runs",
            requests=r.OPEN_CLOUD,
        ),
        bridge=[g.reply("cloud_open", "chat_not_opened", message="the session runs")],
    ),
    g.cloud(
        "cloud-answer-done-with-a-list-result",
        r.failed(
            'cloud_open done (never resend; check the app): {"outcome":"done","result":[1]}',
            requests=r.OPEN_CLOUD,
        ),
        bridge=[g.reply("cloud_open", "done", result=[1])],
    ),
    g.cloud(
        "cloud-answer-done-with-null-result",
        r.failed("cloud_open done (never resend; check the app): m", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "done", result=None, message="m")],
    ),
    g.cloud(
        "cloud-answer-done-without-result",
        r.failed('cloud_open done (never resend; check the app): {"outcome":"done"}', requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "done")],
    ),
    g.cloud(
        "cloud-answer-invalid",
        r.failed("cloud_open invalid (nothing was sent): bad link", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "invalid", message=None, error="bad link")],
    ),
    g.cloud(
        "cloud-answer-no-message-or-error",
        r.failed(
            'cloud_open rejected (nothing was sent): {"outcome":"rejected","detail":"x"}',
            requests=r.OPEN_CLOUD,
        ),
        bridge=[g.reply("cloud_open", "rejected", detail="x")],
    ),
    g.cloud(
        "cloud-answer-not-sent",
        r.failed("cloud_open not_sent (nothing was sent): no socket", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "not_sent", error="no socket")],
    ),
    g.cloud(
        "cloud-answer-numeric-message",
        r.failed("cloud_open rejected (nothing was sent): 5", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "rejected", message=5)],
    ),
    g.cloud(
        "cloud-answer-rejected",
        r.failed("cloud_open rejected (nothing was sent): no project", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "rejected", message="no project")],
    ),
    g.cloud(
        "cloud-answer-unknown-outcome-name",
        r.failed("cloud_open queued (never resend; check the app): later", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "queued", message="later")],
    ),
    g.cloud(
        "cloud-answer-unknown-with-message",
        r.failed("cloud_open unknown (never resend; check the app): no answer", requests=r.OPEN_CLOUD),
        bridge=[g.reply("cloud_open", "unknown", message="no answer")],
    ),
    g.cloud(
        "cloud-dropped-connection",
        r.failed(
            "cloud_open unknown (never resend; check the app): no answer: answer without outcome",
            requests=r.OPEN_CLOUD,
        ),
        bridge=[{"match": {"tool": "cloud_open"}, "answer": "drop"}],
    ),
    g.cloud(
        "cloud-empty-values-are-sent",
        r.result(
            0,
            stdout=r.CLOUD_OK,
            requests=[
                '{"version":1,"threadId":"w1","tool":"cloud_open","arguments":{"cwd":"<ROOT>/work","link":"","projectId":"p","title":"","model":"","thinking":""}}'
            ],
        ),
        argv=["cloud", "--link", "", "--title", "", "--model", "", "--thinking", "", "--project", "p"],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-link-opens-the-chat",
        r.result(
            0,
            stdout=r.CLOUD_OK,
            requests=[
                '{"version":1,"threadId":"w1","tool":"cloud_open","arguments":{"cwd":"<ROOT>/work","link":"https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt","projectId":"project","title":"README","model":"claude-opus-5-5","thinking":"high"}}'
            ],
        ),
        argv=[
            "cloud",
            "--link",
            "https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt",
            "--project",
            "project",
            "--title",
            "README",
            "--model",
            "claude-opus-5-5",
            "--thinking",
            "high",
        ],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-link-sends-only-the-working-directory-and-link",
        r.result(0, stdout=r.CLOUD_OK, requests=r.OPEN_CLOUD),
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-needs-a-thread",
        r.failed("CODEX_THREAD_ID is not set; run harnexus-crew from a thread"),
        env={**g.SOCKET, "CODEX_THREAD_ID": ""},
    ),
    g.cloud(
        "cloud-project-is-blank",
        r.failed("--project must be a nonempty single-line string"),
        argv=["cloud", "--link", "session_01NfjPqrDm5ZNRA1m484J4Kt", "--project", " "],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-project-is-not-a-single-line",
        r.failed("--project must be a nonempty single-line string"),
        argv=["cloud", "--link", "session_01NfjPqrDm5ZNRA1m484J4Kt", "--project", "a\nb"],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-is-a-directory",
        r.failed("cannot read ."),
        argv=["cloud", "--prompt-file", "."],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-is-blank",
        r.failed("the prompt file is empty"),
        argv=g.PROMPT,
        files={"work/prompt.md": "\ufeff \n"},
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-is-empty",
        r.failed("the prompt file is empty"),
        argv=g.PROMPT,
        files={"work/prompt.md": " \n\u3000\n"},
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-is-missing",
        r.failed("cannot read absent.md (ENOENT)"),
        argv=["cloud", "--prompt-file", "absent.md"],
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-is-sent-as-it-is",
        r.result(
            0,
            stdout=r.CLOUD_OK,
            requests=[
                '{"version":1,"threadId":"w1","tool":"cloud_open","arguments":{"cwd":"<ROOT>/work","prompt":"\\n  先頭と末尾の空白\\r\\n\xa0\\n"}}'
            ],
        ),
        argv=g.PROMPT,
        files={"work/prompt.md": "\n  先頭と末尾の空白\r\n\xa0\n"},
        bridge=g.OPENED,
    ),
    g.cloud(
        "cloud-prompt-file-starts-a-session",
        r.result(
            0,
            stdout='{"threadId":"cloud-chat","cloudSessionId":"session_01NfjPqrDm5ZNRA1m484J4Kt","url":"https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt","alreadyLinked":true}\n',
            requests=[
                '{"version":1,"threadId":"w1","tool":"cloud_open","arguments":{"cwd":"<ROOT>/work","prompt":"README を要約して\\n"}}'
            ],
        ),
        argv=g.PROMPT,
        files={"work/prompt.md": "README を要約して\n"},
        bridge=[
            g.reply(
                "cloud_open",
                "done",
                result={
                    "threadId": "cloud-chat",
                    "cloudSessionId": "session_01NfjPqrDm5ZNRA1m484J4Kt",
                    "url": "https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt",
                    "alreadyLinked": True,
                },
            )
        ],
    ),
    g.cloud(
        "cloud-refused-in-claude-cloud",
        r.failed(
            "cloud needs the Codex App and is unavailable in Cloud. In a Claude Code cloud session, start a worker as a new cloud session with create_session, and follow its PR with subscribe_pr_activity from that session"
        ),
        env={**g.WORKER, "CLAUDE_CODE_REMOTE": "true"},
    ),
    g.cloud(
        "cloud-refused-in-cloud",
        r.failed(
            "cloud needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        env={**g.WORKER, "HARNEXUS_EXECUTION_ENV": "cloud"},
    ),
    g.case(
        "cloud-refused-in-t3-before-checking-the-project",
        r.failed(
            "cloud needs the Codex App and is unavailable in T3 Code. Open a Cloud session from the Codex App instead"
        ),
        argv=["cloud", "--link", "session_01NfjPqrDm5ZNRA1m484J4Kt", "--project", "a\nb"],
        env={**g.WORKER, "T3CODE_THREAD_ID": "t1"},
    ),
    g.cloud(
        "cloud-thread-id-is-not-a-single-line",
        r.failed("CODEX_THREAD_ID must be a nonempty single-line string"),
        env={**g.SOCKET, "CODEX_THREAD_ID": "a\nb"},
    ),
]
