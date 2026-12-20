"""Recorded outputs and effects of single commands, separate from their inputs."""

LAUNCH_KEYS = [{"text": "project\nTR1", "length": 16}]
REMOTE_KEYS = [{"text": "<ROOT>/home/repo\x00example", "length": 16}]
REVIEW_KEYS = [{"text": "<ROOT>/home/.codex/worktrees/ab12/repo\nw1", "length": 16}]
POST_KEYS = [{"text": "R1\x00aaa1111\x00\x00判定: LGTM aaa1111", "length": 32}]
OTHER_POST_KEYS = [{"text": "R9\x00aaa1111\x00\x00判定: LGTM aaa1111", "length": 32}]
TWO_POST_KEYS = [
    {"text": "R1\x00aaa1111\x00\x00判定: LGTM aaa1111", "length": 32},
    {"text": "R1\x00bbb2222\x00\x00判定: LGTM bbb2222", "length": 32},
]
CREATE_WORKER = [
    '{"version":1,"threadId":"caller","tool":"create_thread","arguments":{"prompt":"タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n独立レビュー指摘の採否・解決を判断したら harnexus-crew review-record --help の方法でサンドボックス外から記録する。\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n","target":{"type":"project","projectId":"project","environment":{"type":"worktree"}},"title":"Impl TR1","model":"gpt-6.1-terra","thinking":"xhigh"}}'
]
OPEN_CLOUD = [
    '{"version":1,"threadId":"w1","tool":"cloud_open","arguments":{"cwd":"<ROOT>/work","link":"session_01NfjPqrDm5ZNRA1m484J4Kt"}}'
]
CREATE_REVIEW = [
    '{"version":1,"threadId":"w1","tool":"list_projects","arguments":{}}',
    '{"version":1,"threadId":"w1","tool":"create_thread","arguments":{"prompt":"[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n","target":{"type":"project","projectId":"p-review","environment":{"type":"local"}},"title":"Review TR1","model":"gpt-6.2-sol","thinking":"high"}}',
]
RENAME = ['{"version":1,"threadId":"w1","tool":"name_thread","arguments":{"name":"Impl TR1 PR#3"}}']
PROJECTS = ['{"version":1,"threadId":"w1","tool":"list_projects","arguments":{}}']


def command(name, argv, stdin=""):
    return {"name": name, "argv": argv, "stdin": stdin}


