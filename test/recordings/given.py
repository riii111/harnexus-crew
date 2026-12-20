"""Shared inputs. All cases keep their own invocation and sandbox."""

import json
from functools import partial


def candidate_repository(path):
    """The git commands that make a repository with a `base` branch and one commit past it."""
    return [
        ["init", "-q", path],
        ["-C", path, "commit", "--allow-empty", "-qm", "test: initial"],
        ["-C", path, "branch", "base"],
        ["-C", path, "commit", "--allow-empty", "-qm", "test: candidate 1"],
    ]


WORKER = {"HARNEXUS_CALL_SOCKET": "{{bridge}}", "CODEX_THREAD_ID": "w1"}
CALLER = {"HARNEXUS_CALL_SOCKET": "{{bridge}}", "CODEX_THREAD_ID": "caller"}
REMOTE = {"CLAUDE_CODE_REMOTE": "true", "CLAUDE_CODE_SESSION_ID": "worker-session"}
SOCKET = {"HARNEXUS_CALL_SOCKET": "{{bridge}}"}
T3_WORKER = {"T3CODE_THREAD_ID": "w1"}
REVIEW = ["review", "--request", "review.json"]
LAUNCH = ["launch", "--request", "launch.json"]
SERVE = ["adapter", "serve", "--id", "taskctl"]
LINK_SESSION = ["cloud", "--link", "session_01NfjPqrDm5ZNRA1m484J4Kt"]
NAME = ["name", "--pr", "https://github.com/o/r/pull/3"]
STATUS = ["watch", "--status"]
LAUNCH_STATE = ["state", "--request", "launch.json"]
SENT = ["resolve", "--request", "launch.json", "--sent"]
PROMPT = ["cloud", "--prompt-file", "prompt.md"]
ASK = ["review", "--request", "review.json", "--ask", "q.md"]
NOT_SENT = ["resolve", "--request", "launch.json", "--not-sent"]
SKILLS = {"skills": "test/fixtures/task-skills"}
EXACT = {"stdout": "exact"}
CONFIG = {
    "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/skills/task-session-launch/references/worker.md", "reviewer": "{{root}}/skills/task-review-cycle/references/reviewer.md"}}'
}
REMOTE_CONFIG = {
    "config/harnexus/task.json": '{"templates":{"reviewer":"{{root}}/skills/task-review-cycle/references/reviewer.md"}}'
}
LAUNCH_FILES = {
    **CONFIG,
    "work/launch.json": '{"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}',
}

LOCAL_REQUEST = {
    "taskId": "TR1",
    "workerAI": "Codex",
    "projectId": "project",
    "checkout": "{{home}}/.codex/worktrees/ab12/repo",
    "baseBranch": "base",
    "documentRefs": ["https://example.com/task"],
    "prUrl": None,
}


def review_files(**fields):
    request = json.dumps(LOCAL_REQUEST | fields, ensure_ascii=False)
    return {**CONFIG, "work/review.json": request}


REVIEW_FILES = review_files()

CLOUD_REQUEST = {
    "taskId": "example",
    "workerAI": "Claude",
    "checkout": "{{home}}/repo",
    "baseBranch": "base",
    "documentRefs": ["https://example.com/task"],
    "prUrl": None,
}


def cloud_files(**fields):
    request = json.dumps(CLOUD_REQUEST | fields, ensure_ascii=False, separators=(",", ":"))
    return {**REMOTE_CONFIG, "work/review.json": request}


REMOTE_FILES = cloud_files()
LAUNCHED = {
    **LAUNCH_FILES,
    "state/harnexus-crew/launch/6279de90d3447943/state.json": '{"threadId": "w1", "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "sent": {"tool": "create_thread", "prompt": "P", "expected": {"model": "claude-sonnet-5-5", "effort": "high"}, "actual": {"model": "claude-sonnet-5-5", "effort": "high"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "answer": {"outcome": "done", "threadId": "w1"}}}',
}
SHOWN_REVIEW = '{"key":"7419687f80b7267449159b3d2b775812","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"2026-11-01T00:00:00.000Z"}'
OLD_CHAT = {"home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":"chat-r1"}'}
REFUSED = {
    **LAUNCH_FILES,
    "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1", "reason": "quota"}',
}
SECOND_REFUSAL = {
    **LAUNCH_FILES,
    "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "refused", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w2", "reason": "again"}',
}
BOUND_CHAT = {
    "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"}}'
}
QUESTION = {**REMOTE_FILES, "work/q.md": "質問"}
REMOTE_CODEX = cloud_files(workerAI="Codex")
PENDING_THREAD = {
    **LAUNCH_FILES,
    "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "threadId": "w1"}',
}
PENDING_LAUNCH = {
    **LAUNCH_FILES,
    "state/harnexus-crew/launch/6279de90d3447943/pending.json": '{"status": "unknown", "tool": "create_thread", "arguments": {"prompt": "P", "target": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}, "title": "Impl TR1", "model": "claude-sonnet-5-5", "thinking": "high"}, "request": {"taskId": "TR1", "documentRefs": ["https://example.com/task"], "completionTarget": "draft_pr", "projectId": "project"}, "workspace": {"type": "project", "projectId": "project", "environment": {"type": "worktree"}}}',
}
T3_REVIEW = review_files(checkout="{{home}}/.t3/worktrees/ab12/repo")
CODEX_APPROVAL = '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"判定: LGTM"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'
CODEX_OK = {"codex": {"stdout": CODEX_APPROVAL}}
WATCH_OK = {"pr-wake": {"stdout": '{"watched":"https://github.com/o/r/pull/3"}\n'}}
WATCH_DETAILS = {
    "pr-wake": {
        "stdout": '{"watched":"https://github.com/o/r/pull/3","count":2,"nested":{"b":1,"a":[1,null]}}\n'
    }
}
CODEX_ANSWER = {
    "codex": {
        "stdout": '{"type":"thread.started","thread_id":"01a18d52-e03a-74c1-a50e-4e697b47172b"}\n{"type":"turn.started"}\n{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"answer"}}\n{"type":"turn.completed","usage":{"input_tokens":1,"output_tokens":1}}\n'
    }
}


