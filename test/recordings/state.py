from . import given as g
from . import recorded as r

ROWS = [
    g.case("state-empty", r.result(0, stdout="{}\n"), argv=["state"], compare=g.EXACT),
    g.case(
        "state-invalid-json",
        r.failed(
            "<ROOT>/state/harnexus-crew/review/cccc/state.json is not valid JSON",
            files={"state/harnexus-crew/review/cccc/state.json": "{not json"},
        ),
        argv=["state"],
        files={"state/harnexus-crew/review/cccc/state.json": "{not json"},
        compare=g.EXACT,
    ),
    g.case(
        "state-kept-launch-and-review",
        r.result(
            0,
            stdout='{"<ROOT>/state/harnexus-crew/launch/6279de90d3447943/state.json":{"threadId":"w1","request":{"taskId":"TR1","documentRefs":["https://example.com/task"],"completionTarget":"draft_pr","projectId":"project"},"sent":{"tool":"create_thread","prompt":"タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](@SKILLS@/task-worker/SKILL.md)\\n","expected":{"model":"claude-sonnet-5-5","effort":"high"},"actual":{"model":"claude-sonnet-5-5","effort":"high"},"workspace":{"type":"project","projectId":"project","environment":{"type":"worktree"}},"answer":{"outcome":"done","threadId":"w1","model":"claude-sonnet-5-5","effort":"high"}}},"<ROOT>/state/harnexus-crew/review/d6efc365839bb319/pending.json":{"status":"unknown","tool":"send_message_to_thread","arguments":{"prompt":"[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...5455abba46706efa2a58a43a55b97e9d40eaa4ec\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n","threadId":"r1"},"candidate":{"taskId":"TR1","workerAI":"Codex","projectId":"project","checkout":"@ROOT@/app/codex/worktrees/ab12/checkout","baseBranch":"base","documentRefs":["https://example.com/task"],"prUrl":null,"workerChatId":"w1","head":"5455abba46706efa2a58a43a55b97e9d40eaa4ec","base":"af314261c610837f3606d61aa2dff1981debda94"},"workspace":"@ROOT@/app/codex/worktrees/ab12/checkout","threadId":"r1","answer":{"outcome":"unknown","error":"no answer: invalid JSON"}},"<ROOT>/state/harnexus-crew/review/d6efc365839bb319/state.json":{"reviewer":"r1","candidate":{"taskId":"TR1","workerAI":"Codex","projectId":"project","checkout":"@ROOT@/app/codex/worktrees/ab12/checkout","baseBranch":"base","documentRefs":["https://example.com/task"],"prUrl":null,"workerChatId":"w1","head":"a6bc63c9fd9d736a274586bb4a3989bc27297649","base":"af314261c610837f3606d61aa2dff1981debda94"},"sent":{"tool":"create_thread","prompt":"[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n","expected":{"model":"gpt-6.1-sol","effort":"medium"},"actual":{"model":"gpt-6.1-sol","effort":"medium"},"workspace":"@ROOT@/app/codex/worktrees/ab12/checkout","answer":{"outcome":"done","threadId":"r1","model":"gpt-6.1-sol","effort":"medium"}},"settings":{"requested":{"model":"gpt-6.1-sol","effort":"medium"},"actual":{"model":"gpt-6.1-sol","effort":"medium"}}}}\n',
            files={
                "state/harnexus-crew/launch/6279de90d3447943/state.json": '{\n  "threadId": "w1",\n  "request": {\n    "taskId": "TR1",\n    "documentRefs": ["https://example.com/task"],\n    "completionTarget": "draft_pr",\n    "projectId": "project"\n  },\n  "sent": {\n    "tool": "create_thread",\n    "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](@SKILLS@/task-worker/SKILL.md)\\n",\n    "expected": {\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    },\n    "actual": {\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    },\n    "workspace": {\n      "type": "project",\n      "projectId": "project",\n      "environment": {\n        "type": "worktree"\n      }\n    },\n    "answer": {\n      "outcome": "done",\n      "threadId": "w1",\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    }\n  }\n}\n',
                "state/harnexus-crew/review/d6efc365839bb319/state.json": '{\n  "reviewer": "r1",\n  "candidate": {\n    "taskId": "TR1",\n    "workerAI": "Codex",\n    "projectId": "project",\n    "checkout": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "baseBranch": "base",\n    "documentRefs": ["https://example.com/task"],\n    "prUrl": null,\n    "workerChatId": "w1",\n    "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n    "base": "af314261c610837f3606d61aa2dff1981debda94"\n  },\n  "sent": {\n    "tool": "create_thread",\n    "prompt": "[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n    "expected": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "actual": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "workspace": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "answer": {\n      "outcome": "done",\n      "threadId": "r1",\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    }\n  },\n  "settings": {\n    "requested": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "actual": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    }\n  }\n}\n',
                "state/harnexus-crew/review/d6efc365839bb319/pending.json": '{\n  "status": "unknown",\n  "tool": "send_message_to_thread",\n  "arguments": {\n    "prompt": "[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...5455abba46706efa2a58a43a55b97e9d40eaa4ec\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n    "threadId": "r1"\n  },\n  "candidate": {\n    "taskId": "TR1",\n    "workerAI": "Codex",\n    "projectId": "project",\n    "checkout": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "baseBranch": "base",\n    "documentRefs": ["https://example.com/task"],\n    "prUrl": null,\n    "workerChatId": "w1",\n    "head": "5455abba46706efa2a58a43a55b97e9d40eaa4ec",\n    "base": "af314261c610837f3606d61aa2dff1981debda94"\n  },\n  "workspace": "@ROOT@/app/codex/worktrees/ab12/checkout",\n  "threadId": "r1",\n  "answer": {\n    "outcome": "unknown",\n    "error": "no answer: invalid JSON"\n  }\n}\n',
            },
        ),
        argv=["state"],
        env={"HARNEXUS_EXECUTION_ENV": "local"},
        files={
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{\n  "threadId": "w1",\n  "request": {\n    "taskId": "TR1",\n    "documentRefs": ["https://example.com/task"],\n    "completionTarget": "draft_pr",\n    "projectId": "project"\n  },\n  "sent": {\n    "tool": "create_thread",\n    "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](@SKILLS@/task-worker/SKILL.md)\\n",\n    "expected": {\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    },\n    "actual": {\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    },\n    "workspace": {\n      "type": "project",\n      "projectId": "project",\n      "environment": {\n        "type": "worktree"\n      }\n    },\n    "answer": {\n      "outcome": "done",\n      "threadId": "w1",\n      "model": "claude-sonnet-5-5",\n      "effort": "high"\n    }\n  }\n}\n',
            "state/harnexus-crew/review/d6efc365839bb319/pending.json": '{\n  "status": "unknown",\n  "tool": "send_message_to_thread",\n  "arguments": {\n    "prompt": "[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...5455abba46706efa2a58a43a55b97e9d40eaa4ec\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n    "threadId": "r1"\n  },\n  "candidate": {\n    "taskId": "TR1",\n    "workerAI": "Codex",\n    "projectId": "project",\n    "checkout": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "baseBranch": "base",\n    "documentRefs": ["https://example.com/task"],\n    "prUrl": null,\n    "workerChatId": "w1",\n    "head": "5455abba46706efa2a58a43a55b97e9d40eaa4ec",\n    "base": "af314261c610837f3606d61aa2dff1981debda94"\n  },\n  "workspace": "@ROOT@/app/codex/worktrees/ab12/checkout",\n  "threadId": "r1",\n  "answer": {\n    "outcome": "unknown",\n    "error": "no answer: invalid JSON"\n  }\n}\n',
            "state/harnexus-crew/review/d6efc365839bb319/state.json": '{\n  "reviewer": "r1",\n  "candidate": {\n    "taskId": "TR1",\n    "workerAI": "Codex",\n    "projectId": "project",\n    "checkout": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "baseBranch": "base",\n    "documentRefs": ["https://example.com/task"],\n    "prUrl": null,\n    "workerChatId": "w1",\n    "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n    "base": "af314261c610837f3606d61aa2dff1981debda94"\n  },\n  "sent": {\n    "tool": "create_thread",\n    "prompt": "[$ai-code-review](@SKILLS@/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: @ROOT@/app/codex/worktrees/ab12/checkout\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](@SKILLS@/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](@SKILLS@/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n    "expected": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "actual": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "workspace": "@ROOT@/app/codex/worktrees/ab12/checkout",\n    "answer": {\n      "outcome": "done",\n      "threadId": "r1",\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    }\n  },\n  "settings": {\n    "requested": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    },\n    "actual": {\n      "model": "gpt-6.1-sol",\n      "effort": "medium"\n    }\n  }\n}\n',
        },
    ),
    g.case(
        "state-owned-kinds",
        r.result(
            0,
            stdout='{"<ROOT>/state/harnexus-crew/cloud-review/dddd/state.json":{"session":"s","escaped":"é😀\\n"},"<ROOT>/state/harnexus-crew/launch/.hidden/state.json":{"hidden":true},"<ROOT>/state/harnexus-crew/launch/B-upper/state.json":{"order":"upper"},"<ROOT>/state/harnexus-crew/launch/a-lower/state.json":{"order":"lower"},"<ROOT>/state/harnexus-crew/launch/aaaa/state.json":{"threadId":"t1","request":{"taskId":"A"}},"<ROOT>/state/harnexus-crew/launch/bbbb/pending.json":{"tool":"create_thread","id":"x"},"<ROOT>/state/harnexus-crew/launch/bbbb/state.json":{"threadId":"t2","n":1.5,"big":9007199254740993},"<ROOT>/state/harnexus-crew/launch/gggg/.json":{"name":"only the extension"},"<ROOT>/state/harnexus-crew/launch/😀/state.json":{"order":"astral"},"<ROOT>/state/harnexus-crew/launch/～/state.json":{"order":"fullwidth tilde"},"<ROOT>/state/harnexus-crew/review/cccc/state.json":{"reviewer":"r1","candidate":{"head":"h"},"extra":{"b":1,"a":[1,2,{"z":null}]}}}\n',
            files={
                "state/harnexus-crew/launch/.hidden/state.json": '{"hidden":true}',
                "state/harnexus-crew/launch/B-upper/state.json": '{"order":"upper"}',
                "state/harnexus-crew/launch/a-lower/state.json": '{"order":"lower"}',
                "state/harnexus-crew/launch/gggg/.json": '{"name":"only the extension"}',
                "state/harnexus-crew/launch/～/state.json": '{"order":"fullwidth tilde"}',
                "state/harnexus-crew/launch/bbbb/state.json": '{"threadId":"t2","n":1.50,"big":9007199254740993}',
                "state/harnexus-crew/launch/bbbb/pending.json": '{"tool":"create_thread","id":"x"}',
                "state/harnexus-crew/launch/aaaa/state.json": '{"threadId":"t1","request":{"taskId":"A"}}\n',
                "state/harnexus-crew/launch/aaaa/notes.txt": "not state\n",
                "state/harnexus-crew/launch/😀/state.json": '{"order":"astral"}',
                "state/harnexus-crew/launch/loose-file.json": '{"not":"under a key"}',
                "state/harnexus-crew/review/cccc/state.json": '{"reviewer":"r1","candidate":{"head":"h"},"extra":{"b":1,"a":[1,2,{"z":null}]}}',
                "state/harnexus-crew/cloud-review/dddd/state.json": '{"session":"s","escaped":"\\u00e9\\ud83d\\ude00\\n"}',
                "state/harnexus-crew/cloud-review/dddd/state.json.bak": "{}",
                "state/harnexus-crew/other-kind/ffff/state.json": '{"owner":"nobody"}',
                "state/harnexus-crew/watch/eeee/state.json": '{"owner":"pr-wake"}',
            },
        ),
        argv=["state"],
        files={
            "state/harnexus-crew/launch/aaaa/state.json": '{"threadId":"t1","request":{"taskId":"A"}}\n',
            "state/harnexus-crew/launch/aaaa/notes.txt": "not state\n",
            "state/harnexus-crew/launch/bbbb/state.json": '{"threadId":"t2","n":1.50,"big":9007199254740993}',
            "state/harnexus-crew/launch/bbbb/pending.json": '{"tool":"create_thread","id":"x"}',
            "state/harnexus-crew/review/cccc/state.json": '{"reviewer":"r1","candidate":{"head":"h"},"extra":{"b":1,"a":[1,2,{"z":null}]}}',
            "state/harnexus-crew/cloud-review/dddd/state.json": '{"session":"s","escaped":"\\u00e9\\ud83d\\ude00\\n"}',
            "state/harnexus-crew/cloud-review/dddd/state.json.bak": "{}",
            "state/harnexus-crew/watch/eeee/state.json": '{"owner":"pr-wake"}',
            "state/harnexus-crew/other-kind/ffff/state.json": '{"owner":"nobody"}',
            "state/harnexus-crew/launch/loose-file.json": '{"not":"under a key"}',
            "state/harnexus-crew/launch/.hidden/state.json": '{"hidden":true}',
            "state/harnexus-crew/launch/B-upper/state.json": '{"order":"upper"}',
            "state/harnexus-crew/launch/a-lower/state.json": '{"order":"lower"}',
            "state/harnexus-crew/launch/😀/state.json": '{"order":"astral"}',
            "state/harnexus-crew/launch/～/state.json": '{"order":"fullwidth tilde"}',
            "state/harnexus-crew/launch/gggg/.json": '{"name":"only the extension"}',
        },
        compare=g.EXACT,
    ),
    g.state(
        "state-request-file-is-not-a-request",
        r.failed("request must be a JSON object"),
        files={**g.CONFIG, "work/launch.json": "[]"},
    ),
    g.state(
        "state-request-launch-empty",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":null,"requested":{"model":null,"effort":null},"actual":{"model":null,"effort":null},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":null,"refusedThreadIds":[]}\n',
            keys=r.LAUNCH_KEYS,
        ),
        files=g.LAUNCH_FILES,
    ),
    g.state(
        "state-request-launch-existing",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":"w1","requested":{"model":"claude-sonnet-5-5","effort":"high"},"actual":{"model":"claude-sonnet-5-5","effort":"high"},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":"P","refusedThreadIds":["r1",null,null]}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
                "state/harnexus-crew/launch/{{key:0}}/history.json": '[{"threadId": "r1"}, 3, {"x": 1}]',
            },
        ),
        files={
            **g.LAUNCHED,
            "state/harnexus-crew/launch/6279de90d3447943/history.json": '[{"threadId": "r1"}, 3, {"x": 1}]',
        },
    ),
    g.state(
        "state-request-launch-kept-settings",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":"w1","requested":{"model":"a","effort":null},"actual":{"model":null,"effort":"b"},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":"P","refusedThreadIds":[]}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}, "settings": {"requested": {"model": "a"}, "actual": {"effort": "b"}}}'
            },
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}, "settings": {"requested": {"model": "a"}, "actual": {"effort": "b"}}}',
        },
    ),
    g.state(
        "state-request-launch-old-state-keeps-settings-in-create",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":"w1","requested":{"model":"m","effort":"e"},"actual":{"model":"m2","effort":null},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":"P","refusedThreadIds":[]}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "m", "effort": "e"}, "actual": {"model": "m2", "effort": null}}}'
            },
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "m", "effort": "e"}, "actual": {"model": "m2", "effort": null}}}',
        },
    ),
    g.state(
        "state-request-launch-with-pending",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":"w1","requested":{"model":"claude-sonnet-5-5","effort":"high"},"actual":{"model":"claude-sonnet-5-5","effort":"high"},"pending":"refused","pendingThreadId":"w2","statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":"P","refusedThreadIds":[]}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
                "state/harnexus-crew/launch/{{key:0}}/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "quota"}',
            },
        ),
        files={
            **g.LAUNCHED,
            "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "quota"}',
        },
    ),
    g.state(
        "state-request-refused-in-cloud",
        r.failed(
            "state --request needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        env={**g.CALLER, "CODEX_ENVIRONMENT_ID": "x"},
        files=g.LAUNCH_FILES,
    ),
    g.state(
        "state-request-review-empty",
        r.result(
            0,
            stdout='{"kind":"review","reviewerThreadId":null,"workerThreadId":"w1","base":null,"head":null,"baseBranch":null,"prUrl":null,"pendingHead":null,"requested":{"model":null,"effort":null},"actual":{"model":null,"effort":null},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/review/{{key:0}}/state.json","prompt":null,"refusedThreadIds":[],"returnDelivery":{"status":"not_applicable","reason":"no_request"}}\n',
            keys=r.REVIEW_KEYS,
        ),
        argv=["state", "--request", "review.json"],
        env=g.WORKER,
        files=g.REVIEW_FILES,
        git=g.candidate_repository("{{home}}/.codex/worktrees/ab12/repo"),
    ),
    g.state(
        "state-request-review-needs-a-thread",
        r.failed("CODEX_THREAD_ID is not set; run harnexus-crew from a thread"),
        argv=["state", "--request", "review.json"],
        env=g.SOCKET,
        files=g.REVIEW_FILES,
        git=g.candidate_repository("{{home}}/.codex/worktrees/ab12/repo"),
    ),
    g.state(
        "state-request-send-message-state-has-no-settings",
        r.result(
            0,
            stdout='{"kind":"launch","taskId":"TR1","workerThreadId":"w1","requested":{"model":null,"effort":null},"actual":{"model":null,"effort":null},"pending":null,"pendingThreadId":null,"statePath":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json","prompt":"P","refusedThreadIds":[]}\n',
            keys=r.LAUNCH_KEYS,
            files={
                "state/harnexus-crew/launch/{{key:0}}/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "send_message_to_thread", "prompt": "P", "expected": {"model": null, "effort": null}, "actual": {"model": null, "effort": null}}}'
            },
        ),
        files={
            **g.LAUNCH_FILES,
            "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "send_message_to_thread", "prompt": "P", "expected": {"model": null, "effort": null}, "actual": {"model": null, "effort": null}}}',
        },
    ),
]
