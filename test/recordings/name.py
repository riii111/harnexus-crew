from . import given as g
from . import recorded as r

ROWS = [
    g.name(
        "name-autonomous-worker-leaves-another-chats-pr",
        r.renamed(
            '{"threadId":"w1","title":"Impl TR1 PR#3","watched":null,"skipped":"watched_by_another_chat","watchedBy":"other","warning":"https://github.com/o/r/pull/3 is already watched for chat other, so it was left as it is"}\n',
            commands=r.PR_STATUS,
        ),
        env={**g.WORKER, "FAKE_AUTONOMOUS_WORKER": "w1"},
        bridge=g.NAMED,
        commands=g.stub(
            "pr-wake",
            stdout='{"sender":"s","prs":[{"pr":"https://github.com/o/r/pull/3","worker":"other","status":"watching"}]}\n',
        ),
    ),
    g.name(
        "name-autonomous-worker-links-its-own-pr",
        r.renamed(
            r.NAMED,
            commands=[
                r.command("pr-wake", ["watch", "status", "--json"]),
                r.command("pr-wake", ["watch", "link", "https://github.com/o/r/pull/3"]),
                r.command("pr-wake", ["watch", "status", "--json"]),
            ],
        ),
        env={**g.WORKER, "FAKE_AUTONOMOUS_WORKER": "w1"},
        bridge=g.NAMED,
        commands=g.stub(
            "pr-wake",
            stdout='{"threadId":"w1","watched":"https://github.com/o/r/pull/3","sender":"s","prs":[{"pr":"https://github.com/o/r/pull/3","worker":"w1","status":"draft"}]}\n',
        ),
    ),
    g.name(
        "name-keeps-the-title-of-a-chat-no-launch-started",
        r.result(
            0,
            stdout='{"threadId":"caller","title":null,"watched":"https://github.com/o/r/pull/3"}\n',
            commands=r.LINK_PR,
        ),
        env=g.CALLER,
        files=g.LAUNCH_FILES,
        bridge=[],
    ),
    g.name(
        "name-link-failure",
        r.failed(
            "pr-wake watch link https://github.com/o/r/pull/3 failed with exit 1: boom",
            commands=r.LINK_PR,
            files=r.EXISTING,
        ),
        bridge=[],
        commands=g.stub("pr-wake", stderr="boom", exit=1),
    ),
    g.name("name-links-and-renames", r.renamed(r.NAMED, commands=r.LINK_PR), bridge=g.NAMED),
    g.case(
        "name-needs-a-thread",
        r.failed("CODEX_THREAD_ID is not set; run harnexus-crew from a thread"),
        argv=g.NAME,
        env=g.SOCKET,
        seed=g.SKILLS,
        files=g.LAUNCH_FILES,
    ),
    g.case(
        "name-other-host-url-is-not-linkable",
        r.failed(
            "https://example.com/o/r/pull/3 is not watched: the PR watch needs the URL https://github.com/<owner>/<repo>/pull/<number>",
            files=r.EXISTING,
        ),
        argv=["name", "--pr", "https://example.com/o/r/pull/3"],
        env=g.WORKER,
        seed=g.SKILLS,
        files=g.LAUNCHED,
    ),
    g.name(
        "name-other-workers-launch-is-not-this-chat",
        r.result(
            0,
            stdout='{"threadId":"caller","title":null,"watched":"https://github.com/o/r/pull/3"}\n',
            commands=r.LINK_PR,
            files={
                "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "other", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
            },
        ),
        env=g.CALLER,
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "other", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
        },
        bridge=[],
    ),
    g.name(
        "name-pr-wake-warning-is-passed-on",
        r.renamed(
            '{"threadId":"w1","title":"Impl TR1 PR#3","watched":"https://github.com/o/r/pull/3","warning":"nothing can send to w1"}\n',
            commands=r.LINK_PR,
        ),
        bridge=g.NAMED,
        commands=g.stub(
            "pr-wake",
            stdout='{"watched":"https://github.com/o/r/pull/3","warning":"nothing can send to w1"}\n',
        ),
    ),
    g.case(
        "name-refused-in-cloud",
        r.failed(
            "name needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        argv=["name", "--pr", "3"],
        env={**g.CALLER, "HARNEXUS_EXECUTION_ENV": "cloud"},
        seed=g.SKILLS,
        files=g.LAUNCH_FILES,
    ),
    g.name(
        "name-rename-lost-still-watched",
        r.renamed(
            '{"threadId":"w1","title":null,"watched":"https://github.com/o/r/pull/3","renameError":"name_thread was not applied: {\\"outcome\\":\\"unknown\\",\\"error\\":\\"no answer: answer without outcome\\"}"}\n',
            commands=r.LINK_PR,
        ),
        bridge=[{"match": {"tool": "name_thread"}, "answer": "drop"}],
    ),
    g.name(
        "name-rename-not-applied-still-watched",
        r.renamed(
            '{"threadId":"w1","title":null,"watched":"https://github.com/o/r/pull/3","renameError":"name_thread was not applied: {\\"outcome\\":\\"rejected\\",\\"error\\":\\"no\\"}"}\n',
            commands=r.LINK_PR,
        ),
        bridge=[g.reply("name_thread", "rejected", error="no")],
    ),
    g.name(
        "name-skips-an-unreadable-launch-state",
        r.result(
            0,
            stdout=r.NAMED,
            requests=r.RENAME,
            commands=r.LINK_PR,
            files={**r.EXISTING, "state/harnexus-crew/launch/0000000000000000/state.json": "{"},
        ),
        files={**g.LAUNCHED, "state/harnexus-crew/launch/0000000000000000/state.json": "{"},
        bridge=g.NAMED,
    ),
    g.name(
        "name-t3-does-not-rename",
        r.result(
            0,
            stdout='{"threadId":"w1","title":null,"watched":"https://github.com/o/r/pull/3"}\n',
            commands=r.LINK_PR,
            files=r.EXISTING,
        ),
        env=g.T3_WORKER,
    ),
    g.name(
        "name-titles-by-display-name",
        r.result(
            0,
            stdout='{"threadId":"w1","title":"Impl｜Named task PR#3","watched":"https://github.com/o/r/pull/3"}\n',
            requests=[
                '{"version":1,"threadId":"w1","tool":"name_thread","arguments":{"name":"Impl｜Named task PR#3"}}'
            ],
            commands=r.LINK_PR,
            files={
                "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project", "displayName": "Named task"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
            },
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project", "displayName": "Named task"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
        },
        bridge=g.NAMED,
    ),
    g.name(
        "name-url-with-tab-and-query",
        r.renamed(
            r.NAMED,
            commands=[r.command("pr-wake", ["watch", "link", "https://github.com/o/r/pull/3/files?x=y#z"])],
        ),
        argv=["name", "--pr", "https://github.com/o/r/pull/3/files?x=y#z"],
        bridge=g.NAMED,
    ),
]