def reply(tool, outcome, **fields):
    return {"match": {"tool": tool}, "answer": dict(version=1, outcome=outcome, **fields)}


def stub(program, **result):
    return {program: result}


def send(line):
    return {"send": line}


def frame(**members):
    return send(json.dumps(dict(v=1, **members), separators=(",", ":"), ensure_ascii=False))


def response(number, outcome, **extra):
    return frame(type="response", id=f"harnexus-crew-{number}", bridgeId="b1", outcome=outcome, **extra)


def turn(turn, thread, conversation, kind, text):
    return frame(
        type="event",
        event="turn",
        turnId=turn,
        threadId=thread,
        conversationId=conversation,
        kind=kind,
        text=text,
    )


def history(request, conversation, thread):
    return frame(type="request", id=request, op="history", conversationId=conversation, threadId=thread)


GREETING = [
    {"send": '{"v":1,"type":"hello","bridgeId":"b1","adapterId":"taskctl","mode":"write","versions":[1]}'},
    {"wait": 1},
]
READY = [
    *GREETING,
    {"send": '{"v":1,"type":"ready","bridgeId":"b1","bindings":[],"pending":[],"conflicts":[]}'},
    {"send": '{"v":1,"type":"request","id":"settle","op":"history","threadId":"none"}'},
    {"wait": 2},
]
LINK_EVENT = send(
    '{"v":1,"type":"event","event":"session_records","eventId":"e1","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"linked","linkedAt":null,"records":[]}'
)
RETRY_EVENT_3 = send(
    '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
)
RETRY_EVENT_4 = send(
    '{"v":1,"type":"event","event":"session_records","eventId":"e4","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
)
REVIEW_PROJECTS = {
    "content": [
        {"type": "text", "text": '{"projects":[{"projectId":"review-home","path":"{{home}}/review-home"}]}'}
    ]
}
LINKED = [
    *READY,
    LINK_EVENT,
    {"wait": 3},
]
REVIEW_PENDING = [
    *LINKED,
    {
        "send": '{"v":1,"type":"event","event":"session_records","eventId":"e2","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R9","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R9","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R9","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R9","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R9\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
    },
    {"wait": 5},
]
WITH_CHAT = [
    *LINKED,
    {
        "send": '{"v":1,"type":"event","event":"session_records","eventId":"e2","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
    },
    {"wait": 5},
]
PROJECTS = reply(
    "list_projects",
    "done",
    result={
        "projects": [
            {"projectId": "p-other", "path": "{{home}}/elsewhere"},
            {"projectId": "p-review", "path": "{{home}}/review-home"},
        ]
    },
)

OPENED = [
    reply(
        "cloud_open",
        "done",
        result={
            "threadId": "cloud-chat",
            "cloudSessionId": "session_01NfjPqrDm5ZNRA1m484J4Kt",
            "url": "https://claude.ai/code/session_01NfjPqrDm5ZNRA1m484J4Kt",
        },
    )
]
NAMED = [reply("name_thread", "done")]
REVIEW_CREATED = [PROJECTS, reply("create_thread", "done", threadId="r1", model="gpt-6.2-sol", effort="high")]
WORKER_CREATED = [reply("create_thread", "done", threadId="w1", model="gpt-6.1-terra", effort="xhigh")]


def case(name, expect, **fields):
    return name, fields, expect


adapter = partial(case, kind="session", argv=SERVE)
check = partial(case, argv=["check"])
cloud = partial(case, argv=LINK_SESSION, env=WORKER)
cloud_review = partial(
    case,
    argv=REVIEW,
    env=REMOTE,
    seed=SKILLS,
    git=candidate_repository("{{home}}/repo"),
    commands=CODEX_OK,
    files=REMOTE_FILES,
)
help = partial(case, compare=EXACT)
launch = partial(case, argv=LAUNCH, env=CALLER, seed=SKILLS, files=LAUNCH_FILES)
name = partial(case, argv=NAME, env=WORKER, seed=SKILLS, commands=WATCH_OK, files=LAUNCHED)
resolve = partial(case, env=CALLER, seed=SKILLS)
review = partial(
    case,
    argv=REVIEW,
    env=WORKER,
    seed=SKILLS,
    git=candidate_repository("{{home}}/.codex/worktrees/ab12/repo"),
    files=REVIEW_FILES,
)
state = partial(case, argv=LAUNCH_STATE, env=CALLER, seed=SKILLS)
