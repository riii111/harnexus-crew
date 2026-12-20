from . import given as g
from . import recorded as r

ROWS = [
    g.resolve(
        "resolve-not-sent-adds-to-the-history",
        r.result(
            0,
            stdout='{"released":"create_thread","status":"refused"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/history.json": '[\n {\n  "threadId": "w1"\n },\n {\n  "status": "refused",\n  "tool": "create_thread",\n  "arguments": {\n   "prompt": "P",\n   "target": {\n    "type": "project",\n    "projectId": "project",\n    "environment": {\n     "type": "worktree"\n    }\n   },\n   "title": "Impl TR1",\n   "model": "claude-sonnet-5-5",\n   "thinking": "high"\n  },\n  "request": {\n   "taskId": "TR1",\n   "documentRefs": [\n    "https://example.com/task"\n   ],\n   "completionTarget": "draft_pr",\n   "projectId": "project"\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "threadId": "w2",\n  "reason": "again"\n }\n]'
            },
        ),
        argv=g.NOT_SENT,
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "again"}',
            "state/harnexus-crew/launch/6279de90d3447943/history.json": '[{"threadId": "w1"}]',
        },
    ),
    g.resolve(
        "resolve-not-sent-history-not-json",
        r.failed(
            "<ROOT>/state/harnexus-crew/launch/{{key:0}}/history.json is not valid JSON",
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/history.json": "x",
                "state/harnexus-crew/launch/{{key:0}}/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "again"}',
            },
        ),
        argv=g.NOT_SENT,
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "again"}',
            "state/harnexus-crew/launch/6279de90d3447943/history.json": "x",
        },
    ),
    g.resolve(
        "resolve-not-sent-keeps-the-refused-send",
        r.result(
            0,
            stdout='{"released":"create_thread","status":"refused"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/history.json": '[\n {\n  "status": "refused",\n  "tool": "create_thread",\n  "arguments": {\n   "prompt": "P",\n   "target": {\n    "type": "project",\n    "projectId": "project",\n    "environment": {\n     "type": "worktree"\n    }\n   },\n   "title": "Impl TR1",\n   "model": "claude-sonnet-5-5",\n   "thinking": "high"\n  },\n  "request": {\n   "taskId": "TR1",\n   "documentRefs": [\n    "https://example.com/task"\n   ],\n   "completionTarget": "draft_pr",\n   "projectId": "project"\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "threadId": "w1",\n  "reason": "quota"\n }\n]'
            },
        ),
        argv=g.NOT_SENT,
        files=g.REFUSED,
    ),
    g.resolve(
        "resolve-not-sent-releases",
        r.result(0, stdout='{"released":"create_thread","status":"unknown"}\n'),
        argv=g.NOT_SENT,
        files=g.PENDING_THREAD,
    ),
    g.resolve("resolve-nothing-pending", r.failed("nothing is pending"), argv=g.SENT, files=g.LAUNCH_FILES),
    g.resolve(
        "resolve-refused-in-cloud",
        r.failed(
            "resolve needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        argv=g.SENT,
        env={**g.CALLER, "CODEX_ENVIRONMENT_ID": "x"},
        files=g.LAUNCH_FILES,
    ),
    g.resolve(
        "resolve-review-not-sent-nothing-pending",
        r.failed("nothing is pending"),
        argv=["resolve", "--request", "review.json", "--not-sent"],
        env=g.WORKER,
        files=g.REVIEW_FILES,
        git=g.candidate_repository("{{home}}/.codex/worktrees/ab12/repo"),
    ),
    g.resolve(
        "resolve-review-nothing-pending",
        r.failed("nothing is pending"),
        argv=["resolve", "--request", "review.json", "--sent"],
        env=g.WORKER,
        files=g.REVIEW_FILES,
        git=g.candidate_repository("{{home}}/.codex/worktrees/ab12/repo"),
    ),
    g.resolve(
        "resolve-sent-after-send-message",
        r.result(
            0,
            stdout='{"tool":"send_message_to_thread","threadId":"w1","state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "send_message_to_thread",\n  "prompt": "P",\n  "expected": {\n   "model": null,\n   "effort": null\n  },\n  "actual": {\n   "model": null,\n   "effort": null\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": null\n }\n}'
            },
        ),
        argv=g.SENT,
        files={
            **g.LAUNCHED,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "send_message_to_thread", "arguments": {"prompt": "P", "threadId": "w1"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1"}',
        },
    ),
    g.resolve(
        "resolve-sent-bad-thread-id",
        r.failed(
            "--thread-id must be a confirmed chat ID without whitespace",
            files={
                "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}'
            },
        ),
        argv=["resolve", "--request", "launch.json", "--sent", "--thread-id", "a b"],
        files=g.PENDING_LAUNCH,
    ),
    g.resolve(
        "resolve-sent-empty-thread-id-is-none",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"w1","model":null,"effort":null,"expected":{"model":"claude-sonnet-5-5","effort":"high"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files=r.MANUAL_LAUNCH,
        ),
        argv=["resolve", "--request", "launch.json", "--sent", "--thread-id", ""],
        files=g.PENDING_THREAD,
    ),
    g.resolve(
        "resolve-sent-refused-first-turn",
        r.failed("a refused first turn never ran; use --not-sent", keys=r.LAUNCH_KEYS, files=r.REFUSED),
        argv=g.SENT,
        files=g.REFUSED,
    ),
    g.resolve(
        "resolve-sent-takes-the-recorded-thread",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"w1","model":null,"effort":null,"expected":{"model":"claude-sonnet-5-5","effort":"high"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files=r.MANUAL_LAUNCH,
        ),
        argv=g.SENT,
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "answer": {"outcome": "unknown", "model": "m", "effort": "e"}}',
        },
    ),
    g.resolve(
        "resolve-sent-with-thread-id",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"w9","model":null,"effort":null,"expected":{"model":"claude-sonnet-5-5","effort":"high"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w9",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "P",\n  "expected": {\n   "model": "claude-sonnet-5-5",\n   "effort": "high"\n  },\n  "actual": {\n   "model": null,\n   "effort": null\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": null\n }\n}'
            },
        ),
        argv=["resolve", "--request", "launch.json", "--sent", "--thread-id", "w9"],
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "unknown"}}',
        },
    ),
    g.resolve(
        "resolve-sent-without-a-thread",
        r.failed(
            "thread ID is unknown; check the App, then resolve --sent --thread-id",
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}'
            },
        ),
        argv=g.SENT,
        files=g.PENDING_LAUNCH,
    ),
]
