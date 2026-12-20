from . import given as g
from . import recorded as r

ROWS = [
    g.cloud_review(
        "cloud-review-answer-is-the-last-message",
        r.cloud_reviewed(r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"item.completed","item":{"type":"agent_message","text":"判定: 修正必要"}}\n{"type":"item.completed","item":{"type":"reasoning","text":"ignored"}}\n{"type":"item.completed","item":{"type":"agent_message","text":"判定: LGTM"}}\n{"type":"item.completed","item":{"type":"agent_message","text":7}}',
        ),
    ),
    g.cloud_review(
        "cloud-review-answer-without-a-thread",
        r.failed("codex answered without naming its thread", commands=r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-ask-file-is-empty",
        r.failed("the --ask file is empty"),
        argv=g.ASK,
        files={**g.REMOTE_FILES, "work/q.md": " \n\u3000\n"},
        commands=g.CODEX_ANSWER,
    ),
    g.cloud_review(
        "cloud-review-ask-file-is-missing",
        r.failed("cannot read absent.md (ENOENT)"),
        argv=["review", "--request", "review.json", "--ask", "absent.md"],
        commands=g.CODEX_ANSWER,
    ),
    g.cloud_review(
        "cloud-review-ask-without-a-reviewer",
        r.failed("this task has no reviewer yet; run review first"),
        argv=g.ASK,
        files=g.QUESTION,
        commands=g.CODEX_ANSWER,
    ),
    g.cloud_review(
        "cloud-review-base-branch-is-missing",
        r.failed(
            "fatal: Needed a single revision; harnexus-crew never fetches, so fetch any missing commit in the worktree"
        ),
        files=g.cloud_files(baseBranch="absent"),
    ),
    g.cloud_review(
        "cloud-review-checkout-is-not-a-repository-top-level",
        r.failed(
            "fatal: not a git repository (or any of the parent directories): .git; harnexus-crew never fetches, so fetch any missing commit in the worktree"
        ),
        files=g.cloud_files(checkout="{{home}}"),
    ),
    g.cloud_review(
        "cloud-review-checkout-is-relative",
        r.failed("checkout must be the absolute path of a repository's top level"),
        files=g.cloud_files(checkout="repo"),
    ),
    g.cloud_review(
        "cloud-review-codex-bin-from-env",
        r.cloud_reviewed(
            [
                r.command(
                    "custom-codex",
                    r.CODEX_ARGS,
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ]
        ),
        env={**g.REMOTE, "HARNEXUS_CODEX_BIN": "{{root}}/bin/custom-codex"},
        commands={
            "codex": {"exit": 1},
            "custom-codex": {
                "stdout": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'
            },
        },
    ),
    g.cloud_review(
        "cloud-review-codex-cloud-starts",
        r.cloud_reviewed(
            r.RUN_REMOTE_CODEX,
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Codex",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "codex-worker",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        env={
            "CLAUDE_CODE_REMOTE": "",
            "CLAUDE_CODE_SESSION_ID": "worker-session",
            "CODEX_ENVIRONMENT_ID": "env-1",
            "CODEX_THREAD_ID": "codex-worker",
        },
        files=g.REMOTE_CODEX,
    ),
    g.case(
        "cloud-review-codex-is-not-installed",
        r.failed("cannot run codex (ENOENT)"),
        argv=g.REVIEW,
        env=g.REMOTE,
        seed=g.SKILLS,
        files=g.REMOTE_FILES,
        git=g.candidate_repository("{{home}}/repo"),
    ),
    g.cloud_review(
        "cloud-review-document-ref-is-a-file",
        r.cloud_reviewed(
            [
                r.command(
                    "codex",
                    r.CODEX_ARGS,
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- <ROOT>/work/review.json\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ],
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "<ROOT>/work/review.json"\n  ],\n  "prUrl": null,\n  "workerChatId": "worker-session",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        files=g.cloud_files(documentRefs=["{{work}}/review.json"]),
    ),
    g.cloud_review(
        "cloud-review-exit-code-fails-the-review",
        r.failed("codex did not review (exit 3): boom", commands=r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
            stderr="boom\n",
            exit=3,
        ),
    ),
    g.cloud_review(
        "cloud-review-explicit-cloud-codex-starts",
        r.cloud_reviewed(
            r.RUN_REMOTE_CODEX,
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Codex",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "codex-worker",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        env={
            **g.REMOTE,
            "HARNEXUS_EXECUTION_ENV": "cloud",
            "CODEX_ENVIRONMENT_ID": "env-1",
            "CODEX_THREAD_ID": "codex-worker",
        },
        files=g.REMOTE_CODEX,
    ),
    g.cloud_review(
        "cloud-review-first-head",
        r.cloud_reviewed(
            r.RUN_CODEX,
            stdout='{"status":"completed","verdict":"LGTM","taskId":"example","base":"af314261c610837f3606d61aa2dff1981debda94","head":"a6bc63c9fd9d736a274586bb4a3989bc27297649","reviewer":"01a18d52-e03a-74c1-a50e-4e697b47172b","answer":"判定: LGTM\\n対象: …","state":"<ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/state.json"}\n',
        ),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM\\n対象: …"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-in-app-environment-refuses-ask",
        r.failed("--ask applies to review only in a cloud session"),
        argv=g.ASK,
        env={
            "CLAUDE_CODE_REMOTE": "",
            "CLAUDE_CODE_SESSION_ID": "worker-session",
            "HARNEXUS_EXECUTION_ENV": "local",
            "CODEX_THREAD_ID": "w1",
        },
        files=g.QUESTION,
        commands=g.CODEX_ANSWER,
    ),
    g.cloud_review(
        "cloud-review-kill-grace-is-invalid",
        r.failed("HARNEXUS_REVIEW_KILL_GRACE_MS must be a positive number of milliseconds"),
        env={**g.REMOTE, "HARNEXUS_REVIEW_KILL_GRACE_MS": "0"},
    ),
    g.cloud_review(
        "cloud-review-later-thread-id-wins",
        r.cloud_reviewed(r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172c"}\n{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"item.completed","item":{"type":"agent_message","text":"判定: LGTM"}}',
        ),
    ),
    g.cloud_review(
        "cloud-review-model-and-thinking",
        r.cloud_reviewed(
            [
                r.command(
                    "codex",
                    [
                        "exec",
                        "--json",
                        "--sandbox",
                        "read-only",
                        "-C",
                        "<ROOT>/home/repo",
                        "-m",
                        "gpt-x",
                        "-c",
                        'model_reasoning_effort="high"',
                        "-",
                    ],
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ],
            stdout='{"status":"completed","verdict":"修正必要","taskId":"example","base":"af314261c610837f3606d61aa2dff1981debda94","head":"a6bc63c9fd9d736a274586bb4a3989bc27297649","reviewer":"01a18d52-e03a-74c1-a50e-4e697b47172b","answer":"判定: 修正必要\\n","state":"<ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/state.json"}\n',
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "worker-session",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "修正必要",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        argv=["review", "--request", "review.json", "--model", "gpt-x", "--thinking", "high"],
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: 修正必要\\n"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-no-verdict-line",
        r.cloud_reviewed(
            r.RUN_CODEX,
            stdout='{"status":"completed","verdict":null,"taskId":"example","base":"af314261c610837f3606d61aa2dff1981debda94","head":"a6bc63c9fd9d736a274586bb4a3989bc27297649","reviewer":"01a18d52-e03a-74c1-a50e-4e697b47172b","answer":"指摘はありません","state":"<ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/state.json"}\n',
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "worker-session",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": null,\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"指摘はありません"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-recover-without-pending",
        r.failed("--recover applies only when a review is pending"),
        argv=["review", "--request", "review.json", "--recover", "discard"],
    ),
    g.cloud_review(
        "cloud-review-refuses-unknown-request-key",
        r.failed("unknown request fields: extra"),
        files=g.cloud_files(extra=1),
    ),
    g.cloud_review(
        "cloud-review-request-is-missing",
        r.failed("cannot read absent.json (ENOENT)"),
        argv=["review", "--request", "absent.json"],
    ),
    g.cloud_review(
        "cloud-review-request-is-not-json",
        r.failed("review.json is not valid JSON"),
        files={**g.REMOTE_CONFIG, "work/review.json": "{"},
    ),
    g.cloud_review(
        "cloud-review-request-with-project-id",
        r.cloud_reviewed(
            r.RUN_CODEX,
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "projectId": "project",\n  "displayName": "例",\n  "workerChatId": "worker-session",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        files=g.cloud_files(projectId="project", displayName="例"),
    ),
    g.cloud_review(
        "cloud-review-request-with-worker-chat-id",
        r.cloud_reviewed(
            [
                r.command(
                    "codex",
                    r.CODEX_ARGS,
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: w9\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ],
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w9",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        files=g.cloud_files(workerChatId="w9"),
    ),
    g.cloud_review(
        "cloud-review-session-id-empty-is-cloud",
        r.cloud_reviewed(
            [
                r.command(
                    "codex",
                    r.CODEX_ARGS,
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: cloud\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ],
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "cloud",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        env={"CLAUDE_CODE_REMOTE": "true", "CLAUDE_CODE_SESSION_ID": ""},
    ),
    g.cloud_review(
        "cloud-review-silent-codex",
        r.failed("codex did not review (exit 0): could not start the model", commands=r.RUN_CODEX),
        commands=g.stub("codex", stdout="", stderr="  could not start the model \n\n"),
    ),
    g.cloud_review(
        "cloud-review-template-is-missing",
        r.failed("<ROOT>/config/harnexus/task.json is invalid: templates must be an object"),
        files={
            "config/harnexus/task.json": "{}",
            "work/review.json": '{"taskId":"example","workerAI":"Claude","checkout":"{{home}}/repo","baseBranch":"base","documentRefs":["https://example.com/task"],"prUrl":null}',
        },
    ),
    g.cloud_review(
        "cloud-review-timeout-over-the-32-bit-limit-is-refused",
        r.failed("HARNEXUS_REVIEW_TIMEOUT_MS must be at most 2147483647 milliseconds"),
        env={**g.REMOTE, "HARNEXUS_REVIEW_TIMEOUT_MS": "2147483648"},
    ),
    g.cloud_review(
        "cloud-review-turn-failed-after-an-answer",
        r.failed("codex did not review (exit 0): late", commands=r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.failed","error":{"message":"late"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-turn-failed",
        r.failed("codex did not review (exit 0): rate limited", commands=r.RUN_CODEX),
        commands=g.stub(
            "codex",
            stdout='{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"turn.failed","error":{"message":"rate limited"}}\n',
        ),
    ),
    g.cloud_review(
        "cloud-review-worker-chat-id-is-empty-string",
        r.cloud_reviewed(
            [
                r.command(
                    "codex",
                    r.CODEX_ARGS,
                    "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: \nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
                )
            ],
            state='{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}',
        ),
        files=g.cloud_files(workerChatId=""),
    ),
    g.cloud_review(
        "cloud-review-worker-chat-id-is-number",
        r.failed("workerChatId must be a string or null"),
        files=g.cloud_files(workerChatId=7),
    ),
    g.cloud_review(
        "cloud-review-worker-chat-id-null-is-absent",
        r.cloud_reviewed(r.RUN_CODEX),
        files=g.cloud_files(workerChatId=None),
    ),
]
