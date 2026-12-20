from . import given as g
from . import recorded as r

ROWS = [
    g.launch(
        "launch-answer-extras-are-kept",
        r.result(
            0,
            stdout=r.WORKER_OK,
            keys=r.LAUNCH_KEYS,
            requests=r.CREATE_WORKER,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "expected": {\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  },\n  "actual": {\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": {\n   "outcome": "done",\n   "threadId": "w1",\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh",\n   "extra": {\n    "b": 1,\n    "a": [\n     1,\n     null\n    ]\n   }\n  }\n }\n}'
            },
        ),
        bridge=[
            g.reply(
                "create_thread",
                "done",
                threadId="w1",
                model="gpt-6.1-terra",
                effort="xhigh",
                extra={"b": 1, "a": [1, None]},
            )
        ],
    ),
    g.launch(
        "launch-blocked-by-refused-odd-settings",
        r.launch_pending(
            "thread w1 refused its first turn: expected 1, actual null; fix the model, then resolve --not-sent",
            '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "expected": 1, "actual": null}',
            requests=[],
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "expected": 1, "actual": null}',
        },
    ),
    g.launch(
        "launch-blocked-by-refused-reason",
        r.launch_pending(
            "the bridge refused the first turn of thread w1: quota; fix the cause, then resolve --not-sent",
            '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "reason": "quota"}',
            requests=[],
        ),
        files=g.REFUSED,
    ),
    g.launch(
        "launch-blocked-by-refused-settings",
        r.launch_pending(
            "thread w1 refused its first turn: asked for model b instead of a and did not say which effort (expected high); fix the model, then resolve --not-sent",
            '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "expected": {"model": "a", "effort": "high"}, "actual": {"model": "b", "effort": null}}',
            requests=[],
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "expected": {"model": "a", "effort": "high"}, "actual": {"model": "b", "effort": null}}',
        },
    ),
    g.launch(
        "launch-blocked-by-sending-record",
        r.launch_pending(
            "previous create_thread ended as sending; never resend. Ask the user to check the App, then run resolve --sent or --not-sent",
            '{"status": "sending", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}',
            requests=[],
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "sending", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}',
        },
    ),
    g.launch(
        "launch-blocked-by-unknown-send",
        r.launch_pending(
            "previous create_thread ended as unknown; never resend. Ask the user to check the App, then run resolve --sent or --not-sent",
            '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "answer": {"outcome": "unknown"}}',
            requests=[],
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "answer": {"outcome": "unknown"}}',
        },
    ),
    g.launch("launch-creates-worker", r.CREATED_WORKER, bridge=g.WORKER_CREATED),
    g.launch(
        "launch-done-with-numeric-thread-holds-the-record",
        r.launch_pending(
            "threadId must be a nonempty single-line string",
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": 7,\n "answer": {\n  "outcome": "done",\n  "threadId": 7\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "done", threadId=7)],
    ),
    g.launch(
        "launch-done-with-unusable-thread-holds-the-record",
        r.launch_pending(
            "threadId must be a confirmed chat ID without whitespace",
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": "w 1",\n "answer": {\n  "outcome": "done",\n  "threadId": "w 1"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "done", threadId="w 1")],
    ),
    g.launch(
        "launch-done-without-thread-holds-the-record",
        r.launch_pending(
            "thread ID is unknown; check the App, then resolve --sent --thread-id",
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": null,\n "answer": {\n  "outcome": "done"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "done")],
    ),
    g.launch(
        "launch-dropped-connection-holds-the-record",
        r.launch_pending(
            'create_thread result is unknown ({"outcome":"unknown","error":"no answer: answer without outcome"}); never resend. Ask the user to check the App',
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": null,\n "answer": {\n  "outcome": "unknown",\n  "error": "no answer: answer without outcome"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[{"match": {"tool": "create_thread"}, "answer": "drop"}],
    ),
    g.launch(
        "launch-empty-model-and-thinking-are-defaults",
        r.CREATED_WORKER,
        argv=["launch", "--request", "launch.json", "--model", "", "--thinking", ""],
        bridge=g.WORKER_CREATED,
    ),
    g.launch(
        "launch-empty-state-counts-as-none",
        r.CREATED_WORKER,
        files={**g.LAUNCH_FILES, "state/harnexus-crew/launch/6279de90d3447943/state.json": "{}"},
        bridge=g.WORKER_CREATED,
    ),
    g.launch(
        "launch-existing-worker-after-rename",
        r.result(
            0,
            stdout='{"existing":"w1","state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
            },
        ),
        files={
            **g.CONFIG,
            "work/launch.json": '{"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project", "displayName": "New name"}',
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
        },
    ),
    g.launch(
        "launch-existing-worker-different-request",
        r.failed(
            "TR1 already has worker w1 launched with a different request",
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
            },
        ),
        files={
            **g.CONFIG,
            "work/launch.json": '{"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "merge", "projectId": "project"}',
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
        },
    ),
    g.launch(
        "launch-existing-worker",
        r.result(
            0,
            stdout='{"existing":"w1","state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
            },
        ),
        files=g.LAUNCHED,
    ),
    g.launch(
        "launch-first-turn-refused",
        r.launch_pending(
            "the bridge refused the first turn of thread w1: quota; fix the cause, then resolve --not-sent",
            '{\n "status": "refused",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": "w1",\n "answer": {\n  "outcome": "first_turn_refused",\n  "threadId": "w1",\n  "reason": "quota"\n },\n "reason": "quota"\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "first_turn_refused", threadId="w1", reason="quota")],
    ),
    g.launch(
        "launch-lost-answer-holds-the-record",
        r.launch_pending(
            'create_thread result is unknown ({"outcome":"unknown","error":"timed out"}); never resend. Ask the user to check the App',
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": null,\n "answer": {\n  "outcome": "unknown",\n  "error": "timed out"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "unknown", error="timed out")],
    ),
    g.launch(
        "launch-model-mismatch-odd-settings",
        r.launch_pending(
            "thread w1 refused its first turn: expected x, actual 3; fix the model, then resolve --not-sent",
            '{\n "status": "refused",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": "w1",\n "answer": {\n  "outcome": "model_mismatch",\n  "threadId": "w1",\n  "expected": "x",\n  "actual": 3\n },\n "expected": "x",\n "actual": 3\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "model_mismatch", threadId="w1", expected="x", actual=3)],
    ),
    g.launch(
        "launch-model-mismatch",
        r.launch_pending(
            "thread w1 refused its first turn: asked for model other instead of gpt-6.1-terra; fix the model, then resolve --not-sent",
            '{\n "status": "refused",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": "w1",\n "answer": {\n  "outcome": "model_mismatch",\n  "threadId": "w1",\n  "expected": {\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  },\n  "actual": {\n   "model": "other",\n   "effort": "xhigh"\n  }\n },\n "expected": {\n  "model": "gpt-6.1-terra",\n  "effort": "xhigh"\n },\n "actual": {\n  "model": "other",\n  "effort": "xhigh"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[
            g.reply(
                "create_thread",
                "model_mismatch",
                threadId="w1",
                expected={"model": "gpt-6.1-terra", "effort": "xhigh"},
                actual={"model": "other", "effort": "xhigh"},
            )
        ],
    ),
    g.launch(
        "launch-model-thinking-branch-name",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"w1","model":"claude-opus-5-5","effort":"low","expected":{"model":"claude-opus-5-5","effort":"low"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            requests=[
                '{"version":1,"threadId":"caller","tool":"create_thread","arguments":{"prompt":"タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n","target":{"type":"project","projectId":"project","environment":{"type":"worktree","startingState":{"type":"branch","branchName":"feat/start"}}},"title":"Impl｜Named task","model":"claude-opus-5-5","thinking":"low"}}'
            ],
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project",\n  "startingBranch": "feat/start",\n  "displayName": "Named task"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "expected": {\n   "model": "claude-opus-5-5",\n   "effort": "low"\n  },\n  "actual": {\n   "model": "claude-opus-5-5",\n   "effort": "low"\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree",\n    "startingState": {\n     "type": "branch",\n     "branchName": "feat/start"\n    }\n   }\n  },\n  "answer": {\n   "outcome": "done",\n   "threadId": "w1",\n   "model": "claude-opus-5-5",\n   "effort": "low"\n  }\n }\n}'
            },
        ),
        argv=["launch", "--request", "launch.json", "--model", "claude-opus-5-5", "--thinking", "low"],
        files={
            **g.CONFIG,
            "work/launch.json": '{"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project", "startingBranch": "feat/start", "displayName": "Named task"}',
        },
        bridge=[g.reply("create_thread", "done", threadId="w1", model="claude-opus-5-5", effort="low")],
    ),
    g.launch(
        "launch-needs-a-thread",
        r.failed("CODEX_THREAD_ID is not set; run harnexus-crew from a thread"),
        env=g.SOCKET,
    ),
    g.launch(
        "launch-not-sent-releases-the-record",
        r.failed(
            'create_thread was not sent: {"outcome":"not_sent","error":"no bridge"}', requests=r.CREATE_WORKER
        ),
        bridge=[g.reply("create_thread", "not_sent", error="no bridge")],
    ),
    g.launch(
        "launch-refused-in-cloud",
        r.failed(
            "launch needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        env={**g.CALLER, "HARNEXUS_EXECUTION_ENV": "cloud"},
    ),
    g.launch(
        "launch-rejected-is-not-sent",
        r.failed('create_thread was not sent: {"outcome":"rejected","error":"no"}', requests=r.CREATE_WORKER),
        bridge=[g.reply("create_thread", "rejected", error="no")],
    ),
    g.launch(
        "launch-request-invalid",
        r.failed(
            "taskId must start with a letter, digit, _ or # and contain only letters, digits and _ . # / : -"
        ),
        files={
            **g.CONFIG,
            "work/launch.json": '{"taskId": "bad id", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}',
        },
    ),
    g.launch(
        "launch-request-missing-file",
        r.failed("cannot read absent.json (ENOENT)"),
        argv=["launch", "--request", "absent.json"],
    ),
    g.launch(
        "launch-state-not-an-object",
        r.failed(
            "<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json does not hold a JSON object",
            keys=r.LAUNCH_KEYS,
            files={"state/harnexus-crew/launch/{{key:0}}/state.json": "[1]"},
        ),
        files={**g.LAUNCH_FILES, "state/harnexus-crew/launch/6279de90d3447943/state.json": "[1]"},
    ),
    g.launch(
        "launch-state-not-json",
        r.failed(
            "<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json is not valid JSON",
            keys=r.LAUNCH_KEYS,
            files={"state/harnexus-crew/launch/{{key:0}}/state.json": "{"},
        ),
        files={**g.LAUNCH_FILES, "state/harnexus-crew/launch/6279de90d3447943/state.json": "{"},
    ),
    g.launch(
        "launch-t3-creates-worker",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"t3-w1","model":"gpt-6.1-terra","effort":null,"expected":{"model":"gpt-6.1-terra","effort":null},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n',
            keys=r.LAUNCH_KEYS,
            commands=[
                r.command(
                    "t3",
                    [
                        "thread",
                        "start",
                        "project",
                        "-",
                        "--title",
                        "Impl TR1",
                        "--provider",
                        "codex",
                        "--model",
                        "gpt-6.1-terra",
                        "--worktree",
                        "HEAD",
                        "--json",
                    ],
                    "タスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\n進めてよい範囲: draft_pr\n\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\n\n\n起動元のチャット（T3 Code）: t3-caller\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\n",
                ),
                r.command("t3", ["thread", "show", "t3-w1", "--messages", "0", "--json"]),
            ],
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "t3-w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（T3 Code）: t3-caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "expected": {\n   "model": "gpt-6.1-terra",\n   "effort": null\n  },\n  "actual": {\n   "model": "gpt-6.1-terra",\n   "effort": null\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": {\n   "outcome": "done",\n   "threadId": "t3-w1",\n   "model": "gpt-6.1-terra",\n   "effort": null\n  }\n }\n}'
            },
        ),
        env={"T3CODE_THREAD_ID": "t3-caller"},
        commands=g.stub("t3", stdout='{"threadId":"t3-w1","thread":{"model":"gpt-6.1-terra"}}\n'),
    ),
    g.launch(
        "launch-t3-refuses-thinking",
        r.failed(
            'create_thread was not sent: {"outcome":"unsupported","error":"T3 Code\'s t3 CLI cannot set a thinking level; leave out --thinking, and set it in T3 Code instead"}'
        ),
        argv=["launch", "--request", "launch.json", "--thinking", "high"],
        env={"T3CODE_THREAD_ID": "t3-caller"},
    ),
    g.launch(
        "launch-unknown-outcome-name-holds-the-record",
        r.launch_pending(
            'create_thread result is unknown ({"outcome":"queued","threadId":"w1"}); never resend. Ask the user to check the App',
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "title": "Impl TR1",\n  "model": "gpt-6.1-terra",\n  "thinking": "xhigh"\n },\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "workspace": {\n  "type": "project",\n  "projectId": "project",\n  "environment": {\n   "type": "worktree"\n  }\n },\n "threadId": "w1",\n "answer": {\n  "outcome": "queued",\n  "threadId": "w1"\n }\n}',
            requests=r.CREATE_WORKER,
        ),
        bridge=[g.reply("create_thread", "queued", threadId="w1")],
    ),
]
