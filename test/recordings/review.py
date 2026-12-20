from . import given as g
from . import recorded as r

ROWS = [
    g.review(
        "review-ask-is-for-cloud", r.failed("--ask applies to review only in a cloud session"), argv=g.ASK
    ),
    g.review(
        "review-base-branch-missing",
        r.failed(
            "fatal: Needed a single revision; harnexus-crew never fetches, so fetch any missing commit in the worktree"
        ),
        files=g.review_files(baseBranch="nope"),
    ),
    g.review(
        "review-base-is-not-a-branch",
        r.failed("baseBranch must name a local or remote branch"),
        files=g.review_files(baseBranch="t1"),
        git=g.candidate_repository("{{home}}/.codex/worktrees/ab12/repo")
        + [["-C", "{{home}}/.codex/worktrees/ab12/repo", "tag", "t1"]],
    ),
    g.review(
        "review-checkout-outside-the-worktrees",
        r.failed(
            "checkout must be the top level of a worker worktree <ROOT>/home/.codex/worktrees/<id>/<name>"
        ),
        files=g.review_files(checkout="{{work}}/repo"),
        git=g.candidate_repository("{{work}}/repo"),
    ),
    g.review("review-creates-reviewer", r.CREATED_REVIEW, bridge=g.REVIEW_CREATED),
    g.review(
        "review-done-without-thread-holds-the-record",
        r.review_pending(
            "thread ID is unknown; check the App, then resolve --sent --thread-id",
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "p-review",\n   "environment": {\n    "type": "local"\n   }\n  },\n  "title": "Review TR1",\n  "model": "gpt-6.2-sol",\n  "thinking": "high"\n },\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n "threadId": null,\n "answer": {\n  "outcome": "done"\n }\n}',
            requests=r.CREATE_REVIEW,
        ),
        bridge=[g.PROJECTS, g.reply("create_thread", "done")],
    ),
    g.review(
        "review-empty-model-and-thinking-are-defaults",
        r.CREATED_REVIEW,
        argv=["review", "--request", "review.json", "--model", "", "--thinking", ""],
        bridge=g.REVIEW_CREATED,
    ),
    g.review(
        "review-first-turn-refused",
        r.review_pending(
            "the bridge refused the first turn of thread r1: quota; fix the cause, then resolve --not-sent",
            '{\n "status": "refused",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "p-review",\n   "environment": {\n    "type": "local"\n   }\n  },\n  "title": "Review TR1",\n  "model": "gpt-6.2-sol",\n  "thinking": "high"\n },\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n "threadId": "r1",\n "answer": {\n  "outcome": "first_turn_refused",\n  "threadId": "r1",\n  "reason": "quota"\n },\n "reason": "quota"\n}',
            requests=r.CREATE_REVIEW,
        ),
        bridge=[g.PROJECTS, g.reply("create_thread", "first_turn_refused", threadId="r1", reason="quota")],
    ),
    g.review(
        "review-list-projects-fails",
        r.failed('list_projects failed: {"outcome":"rejected","error":"no"}', requests=r.PROJECTS),
        bridge=[g.reply("list_projects", "rejected", error="no")],
    ),
    g.review(
        "review-lost-answer-holds-the-record",
        r.review_pending(
            'create_thread result is unknown ({"outcome":"unknown","error":"timed out"}); never resend. Ask the user to check the App',
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "p-review",\n   "environment": {\n    "type": "local"\n   }\n  },\n  "title": "Review TR1",\n  "model": "gpt-6.2-sol",\n  "thinking": "high"\n },\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n "threadId": null,\n "answer": {\n  "outcome": "unknown",\n  "error": "timed out"\n }\n}',
            requests=r.CREATE_REVIEW,
        ),
        bridge=[g.PROJECTS, g.reply("create_thread", "unknown", error="timed out")],
    ),
    g.review(
        "review-model-and-thinking",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"r1","model":"gpt-6.1-pro","effort":"high","expected":{"model":"gpt-6.1-pro","effort":"high"},"state":"<ROOT>/state/harnexus-crew/review/{{key:0}}/state.json"}\n',
            keys=r.REVIEW_KEYS,
            requests=[
                '{"version":1,"threadId":"w1","tool":"list_projects","arguments":{}}',
                '{"version":1,"threadId":"w1","tool":"create_thread","arguments":{"prompt":"[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n","target":{"type":"project","projectId":"p-review","environment":{"type":"local"}},"title":"Review TR1","model":"gpt-6.1-pro","thinking":"high"}}',
            ],
            files={
                "state/harnexus-crew/review/{{key:0}}/state.json": '{\n "reviewer": "r1",\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "expected": {\n   "model": "gpt-6.1-pro",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.1-pro",\n   "effort": "high"\n  },\n  "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "answer": {\n   "outcome": "done",\n   "threadId": "r1",\n   "model": "gpt-6.1-pro",\n   "effort": "high"\n  }\n },\n "settings": {\n  "requested": {\n   "model": "gpt-6.1-pro",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.1-pro",\n   "effort": "high"\n  }\n }\n}'
            },
        ),
        argv=["review", "--request", "review.json", "--model", "gpt-6.1-pro", "--thinking", "high"],
        bridge=[
            g.PROJECTS,
            g.reply("create_thread", "done", threadId="r1", model="gpt-6.1-pro", effort="high"),
        ],
    ),
    g.review(
        "review-model-mismatch",
        r.review_pending(
            "thread r1 refused its first turn: asked for model other instead of gpt-6.2-sol and did not say which effort (expected high); fix the model, then resolve --not-sent",
            '{\n "status": "refused",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "p-review",\n   "environment": {\n    "type": "local"\n   }\n  },\n  "title": "Review TR1",\n  "model": "gpt-6.2-sol",\n  "thinking": "high"\n },\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n "threadId": "r1",\n "answer": {\n  "outcome": "model_mismatch",\n  "threadId": "r1",\n  "expected": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "other",\n   "effort": null\n  }\n },\n "expected": {\n  "model": "gpt-6.2-sol",\n  "effort": "high"\n },\n "actual": {\n  "model": "other",\n  "effort": null\n }\n}',
            requests=r.CREATE_REVIEW,
        ),
        bridge=[
            g.PROJECTS,
            g.reply(
                "create_thread",
                "model_mismatch",
                threadId="r1",
                expected={"model": "gpt-6.2-sol", "effort": "high"},
                actual={"model": "other", "effort": None},
            ),
        ],
    ),
    g.review(
        "review-names-the-task-by-display-name",
        r.result(
            0,
            stdout=r.REVIEW_OK,
            keys=r.REVIEW_KEYS,
            requests=[
                '{"version":1,"threadId":"w1","tool":"list_projects","arguments":{}}',
                '{"version":1,"threadId":"w1","tool":"create_thread","arguments":{"prompt":"[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: https://github.com/o/r/pull/3\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n","target":{"type":"project","projectId":"p-review","environment":{"type":"local"}},"title":"Review｜Named task","model":"gpt-6.2-sol","thinking":"high"}}',
            ],
            files={
                "state/harnexus-crew/review/{{key:0}}/state.json": '{\n "reviewer": "r1",\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": "https://github.com/o/r/pull/3",\n  "displayName": "Named task",\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: https://github.com/o/r/pull/3\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "expected": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "answer": {\n   "outcome": "done",\n   "threadId": "r1",\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  }\n },\n "settings": {\n  "requested": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  }\n }\n}'
            },
        ),
        files=g.review_files(prUrl="https://github.com/o/r/pull/3", displayName="Named task"),
        bridge=g.REVIEW_CREATED,
    ),
    g.review(
        "review-needs-a-thread",
        r.failed("CODEX_THREAD_ID is not set; run harnexus-crew from a thread"),
        env=g.SOCKET,
    ),
    g.review(
        "review-not-sent-releases-the-record",
        r.failed('create_thread was not sent: {"outcome":"not_sent","error":"no"}', requests=r.CREATE_REVIEW),
        bridge=[g.PROJECTS, g.reply("create_thread", "not_sent", error="no")],
    ),
    g.review(
        "review-project-not-added",
        r.failed(
            "add <ROOT>/home/review-home to the Codex app as a project, so reviewers run there instead of in a worktree of their own",
            requests=r.PROJECTS,
        ),
        bridge=[
            g.reply(
                "list_projects",
                "done",
                result={"projects": [{"projectId": "p-other", "path": "{{home}}/elsewhere"}, {"path": 3}, 4]},
            )
        ],
    ),
    g.review(
        "review-recover-is-for-cloud",
        r.failed("--recover applies to review only in a cloud session"),
        argv=["review", "--request", "review.json", "--recover", "discard"],
    ),
    g.review(
        "review-refused-in-cloud",
        r.failed(
            "review needs the Codex App and is unavailable in Cloud. Cloud cannot create or resume other tasks or threads from here; PR notifications are not built for Cloud, so check the PR with gh"
        ),
        env={**g.WORKER, "HARNEXUS_EXECUTION_ENV": "cloud"},
    ),
    g.review(
        "review-request-missing-file",
        r.failed("cannot read absent.json (ENOENT)"),
        argv=["review", "--request", "absent.json"],
    ),
    g.review(
        "review-t3-checkout-in-the-codex-worktrees",
        r.failed("checkout must be the top level of a worker worktree <ROOT>/home/.t3/worktrees/<id>/<name>"),
        env=g.T3_WORKER,
    ),
    g.review(
        "review-t3-creates-reviewer",
        r.result(
            0,
            stdout='{"tool":"create_thread","threadId":"t3-r1","model":"gpt-6.2-sol","effort":null,"expected":{"model":"gpt-6.2-sol","effort":null},"state":"<ROOT>/state/harnexus-crew/review/{{key:0}}/state.json"}\n',
            keys=[{"text": "<ROOT>/home/.t3/worktrees/ab12/repo\nw1", "length": 16}],
            commands=[
                r.command(
                    "t3",
                    [
                        "thread",
                        "start",
                        "<ROOT>/home/review-home",
                        "-",
                        "--title",
                        "Review TR1",
                        "--provider",
                        "codex",
                        "--model",
                        "gpt-6.2-sol",
                        "--json",
                    ],
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: w1\nworkerの作業ディレクトリ: <ROOT>/home/.t3/worktrees/ab12/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-T3.md)に従ってください。\n",
                ),
                r.command("t3", ["thread", "show", "t3-r1", "--messages", "0", "--json"]),
            ],
            files={
                "state/harnexus-crew/review/{{key:0}}/state.json": '{\n "reviewer": "t3-r1",\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.t3/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.t3/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-T3.md)に従ってください。\\n",\n  "expected": {\n   "model": "gpt-6.2-sol",\n   "effort": null\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": null\n  },\n  "workspace": "<ROOT>/home/.t3/worktrees/ab12/repo",\n  "answer": {\n   "outcome": "done",\n   "threadId": "t3-r1",\n   "model": "gpt-6.2-sol",\n   "effort": null\n  }\n },\n "settings": {\n  "requested": {\n   "model": "gpt-6.2-sol",\n   "effort": null\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": null\n  }\n }\n}'
            },
        ),
        env=g.T3_WORKER,
        files=g.T3_REVIEW,
        git=g.candidate_repository("{{home}}/.t3/worktrees/ab12/repo"),
        commands=g.stub("t3", stdout='{"threadId":"t3-r1","thread":{"model":"gpt-6.2-sol"}}\n'),
    ),
    g.case(
        "review-t3-refuses-thinking",
        r.failed(
            'create_thread was not sent: {"outcome":"unsupported","error":"T3 Code\'s t3 CLI cannot set a thinking level; leave out --thinking, and set it in T3 Code instead"}'
        ),
        argv=["review", "--request", "review.json", "--thinking", "high"],
        env=g.T3_WORKER,
        seed=g.SKILLS,
        files=g.T3_REVIEW,
        git=g.candidate_repository("{{home}}/.t3/worktrees/ab12/repo"),
    ),
    g.review(
        "review-worker-chat-id-differs",
        r.failed("workerChatId in the request must equal CODEX_THREAD_ID"),
        files=g.review_files(workerChatId="other"),
    ),
    g.review(
        "review-worker-chat-id-in-request",
        r.CREATED_REVIEW,
        files=g.review_files(workerChatId="w1"),
        bridge=g.REVIEW_CREATED,
    ),
    g.review(
        "review-worker-reviewing-itself-holds-the-record",
        r.review_pending(
            "a worker cannot review itself",
            '{\n "status": "unknown",\n "tool": "create_thread",\n "arguments": {\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "target": {\n   "type": "project",\n   "projectId": "p-review",\n   "environment": {\n    "type": "local"\n   }\n  },\n  "title": "Review TR1",\n  "model": "gpt-6.2-sol",\n  "thinking": "high"\n },\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n "threadId": "w1",\n "answer": {\n  "outcome": "done",\n  "threadId": "w1",\n  "model": "gpt-6.2-sol",\n  "effort": "high"\n }\n}',
            requests=r.CREATE_REVIEW,
        ),
        bridge=[
            g.PROJECTS,
            g.reply("create_thread", "done", threadId="w1", model="gpt-6.2-sol", effort="high"),
        ],
    ),
]