CODEX_ARGS = [
    "exec",
    "--json",
    "--sandbox",
    "read-only",
    "-C",
    "<ROOT>/home/repo",
    "-m",
    "gpt-6.1-sol",
    "-c",
    'model_reasoning_effort="medium"',
    "-",
]
CLOUD_REVIEW_PROMPT = "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Claude\nworkerのチャットID: worker-session\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n"
RUN_CODEX = [
    command(
        "codex",
        CODEX_ARGS,
        CLOUD_REVIEW_PROMPT,
    )
]
LINK_PR = [command("pr-wake", ["watch", "link", "https://github.com/o/r/pull/3"])]
PR_STATUS = [command("pr-wake", ["watch", "status", "--json"])]
RUN_REMOTE_CODEX = [
    command(
        "codex",
        CODEX_ARGS,
        "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\nタスクID: example\n参照文書のパス・URL:\n- https://example.com/task\nworkerの担当AI: Codex\nworkerのチャットID: codex-worker\nworkerの作業ディレクトリ: <ROOT>/home/repo\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\nPRのURL: null\n\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Cloud.md)に従ってください。\n",
    )
]
ENGINE = [command("pr-wake-engine", ["watch"])]
SENDER = [command("pr-wake", ["watch", "sender"])]
WORKER_STATE = '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}'
EXISTING = {"state/harnexus-crew/launch/6279de90d3447943/state.json": WORKER_STATE}
CODEX_REVIEW_STATE = '{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Codex",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "codex-worker",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}'
REMOTE_SAVED = {
    "state/harnexus-crew/cloud-review/{{key:0}}/state.json": '{\n "reviewer": "01a18d52-e03a-74c1-a50e-4e697b47172b",\n "candidate": {\n  "taskId": "example",\n  "workerAI": "Claude",\n  "checkout": "<ROOT>/home/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "worker-session",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "verdict": "LGTM",\n "heads": [\n  "a6bc63c9fd9d736a274586bb4a3989bc27297649"\n ],\n "updatedAt": "<TIME>"\n}'
}
LAUNCHED = {
    "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "タスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\n進めてよい範囲: draft_pr\\n\\n[$task-worker](<ROOT>/skills/task-worker/SKILL.md)\\n\\n独立レビュー指摘の採否・解決を判断したら harnexus-crew review-record --help の方法でサンドボックス外から記録する。\\n\\n\\n起動元のチャット（Codex App）: caller\\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\\n",\n  "expected": {\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  },\n  "actual": {\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": {\n   "outcome": "done",\n   "threadId": "w1",\n   "model": "gpt-6.1-terra",\n   "effort": "xhigh"\n  }\n }\n}'
}
SHOWN_R1 = '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}'
SHOWN_R9 = '{"key":"{{key:0}}","reviewer":"R9","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r9","shownAt":"<TIME>"}'
FIRST_R1_POSITION = '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}'
FIRST_R9_POSITION = '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R9",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}'
SECOND_R1_POSITION = '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-bbb2222-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}",\n  "{{key:1}}"\n ]\n}'
NO_PENDING = {"state/harnexus-crew/cloud-observe/pending.json": "[]"}
REFUSED_WORKER = '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "reason": "quota"}'
UNKNOWN_LAUNCH = '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}'
REFUSED = {"state/harnexus-crew/launch/{{key:0}}/pending.json": REFUSED_WORKER}
RESOLVED_LAUNCH = '{"tool":"create_thread","threadId":"w1","model":null,"effort":null,"expected":{"model":"claude-sonnet-5-5","effort":"high"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n'
MANUAL_LAUNCH = {
    "state/harnexus-crew/launch/{{key:0}}/state.json": '{\n "threadId": "w1",\n "request": {\n  "taskId": "TR1",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "completionTarget": "draft_pr",\n  "projectId": "project"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "P",\n  "expected": {\n   "model": "claude-sonnet-5-5",\n   "effort": "high"\n  },\n  "actual": {\n   "model": null,\n   "effort": null\n  },\n  "workspace": {\n   "type": "project",\n   "projectId": "project",\n   "environment": {\n    "type": "worktree"\n   }\n  },\n  "answer": null\n }\n}'
}
REVIEWED = {
    "state/harnexus-crew/review/{{key:0}}/state.json": '{\n "reviewer": "r1",\n "candidate": {\n  "taskId": "TR1",\n  "workerAI": "Codex",\n  "projectId": "project",\n  "checkout": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "baseBranch": "base",\n  "documentRefs": [\n   "https://example.com/task"\n  ],\n  "prUrl": null,\n  "workerChatId": "w1",\n  "head": "a6bc63c9fd9d736a274586bb4a3989bc27297649",\n  "base": "af314261c610837f3606d61aa2dff1981debda94"\n },\n "sent": {\n  "tool": "create_thread",\n  "prompt": "[$ai-code-review](<ROOT>/skills/ai-code-review/SKILL.md)\\nタスクID: TR1\\n参照文書のパス・URL:\\n- https://example.com/task\\nworkerの担当AI: Codex\\nworkerのチャットID: w1\\nworkerの作業ディレクトリ: <ROOT>/home/.codex/worktrees/ab12/repo\\nレビュー対象のコミット範囲: af314261c610837f3606d61aa2dff1981debda94...a6bc63c9fd9d736a274586bb4a3989bc27297649\\nPRのURL: null\\n\\n[レビュー時の確認事項](<ROOT>/skills/task-review-cycle/SKILL.md#レビュー時の確認事項)と[返却方法](<ROOT>/skills/task-review-cycle/references/reply-Codex.md)に従ってください。\\n",\n  "expected": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "workspace": "<ROOT>/home/.codex/worktrees/ab12/repo",\n  "answer": {\n   "outcome": "done",\n   "threadId": "r1",\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  }\n },\n "settings": {\n  "requested": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  },\n  "actual": {\n   "model": "gpt-6.2-sol",\n   "effort": "high"\n  }\n }\n}'
}
REMOTE_OK = '{"status":"completed","verdict":"LGTM","taskId":"example","base":"af314261c610837f3606d61aa2dff1981debda94","head":"a6bc63c9fd9d736a274586bb4a3989bc27297649","reviewer":"01a18d52-e03a-74c1-a50e-4e697b47172b","answer":"判定: LGTM","state":"<ROOT>/state/harnexus-crew/cloud-review/{{key:0}}/state.json"}\n'
CLOUD_OK = '{"threadId":"cloud-chat","cloudSessionId":"session_01NfjPqrDm5ZNRA1m484J4Kt","url":"https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt"}\n'
T3_THINKING_ERROR = 'create_thread was not sent: {"outcome":"unsupported","error":"T3 Code\'s t3 CLI cannot set a thinking level; leave out --thinking, and set it in T3 Code instead"}'
WORKER_OK = '{"tool":"create_thread","threadId":"w1","model":"gpt-6.1-terra","effort":"xhigh","expected":{"model":"gpt-6.1-terra","effort":"xhigh"},"state":"<ROOT>/state/harnexus-crew/launch/{{key:0}}/state.json"}\n'
NAMED = '{"threadId":"w1","title":"Impl TR1 PR#3","watched":"https://github.com/o/r/pull/3"}\n'
REVIEW_OK = '{"tool":"create_thread","threadId":"r1","model":"gpt-6.2-sol","effort":"high","expected":{"model":"gpt-6.2-sol","effort":"high"},"state":"<ROOT>/state/harnexus-crew/review/{{key:0}}/state.json"}\n'
WATCHED = '{"watched":"https://github.com/o/r/pull/3","count":2,"nested":{"b":1,"a":[1,null]}}\n'


