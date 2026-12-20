"""Observations of multi-command sessions."""

from .recorded import command

BASE = "af314261c610837f3606d61aa2dff1981debda94"
HEAD = "a6bc63c9fd9d736a274586bb4a3989bc27297649"
FIX = "5455abba46706efa2a58a43a55b97e9d40eaa4ec"
REVIEWER = "01a18d52-e03a-74c1-a50e-4e697b47172b"


def step(stdout):
    return {"code": 0, "stdout": stdout, "stderr": ""}


def failed(message):
    return {"code": 1, "stdout": "", "stderr": "harnexus-crew: " + message + "\n"}


def session(keys, result, files, requests=None, commands=None):
    return {
        "keys": keys,
        "result": result,
        "files": files,
        "requests": [] if requests is None else requests,
        "commands": [] if commands is None else commands,
    }


def completed(head, verdict, answer, *, reviewer=REVIEWER):
    return step(
        {
            "status": "completed",
            "verdict": verdict,
            "taskId": "example",
            "base": BASE,
            "head": head,
            "reviewer": reviewer,
            "answer": answer,
            "state": CLOUD_PATH,
        }
    )


def created(thread, expected, actual, state):
    return step(dict(actual, tool="create_thread", threadId=thread, expected=expected, state=state))


def saved(candidate, verdict, heads, *, reviewer=REVIEWER):
    return {
        "reviewer": reviewer,
        "candidate": candidate,
        "verdict": verdict,
        "heads": heads,
        "updatedAt": "<TIME>",
    }


def follow_up(thread, prompt):
    return {
        "version": 1,
        "threadId": "w1",
        "tool": "send_message_to_thread",
        "arguments": {"prompt": prompt, "threadId": thread},
    }


def worker(thread, actual, answer):
    return {"threadId": thread, "request": LAUNCH, "sent": dict(WORKER_SENT, actual=actual, answer=answer)}