def failed(message, **fields):
    return result(1, stderr="harnexus-crew: " + message + "\n", **fields)


def result(exit_code, *, stdout="", stderr="", keys=None, requests=None, commands=None, files=None):
    return {
        "exitCode": exit_code,
        "signal": None,
        "stdout": stdout,
        "stderr": stderr,
        "keys": [] if keys is None else keys,
        "requests": [] if requests is None else requests,
        "commands": [] if commands is None else commands,
        "files": {} if files is None else files,
    }


CREATED_WORKER = result(0, stdout=WORKER_OK, keys=LAUNCH_KEYS, requests=CREATE_WORKER, files=LAUNCHED)
CREATED_REVIEW = result(0, stdout=REVIEW_OK, keys=REVIEW_KEYS, requests=CREATE_REVIEW, files=REVIEWED)


def launch_pending(message, pending, *, requests):
    return failed(
        message,
        keys=LAUNCH_KEYS,
        requests=requests,
        files={"state/harnexus-crew/launch/{{key:0}}/pending.json": pending},
    )


def review_pending(message, pending, *, requests):
    return failed(
        message,
        keys=REVIEW_KEYS,
        requests=requests,
        files={"state/harnexus-crew/review/{{key:0}}/pending.json": pending},
    )


def cloud_reviewed(commands, *, stdout=REMOTE_OK, state=None):
    files = (
        REMOTE_SAVED if state is None else {"state/harnexus-crew/cloud-review/{{key:0}}/state.json": state}
    )
    return result(0, stdout=stdout, keys=REMOTE_KEYS, commands=commands, files=files)


def renamed(stdout, *, commands):
    return result(0, stdout=stdout, requests=RENAME, commands=commands, files=EXISTING)