WORKER_MODEL = {"model": "gpt-6.1-terra", "effort": "xhigh"}
REVIEW_MODEL = {"model": "gpt-6.2-sol", "effort": "high"}
NO_MODEL = {"model": None, "effort": None}
CLOUD_PROMPT = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/cloud/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n"
REVIEW_PROMPT = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: w1\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\n"
CLOUD_FIX_PROMPT = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/cloud/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...5455abba46706efa2a58a43a55b97e9d40eaa4ec\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n"
LAUNCH_PROMPT = "タスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\n進めてよい範囲: draft_pr\n\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\n\n独立レビュー指摘の採否・解決を判断したら harnexus-crew review-record --help の方法でサンドボックス外から記録する。\n\n\n起動元のチャット（Codex App）: w1\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\n"
ACCEPTED = '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}'
CHANGES = '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: 修正必要"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}'
REVIEW_FIX_PROMPT = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: w1\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...5455abba46706efa2a58a43a55b97e9d40eaa4ec\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\n"
RESUME = 'exec\nresume\n01a18d52-e03a-74c1-a50e-4e697b47172b\n--json\n-c\nsandbox_mode="read-only"\n-\n'
START = 'exec\n--json\n--sandbox\nread-only\n-C\n<ROOT>/cloud/repo\n-m\ngpt-6.1-sol\n-c\nmodel_reasoning_effort="medium"\n-\n'
LAUNCH = {
    "taskId": "TR1",
    "documentRefs": ["https://example.com/task"],
    "completionTarget": "draft_pr",
    "projectId": "project",
}
CLOUD_PATH = "<ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/state.json"
WORKTREE = {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}
CLOUD_KEYS = [{"text": "<ROOT>/cloud/repo\x00example", "length": 16}]
REVIEW_NEW_BASE = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: w1\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\nレビュー対象のコミット範囲: a6bc63c9fd9d736a274586bb4a3989bc27297649...5455abba46706efa2a58a43a55b97e9d40eaa4ec\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\n"
REVIEW_NEW_HEAD = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: TR1\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: w1\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...ba48e4dcbaba49b2f8859a3e82bcbb24fc8fd0ae\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\n"
REVIEW = {
    "taskId": "TR1",
    "workerAI": "Codex",
    "projectId": "project",
    "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",
    "baseBranch": "base",
    "documentRefs": ["https://example.com/task"],
    "prUrl": None,
}
REVIEW_PATH = "<ROOT>/state/harnexus-crew/review/{{key:0}}/state.json"
LOCAL = {"type": "project", "projectId": "p-review", "environment": {"type": "local"}}
LAUNCH_PATH = "<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"
PROJECTS = {"version": 1, "threadId": "w1", "tool": "list_projects", "arguments": {}}
REVIEW_KEYS = [{"text": "<ROOT>/home/.codex/worktrees/ab12/repo\nw1", "length": 16}]
CLOUD_REVIEW = {
    "taskId": "example",
    "workerAI": "Claude",
    "checkout": "<ROOT>/cloud/repo",
    "baseBranch": "base",
    "documentRefs": ["https://example.com/task"],
    "prUrl": None,
}
CLOUD_ORIGINAL = {**CLOUD_REVIEW, "workerChatId": "worker-session", "head": HEAD, "base": BASE}
CLOUD_FIX = dict(CLOUD_ORIGINAL, head=FIX)
REVIEW_CANDIDATE = dict(REVIEW, workerChatId="w1", head=HEAD, base=BASE)
TEMPLATES = {
    "templates": {
        "worker": "<ROOT>/skills/task-session-launch/references/worker.md",
        "reviewer": "<ROOT>/skills/task-review-cycle/references/reviewer.md",
    }
}
REVIEW_ARGS = {
    "prompt": REVIEW_PROMPT,
    "target": LOCAL,
    "title": "Review TR1",
    "model": "gpt-6.2-sol",
    "thinking": "high",
}
LAUNCH_ARGS = {
    "prompt": LAUNCH_PROMPT,
    "target": WORKTREE,
    "title": "Impl TR1",
    "model": "gpt-6.1-terra",
    "thinking": "xhigh",
}
OPEN_REVIEW = {"version": 1, "threadId": "w1", "tool": "create_thread", "arguments": REVIEW_ARGS}
OPEN_WORKER = {"version": 1, "threadId": "w1", "tool": "create_thread", "arguments": LAUNCH_ARGS}
APPROVED = completed(HEAD, "LGTM", "判定: LGTM")
CHANGES_REQUESTED = completed(HEAD, "修正必要", "判定: 修正必要")
REPLACEMENT = "01a18d52-e03a-74c1-a50e-4e697b47172c"
FIX_APPROVED = completed(FIX, "LGTM", "判定: LGTM", reviewer=REPLACEMENT)
SAVED_FIX = saved(CLOUD_FIX, "LGTM", [HEAD, FIX], reviewer=REPLACEMENT)
SAVED_CHANGES = saved(CLOUD_ORIGINAL, "修正必要", [HEAD])
SAVED_APPROVAL = saved(CLOUD_ORIGINAL, "LGTM", [HEAD])
REUSED = step({"tool": "send_message_to_thread", "threadId": "r1", "state": REVIEW_PATH})
PENDING = failed(
    "the review of head a6bc63c9fd9d736a274586bb4a3989bc27297649 did not report back: its result is unknown, so it is not sent again on its own. Check the reviewer, then rerun with --recover discard to send the candidate again"
)
ALREADY_REVIEWED = failed(
    "head a6bc63c9fd9d736a274586bb4a3989bc27297649 was already reviewed by 01a18d52-e03a-74c1-a50e-4e697b47172b; commit a fix before asking again"
)
UNKNOWN = failed(
    "previous create_thread ended as unknown; never resend. Ask the user to check the App, then run resolve --sent or --not-sent"
)
SENDING = failed(
    "previous create_thread ended as sending; never resend. Ask the user to check the App, then run resolve --sent or --not-sent"
)
REFUSED = failed(
    "thread r1 refused its first turn: asked for model other instead of gpt-6.2-sol; fix the model, then resolve --not-sent"
)
CONFIRMED_SETTINGS = {"requested": REVIEW_MODEL, "actual": REVIEW_MODEL}
BUSY = failed("another review (pid <PID>) is using this session")
UNKNOWN_SETTINGS = {"requested": REVIEW_MODEL, "actual": NO_MODEL}
WORKER_KEYS = [{"text": "project\nTR1", "length": 16}]
REQUEST_FILES = {"work/review.json": CLOUD_REVIEW, "work/ask.md": "B1 はまだ残っていますか"}
LAUNCH_FILES = {"config/harnexus/task.json": TEMPLATES, "work/launch.json": LAUNCH}
REVIEW_FILES = {"config/harnexus/task.json": TEMPLATES, "work/review.json": REVIEW}
WORKER_SENT = {
    "tool": "create_thread",
    "prompt": LAUNCH_PROMPT,
    "expected": WORKER_MODEL,
    "workspace": WORKTREE,
}
REVIEW_SENT = {
    "tool": "send_message_to_thread",
    "expected": NO_MODEL,
    "actual": NO_MODEL,
    "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",
}
FIRST_RUN = {
    **REQUEST_FILES,
    "fake/stdin.1": CLOUD_PROMPT,
    "fake/cwd.1": "<ROOT>/cloud/repo\n",
    "fake/args.1": START,
    "fake/exit.1": "0",
}
SECOND_RUN = {**FIRST_RUN, "fake/args.2": RESUME, "fake/cwd.2": "<ROOT>/cloud/repo\n"}
AFTER_RETRY = {
    **SECOND_RUN,
    "state/harnexus-crew/cloud-review/{{key:0}}/state.json": SAVED_FIX,
    "fake/out.3": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172c"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
    "fake/out.2": "",
    "fake/exit.2": "1",
    "fake/exit.3": "0",
    "fake/count": "3\n",
    "fake/stdin.2": CLOUD_FIX_PROMPT,
    "fake/stdin.3": CLOUD_FIX_PROMPT,
    "fake/cwd.3": "<ROOT>/cloud/repo\n",
    "fake/out.1": CHANGES,
}
SCENARIOS = {
    "cloud-review-ask-refused": session(
        CLOUD_KEYS,
        result=[
            failed("the --ask file is empty"),
            failed("cannot read absent.md (ENOENT)"),
            failed(
                "codex was stopped (timeout) in reviewer 01a18d52-e03a-74c1-a50e-4e697b47172b; it may have answered, so check before asking again"
            ),
            failed("reviewer 01a18d52-e03a-74c1-a50e-4e697b47172b did not answer (exit 2): no model"),
        ],
        files={
            **SECOND_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": SAVED_CHANGES,
            "fake/stderr.3": "no model",
            "fake/args.3": RESUME,
            "fake/out.3": "",
            "fake/out.2": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"x"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
            "fake/exit.2": "0",
            "fake/exit.3": "2",
            "fake/count": "3\n",
            "fake/stdin.2": "B1 はまだ残っていますか",
            "fake/sleep.2": "5",
            "fake/stdin.3": "B1 はまだ残っていますか",
            "fake/cwd.3": "<ROOT>/cloud/repo\n",
            "fake/out.1": CHANGES,
            "work/blank.md": " \n\u3000\n",
        },
    ),
    "cloud-review-ask": session(
        CLOUD_KEYS,
        result=[
            failed("this task has no reviewer yet; run review first"),
            CHANGES_REQUESTED,
            step(
                {
                    "status": "completed",
                    "kind": "reply",
                    "askedAt": "<TIME>",
                    "verdict": "LGTM",
                    "taskId": "example",
                    "head": HEAD,
                    "reviewer": REVIEWER,
                    "answer": "B1 は残っています。\n判定: LGTM",
                }
            ),
        ],
        files={
            **SECOND_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": SAVED_CHANGES,
            "fake/out.2": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"B1 は残っています。\\n判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
            "fake/exit.2": "0",
            "fake/count": "2\n",
            "fake/stdin.2": "B1 はまだ残っていますか",
            "fake/out.1": CHANGES,
        },
    ),
    "cloud-review-failed-run": session(
        CLOUD_KEYS,
        result=[CHANGES_REQUESTED, failed("codex did not review (exit 1): network down"), FIX_APPROVED],
        files={
            **AFTER_RETRY,
            "fake/stderr.2": "network down",
            "fake/args.3": RESUME,
        },
    ),
    "cloud-review-flow": session(
        CLOUD_KEYS,
        result=[
            completed(HEAD, "修正必要", "判定: 修正必要\n対象: …"),
            ALREADY_REVIEWED,
            completed(FIX, "LGTM", "判定: LGTM"),
            failed(
                "head 5455abba46706efa2a58a43a55b97e9d40eaa4ec was already reviewed by 01a18d52-e03a-74c1-a50e-4e697b47172b; commit a fix before asking again"
            ),
        ],
        files={
            **SECOND_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": saved(CLOUD_FIX, "LGTM", [HEAD, FIX]),
            "fake/out.2": ACCEPTED,
            "fake/exit.2": "0",
            "fake/count": "2\n",
            "fake/stdin.2": CLOUD_FIX_PROMPT,
            "fake/out.1": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: 修正必要\\n対象: …"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
        },
    ),
    "cloud-review-lock": session(
        CLOUD_KEYS,
        result=[BUSY, BUSY, APPROVED, completed(FIX, "修正必要", "判定: 修正必要"), {"lock": False}],
        files={
            **SECOND_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": saved(
                CLOUD_FIX, "修正必要", [HEAD, FIX]
            ),
            "fake/sleep.1": "2",
            "fake/out.2": CHANGES,
            "fake/exit.2": "0",
            "fake/count": "2\n",
            "fake/stdin.2": CLOUD_FIX_PROMPT,
            "fake/out.1": ACCEPTED,
        },
    ),
    "cloud-review-output-limit": session(
        CLOUD_KEYS,
        result=[
            failed(
                "codex was stopped (output over the limit); its result is unknown, so it is not sent again on its own. Check the reviewer, then rerun with --recover discard to send the candidate again"
            ),
            PENDING,
        ],
        files={
            **REQUEST_FILES,
            "state/harnexus-crew/cloud-review/{{key:0}}/pending.json": {
                "reviewer": None,
                "base": BASE,
                "head": HEAD,
                "startedAt": "<TIME>",
            },
        },
    ),
    "cloud-review-reviewer-gone": session(
        CLOUD_KEYS,
        result=[
            CHANGES_REQUESTED,
            failed(
                "reviewer 01a18d52-e03a-74c1-a50e-4e697b47172b is gone from this machine; run review again to start a new reviewer"
            ),
            FIX_APPROVED,
        ],
        files={
            **AFTER_RETRY,
            "fake/stderr.2": "ERROR: no rollout found for thread id 01a18d52-e03a-74c1-a50e-4e697b47172b",
            "fake/args.3": START,
        },
    ),
    "cloud-review-stopped": session(
        CLOUD_KEYS,
        result=[
            failed(
                "codex was stopped (timeout); its result is unknown, so it is not sent again on its own. Check the reviewer, then rerun with --recover discard to send the candidate again"
            ),
            PENDING,
            APPROVED,
            failed("--recover applies only when a review is pending"),
        ],
        files={
            **FIRST_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": SAVED_APPROVAL,
            "fake/args.2": START,
            "fake/sleep.1": "5",
            "fake/out.2": ACCEPTED,
            "fake/exit.2": "0",
            "fake/count": "2\n",
            "fake/stdin.2": CLOUD_PROMPT,
            "fake/out.1": ACCEPTED,
            "fake/cwd.2": "<ROOT>/cloud/repo\n",
        },
    ),
    "cloud-review-takeover-died": session(
        CLOUD_KEYS,
        result=[
            APPROVED,
            failed(
                "a run that was taking over this session died before it finished, and left <ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/lock.json and <ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/lock.json.reap. Once every review and question process for this session has stopped, remove <ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/lock.json.reap, then run again"
            ),
        ],
        files={
            **FIRST_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": SAVED_APPROVAL,
            "state/harnexus-crew/cloud-review/{{key:0}}/lock.json": {
                "pid": "<DEAD_PID>",
                "token": "gone",
                "startedAt": "x",
            },
            "state/harnexus-crew/cloud-review/{{key:0}}/lock.json.reap": '{"pid":"<DEAD_PID>"}',
            "fake/count": "1\n",
            "fake/out.1": ACCEPTED,
        },
    ),
    "cloud-review-unjudged": session(
        CLOUD_KEYS,
        result=[
            completed(HEAD, "判定保留", "判定: 判定保留"),
            completed(HEAD, None, "指摘は以上です"),
            APPROVED,
            ALREADY_REVIEWED,
        ],
        files={
            **SECOND_RUN,
            "state/harnexus-crew/cloud-review/{{key:0}}/state.json": saved(
                CLOUD_ORIGINAL, "LGTM", [HEAD, HEAD, HEAD]
            ),
            "fake/args.3": RESUME,
            "fake/out.3": ACCEPTED,
            "fake/out.2": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"指摘は以上です"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
            "fake/exit.2": "0",
            "fake/exit.3": "0",
            "fake/count": "3\n",
            "fake/stdin.2": CLOUD_PROMPT,
            "fake/stdin.3": CLOUD_PROMPT,
            "fake/cwd.3": "<ROOT>/cloud/repo\n",
            "fake/out.1": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: 判定保留"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}',
        },
    ),
    "session-launch-flow": session(
        WORKER_KEYS,
        result=[
            created("w1", WORKER_MODEL, WORKER_MODEL, LAUNCH_PATH),
            step({"existing": "w1", "state": LAUNCH_PATH}),
            step(
                {
                    "kind": "launch",
                    "taskId": "TR1",
                    "workerThreadId": "w1",
                    "requested": WORKER_MODEL,
                    "actual": WORKER_MODEL,
                    "pending": None,
                    "pendingThreadId": None,
                    "statePath": LAUNCH_PATH,
                    "prompt": LAUNCH_PROMPT,
                    "refusedThreadIds": [],
                }
            ),
            step({"threadId": "w1", "title": "Impl TR1 PR#3", "watched": "https://github.com/o/r/pull/3"}),
        ],
        files={
            **LAUNCH_FILES,
            "state/harnexus-crew/launch/{{key:0}}/state.json": worker(
                "w1", WORKER_MODEL, {**WORKER_MODEL, "outcome": "done", "threadId": "w1"}
            ),
        },
        requests=[
            OPEN_WORKER,
            {"version": 1, "threadId": "w1", "tool": "name_thread", "arguments": {"name": "Impl TR1 PR#3"}},
        ],
        commands=[command("pr-wake", ["watch", "link", "https://github.com/o/r/pull/3"])],
    ),
    "session-launch-lost": session(
        WORKER_KEYS,
        result=[
            failed(
                'create_thread result is unknown ({"outcome":"unknown","error":"timed out"}); never resend. Ask the user to check the App'
            ),
            UNKNOWN,
            created("w9", WORKER_MODEL, NO_MODEL, LAUNCH_PATH),
            step({"existing": "w9", "state": LAUNCH_PATH}),
        ],
        files={
            **LAUNCH_FILES,
            "state/harnexus-crew/launch/{{key:0}}/state.json": worker("w9", NO_MODEL, None),
        },
        requests=[OPEN_WORKER],
    ),
    "session-launch-not-sent": session(
        WORKER_KEYS,
        result=[
            failed(
                'create_thread result is unknown ({"outcome":"unknown","error":"lost"}); never resend. Ask the user to check the App'
            ),
            step({"released": "create_thread", "status": "unknown"}),
            created("w2", WORKER_MODEL, WORKER_MODEL, LAUNCH_PATH),
        ],
        files={
            **LAUNCH_FILES,
            "state/harnexus-crew/launch/{{key:0}}/state.json": worker(
                "w2", WORKER_MODEL, {**WORKER_MODEL, "outcome": "done", "threadId": "w2"}
            ),
        },
        requests=[OPEN_WORKER, OPEN_WORKER],
    ),
    "session-launch-sending": session(
        WORKER_KEYS,
        result={
            "steps": [
                SENDING,
                SENDING,
                step({"released": "create_thread", "status": "sending"}),
                created("w2", WORKER_MODEL, NO_MODEL, LAUNCH_PATH),
            ],
            "secondTook": 32,
        },
        files={
            **LAUNCH_FILES,
            "state/harnexus-crew/launch/{{key:0}}/state.json": worker(
                "w2", NO_MODEL, {"outcome": "done", "threadId": "w2"}
            ),
        },
        requests=[OPEN_WORKER, OPEN_WORKER],
    ),
    "session-review-base": session(
        REVIEW_KEYS,
        result=[failed("baseBranch changed; use --update-base after integrating upstream"), REUSED],
        files={
            "config/harnexus/task.json": TEMPLATES,
            "state/harnexus-crew/review/{{key:0}}/state.json": {
                "reviewer": "r1",
                "candidate": dict(REVIEW_CANDIDATE, baseBranch="other", head=FIX, base=HEAD),
                "sent": dict(
                    REVIEW_SENT, prompt=REVIEW_NEW_BASE, answer={"outcome": "done", "threadId": "r1"}
                ),
                "settings": UNKNOWN_SETTINGS,
            },
            "work/review.json": dict(REVIEW, baseBranch="other"),
        },
        requests=[PROJECTS, OPEN_REVIEW, follow_up("r1", REVIEW_NEW_BASE)],
    ),
    "session-review-flow": session(
        REVIEW_KEYS,
        result=[
            created("r1", REVIEW_MODEL, REVIEW_MODEL, REVIEW_PATH),
            failed(
                "head a6bc63c9fd9d736a274586bb4a3989bc27297649 was already sent to reviewer r1; wait for its result"
            ),
            REUSED,
            step(
                {
                    **CONFIRMED_SETTINGS,
                    "kind": "review",
                    "reviewerThreadId": "r1",
                    "workerThreadId": "w1",
                    "base": BASE,
                    "head": FIX,
                    "baseBranch": "base",
                    "prUrl": None,
                    "pendingHead": None,
                    "pending": None,
                    "pendingThreadId": None,
                    "statePath": REVIEW_PATH,
                    "prompt": REVIEW_FIX_PROMPT,
                    "refusedThreadIds": [],
                    "returnDelivery": {"status": "not_applicable", "reason": "manual_review"},
                }
            ),
        ],
        files={
            **REVIEW_FILES,
            "state/harnexus-crew/review/{{key:0}}/state.json": {
                "reviewer": "r1",
                "candidate": dict(REVIEW_CANDIDATE, head=FIX),
                "sent": dict(
                    REVIEW_SENT, prompt=REVIEW_FIX_PROMPT, answer={"outcome": "done", "threadId": "r1"}
                ),
                "settings": CONFIRMED_SETTINGS,
            },
        },
        requests=[PROJECTS, OPEN_REVIEW, follow_up("r1", REVIEW_FIX_PROMPT)],
    ),
    "session-review-lost": session(
        REVIEW_KEYS,
        result=[
            failed(
                'create_thread result is unknown ({"outcome":"unknown","threadId":"r1","error":"timed out"}); never resend. Ask the user to check the App'
            ),
            UNKNOWN,
            created("r1", REVIEW_MODEL, NO_MODEL, REVIEW_PATH),
            REUSED,
        ],
        files={
            **REVIEW_FILES,
            "state/harnexus-crew/review/{{key:0}}/state.json": {
                "reviewer": "r1",
                "candidate": dict(REVIEW_CANDIDATE, head="ba48e4dcbaba49b2f8859a3e82bcbb24fc8fd0ae"),
                "sent": dict(
                    REVIEW_SENT, prompt=REVIEW_NEW_HEAD, answer={"outcome": "done", "threadId": "r1"}
                ),
                "settings": UNKNOWN_SETTINGS,
            },
        },
        requests=[PROJECTS, OPEN_REVIEW, follow_up("r1", REVIEW_NEW_HEAD)],
    ),
    "session-review-refused": session(
        REVIEW_KEYS,
        result=[
            REFUSED,
            REFUSED,
            failed("a refused first turn never ran; use --not-sent"),
            step({"released": "create_thread", "status": "refused"}),
            step(
                {
                    "kind": "review",
                    "reviewerThreadId": None,
                    "workerThreadId": "w1",
                    "base": None,
                    "head": None,
                    "baseBranch": None,
                    "prUrl": None,
                    "pendingHead": None,
                    "requested": NO_MODEL,
                    "actual": NO_MODEL,
                    "pending": None,
                    "pendingThreadId": None,
                    "statePath": REVIEW_PATH,
                    "prompt": None,
                    "refusedThreadIds": ["r1"],
                    "returnDelivery": {"status": "not_applicable", "reason": "no_request"},
                }
            ),
            created("r2", REVIEW_MODEL, REVIEW_MODEL, REVIEW_PATH),
        ],
        files={
            **REVIEW_FILES,
            "state/harnexus-crew/review/{{key:0}}/state.json": {
                "reviewer": "r2",
                "candidate": REVIEW_CANDIDATE,
                "sent": {
                    "tool": "create_thread",
                    "prompt": REVIEW_PROMPT,
                    "expected": REVIEW_MODEL,
                    "actual": REVIEW_MODEL,
                    "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",
                    "answer": {**REVIEW_MODEL, "outcome": "done", "threadId": "r2"},
                },
                "settings": CONFIRMED_SETTINGS,
            },
            "state/harnexus-crew/review/{{key:0}}/history.json": [
                {
                    "status": "refused",
                    "tool": "create_thread",
                    "arguments": REVIEW_ARGS,
                    "candidate": REVIEW_CANDIDATE,
                    "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",
                    "threadId": "r1",
                    "answer": {
                        "outcome": "model_mismatch",
                        "threadId": "r1",
                        "expected": REVIEW_MODEL,
                        "actual": {"model": "other", "effort": "high"},
                    },
                    "expected": REVIEW_MODEL,
                    "actual": {"model": "other", "effort": "high"},
                }
            ],
        },
        requests=[PROJECTS, OPEN_REVIEW, PROJECTS, OPEN_REVIEW],
    ),
}
