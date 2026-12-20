from . import given as g
from . import recorded as r

USAGE = "usage:\n  harnexus-crew adapter serve --id ADAPTER_ID\n"
INVALID_ID = "--id ADAPTER_ID is required: letters, digits, _ . -"


def usage_error(message):
    return r.result(2, stderr=USAGE + "harnexus-crew: " + message + "\n")


ROWS = [
    g.adapter(
        "adapter-serve-ask-outcomes",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"cloud_send","sessionId":"session_01AbC","text":"The user sent this to your Codex reviewer `R1` from its Review chat in the Codex App:\\n\\na\\n\\nPass it to the same reviewer: write it to a file and run `harnexus-crew review --request <your review request file> --ask <that file>`, then reply with the reviewer\'s answer as it is."}\n{"v":1,"type":"turn_output","turnId":"t1","text":"The Cloud session that ran this reviewer is not shown in a chat here, so its answer could not come back and the message was not sent. Link the worker\'s session with /cloud, or ask in the worker\'s chat.","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t1","status":"completed"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"cloud_send","sessionId":"session_01AbC","text":"The user sent this to your Codex reviewer `R1` from its Review chat in the Codex App:\\n\\nb\\n\\nPass it to the same reviewer: write it to a file and run `harnexus-crew review --request <your review request file> --ask <that file>`, then reply with the reviewer\'s answer as it is."}\n{"v":1,"type":"turn_end","turnId":"t2","status":"failed","message":"The message may or may not have reached the worker\'s session, so it is not sent again; check the worker\'s chat."}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"cloud_send","sessionId":"session_01AbC","text":"The user sent this to your Codex reviewer `R1` from its Review chat in the Codex App:\\n\\nc\\n\\nPass it to the same reviewer: write it to a file and run `harnexus-crew review --request <your review request file> --ask <that file>`, then reply with the reviewer\'s answer as it is."}\n{"v":1,"type":"turn_end","turnId":"t3","status":"failed","message":"The message was not sent (not_sent: down)."}\n{"v":1,"type":"request","id":"harnexus-crew-4","op":"cloud_send","sessionId":"session_01AbC","text":"The user sent this to your Codex reviewer `R1` from its Review chat in the Codex App:\\n\\nd\\n\\nPass it to the same reviewer: write it to a file and run `harnexus-crew review --request <your review request file> --ask <that file>`, then reply with the reviewer\'s answer as it is."}\n{"v":1,"type":"turn_end","turnId":"t4","status":"failed","message":"The message was not sent (rejected)."}\n',
            files=r.NO_PENDING,
        ),
        steps=[
            *g.READY,
            g.turn("t1", "chat-r1", "R1", "input", "a"),
            {"wait": 3},
            g.response(1, "rejected", reason="not_linked"),
            {"wait": 5},
            g.turn("t2", "chat-r1", "R1", "input", "b"),
            {"wait": 6},
            g.response(2, "unknown"),
            {"wait": 7},
            g.turn("t3", "chat-r1", "R1", "input", "c"),
            {"wait": 8},
            g.response(3, "not_sent", reason="down"),
            {"wait": 9},
            g.turn("t4", "chat-r1", "R1", "input", "d"),
            {"wait": 10},
            g.response(4, "rejected"),
            {"wait": 11},
        ],
        snapshot=["state"],
        files=g.BOUND_CHAT,
    ),
    g.adapter(
        "adapter-serve-ask-reviewer",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"},{"conversationId":"R2","threadId":"chat-r2"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"cloud_send","sessionId":"session_01AbC","text":"The user sent this to your Codex reviewer `R1` from its Review chat in the Codex App:\\n\\nB1 は？\\n\\nPass it to the same reviewer: write it to a file and run `harnexus-crew review --request <your review request file> --ask <that file>`, then reply with the reviewer\'s answer as it is."}\n{"v":1,"type":"turn_output","turnId":"t1","text":"Sent to the worker running this reviewer, which passes it on; the reviewer\'s answer appears here once the worker\'s session is copied.","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t1","status":"completed"}\n{"v":1,"type":"turn_output","turnId":"t2","text":"The Cloud session that ran this reviewer is not shown in a chat here, so its answer could not come back and the message was not sent. Link the worker\'s session with /cloud, or ask in the worker\'s chat.","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t2","status":"completed"}\n{"v":1,"type":"response","id":"h1","outcome":"done","entries":[{"role":"assistant","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._","at":"<TIME>"},{"role":"user","text":"B1 は？","at":"<TIME>"},{"role":"assistant","text":"Sent to the worker running this reviewer, which passes it on; the reviewer\'s answer appears here once the worker\'s session is copied.","at":"<TIME>"}]}\n',
            files=r.NO_PENDING,
        ),
        steps=[
            *g.READY,
            g.turn("t1", "chat-r1", "R1", "input", "B1 は？"),
            {"wait": 3},
            g.response(1, "done"),
            {"wait": 5},
            g.turn("t2", "chat-r2", "R2", "input", "hello"),
            {"wait": 7},
            g.history("h1", "R1", "chat-r1"),
            {"wait": 8},
        ],
        snapshot=["state"],
        files={
            "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"},"R2":"chat-r2"}',
            "home/.local/state/harnexus/cloud-reviews/7419687f80b7267449159b3d2b775812.json": '{"key":"7419687f80b7267449159b3d2b775812","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"2026-11-01T00:00:00.000Z"}',
        },
    ),
    g.adapter(
        "adapter-serve-bad-lines",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n',
            stderr='{"time":"<TIME>","step":"line_invalid"}\n{"time":"<TIME>","step":"line_invalid"}\n{"time":"<TIME>","step":"line_invalid"}\n{"time":"<TIME>","step":"line_unknown","type":"bogus"}\n{"time":"<TIME>","step":"line_unknown"}\n{"time":"<TIME>","step":"line_invalid"}\n{"time":"<TIME>","step":"line_invalid"}\n',
        ),
        steps=[
            g.send("not json"),
            g.send('{"type":"hello"}'),
            g.send('{"v":2,"type":"hello"}'),
            g.send('{"v":1,"type":"bogus"}'),
            g.send('{"v":1}'),
            g.send("[1,2]"),
            g.send('{"v":1,"type":"event","event":"unknown_event"}'),
            g.send(""),
            g.send('{"v":1,"type":"response","id":"nobody","outcome":"done"}'),
            g.send('{"v":1,"type":"request","op":"other","id":"x"}'),
            g.send(
                '{"v":1,"type":"hello","bridgeId":"b1","adapterId":"taskctl","mode":"write","versions":[1]}'
            ),
            {"wait": 1},
        ],
    ),
    g.case(
        "adapter-serve-crlf-and-unterminated-last-line",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n{"v":1,"type":"response","id":"h1","outcome":"done","entries":[]}\n',
        ),
        argv=g.SERVE,
        stdin='{"v":1,"type":"hello","mode":"write","versions":[1]}\r\n{"v":1,"type":"request","id":"h1","op":"history","threadId":"t"}',
        compare=g.EXACT,
    ),
    g.adapter(
        "adapter-serve-observe-refused",
        r.result(
            0,
            stdout='{"v":1,"type":"turn_end","turnId":"t1","status":"failed","message":"harnexus-crew does not serve this bridge."}\n',
            stderr='{"time":"<TIME>","step":"mode_refused","message":"harnexus-crew serves only a bridge in write mode; set \\"mode\\": \\"write\\" in harnexus\'s connection.json."}\n',
        ),
        steps=[
            g.send(
                '{"v":1,"type":"hello","bridgeId":"b1","adapterId":"taskctl","mode":"observe","versions":[1]}'
            ),
            g.send('{"v":1,"type":"ready","bridgeId":"b1","bindings":[],"pending":[],"conflicts":[]}'),
            g.turn("t1", "x", "R1", "opened", ""),
            {"wait": 1},
        ],
    ),
    g.adapter(
        "adapter-serve-version-refused",
        r.result(
            0,
            stdout='{"v":1,"type":"turn_end","turnId":"t1","status":"failed","message":"harnexus-crew does not serve this bridge."}\n',
            stderr='{"time":"<TIME>","step":"version_refused"}\n',
        ),
        steps=[
            g.send('{"v":1,"type":"hello","bridgeId":"b1","mode":"write","versions":[2,3]}'),
            g.send('{"v":1,"type":"ready","bridgeId":"b1","bindings":[],"conflicts":[]}'),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e1","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"linked","linkedAt":null,"records":[]}'
            ),
            g.turn("t1", "x", "R1", "input", "hi"),
            {"wait": 1},
        ],
    ),
    g.adapter(
        "adapter-serve-write-bound-event",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R4","threadId":"chat-different"}]}\n{"v":1,"type":"response","id":"h1","outcome":"done","entries":[]}\n',
            stderr='{"time":"<TIME>","step":"binding_differs","conversationId":"R4"}\n{"time":"<TIME>","step":"binding_conflicts","threads":["chat-x"]}\n',
            files={
                **r.NO_PENDING,
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R4":"chat-different","R3":{"threadId":"chat-r3","session":null},"R5":{"threadId":"chat-r5","session":null}}',
            },
        ),
        steps=[
            *g.GREETING,
            g.send(
                '{"v":1,"type":"ready","bridgeId":"b1","bindings":[{"conversationId":"R3","threadId":"chat-r3"},{"conversationId":"R4","threadId":"chat-r4"}],"pending":[],"conflicts":["chat-x"]}'
            ),
            g.send(
                '{"v":1,"type":"event","event":"conversation_bound","conversationId":"R5","threadId":"chat-r5"}'
            ),
            g.send(
                '{"v":1,"type":"event","event":"conversation_bound","conversationId":"R3","threadId":"chat-r3"}'
            ),
            g.history("h1", "R5", "chat-r5"),
            {"wait": 2},
        ],
        files={"home/.local/state/harnexus/cloud-reviews/chats.json": '{"R4":"chat-different"}'},
    ),
    g.adapter(
        "adapter-serve-write-chat-unbound",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-old"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"list_projects","callerThreadId":"parent-chat"}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"create_conversation","conversationId":"R1","callerThreadId":"parent-chat","arguments":{"target":{"type":"project","projectId":"review-home","environment":{"type":"local"}},"title":"☁️ Review｜harnexus-1","model":"claude-sonnet-5-5"}}\n{"v":1,"type":"turn_output","turnId":"t1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t1","status":"completed"}\n',
            keys=r.POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-new","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-new","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.WITH_CHAT,
            g.response(1, "rejected", reason="unbound"),
            {"wait": 6},
            g.send(
                '{"v":1,"type":"response","id":"harnexus-crew-2","bridgeId":"b1","outcome":"done","result":{"content":[{"type":"text","text":"{\\"projects\\":[{\\"projectId\\":\\"review-home\\",\\"path\\":\\"{{home}}/review-home\\"}]}"}]}}'
            ),
            {"wait": 7},
            g.response(3, "done", threadId="chat-new"),
            g.turn("t1", "chat-new", "R1", "opened", ""),
            {"wait": 9},
        ],
        files={
            "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-old","session":null}}'
        },
    ),
    g.adapter(
        "adapter-serve-write-create-unknown",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"list_projects","callerThreadId":"parent-chat"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"create_conversation","conversationId":"R9","callerThreadId":"parent-chat","arguments":{"target":{"type":"project","projectId":"review-home","environment":{"type":"local"}},"title":"☁️ Review｜harnexus-1","model":"claude-sonnet-5-5"}}\n{"v":1,"type":"turn_output","turnId":"t1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R9` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t1","status":"completed"}\n{"v":1,"type":"observed","eventId":"e3"}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"post","conversationId":"R9","text":"判定: LGTM bbb2222\\n\\n_Codex reviewer `R9` on `bbb2222`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n',
            keys=[
                {"text": "R9\x00aaa1111\x00\x00判定: LGTM aaa1111", "length": 32},
                {"text": "R9\x00bbb2222\x00\x00判定: LGTM bbb2222", "length": 32},
            ],
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-bbb2222-R9",\n "excluded": [],\n "taken": [\n  "{{key:0}}",\n  "{{key:1}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.reserved": '{"reservedAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R9":{"threadId":"chat-r9","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R9","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r9","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.json": '{"key":"{{key:1}}","reviewer":"R9","verdict":"LGTM","taskId":"harnexus-1","head":"bbb2222","answer":"判定: LGTM bbb2222","sent":true,"threadId":"chat-r9","shownAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.REVIEW_PENDING,
            g.send(
                '{"v":1,"type":"response","id":"harnexus-crew-1","bridgeId":"b1","outcome":"done","result":{"content":[{"type":"text","text":"{\\"projects\\":[{\\"projectId\\":\\"review-home\\",\\"path\\":\\"{{home}}/review-home\\"}]}"}]}}'
            ),
            {"wait": 6},
            g.response(2, "unknown", threadId="chat-r9"),
            g.turn("t1", "chat-r9", "R9", "opened", ""),
            {"wait": 8},
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R9","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R9","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R9","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R9","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R9\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}},{"type":"assistant","uuid":"a-t-bbb2222-R9","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-bbb2222-R9","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-bbb2222-R9","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-bbb2222-R9","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"bbb2222\\",\\n \\"reviewer\\": \\"R9\\",\\n \\"answer\\": \\"判定: LGTM bbb2222\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 10},
            g.response(3, "done"),
        ],
    ),
    g.adapter(
        "adapter-serve-write-existing-conversation",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"list_projects","callerThreadId":"parent-chat"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"create_conversation","conversationId":"R9","callerThreadId":"parent-chat","arguments":{"target":{"type":"project","projectId":"review-home","environment":{"type":"local"}},"title":"☁️ Review｜harnexus-1","model":"claude-sonnet-5-5"}}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"post","conversationId":"R9","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R9` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n',
            keys=r.OTHER_POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R9",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R9":{"threadId":"chat-r9","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R9","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r9","shownAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.REVIEW_PENDING,
            g.send(
                '{"v":1,"type":"response","id":"harnexus-crew-1","bridgeId":"b1","outcome":"done","result":{"content":[{"type":"text","text":"{\\"projects\\":[{\\"projectId\\":\\"review-home\\",\\"path\\":\\"{{home}}/review-home\\"}]}"}]}}'
            ),
            {"wait": 6},
            g.response(2, "done", threadId="chat-r9", existing=True),
            {"wait": 7},
            g.response(3, "done"),
        ],
    ),
    g.adapter(
        "adapter-serve-write-missed-opening",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"first review text"}\n{"v":1,"type":"response","id":"h1","outcome":"done","entries":[]}\n',
            files={
                **r.NO_PENDING,
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"}}',
            },
        ),
        steps=[
            *g.GREETING,
            g.send(
                '{"v":1,"type":"ready","bridgeId":"b1","bindings":[{"conversationId":"R1","threadId":"chat-r1"}],"pending":[],"conflicts":[]}'
            ),
            {"wait": 2},
            g.response(1, "done"),
            g.history("h1", "R1", "chat-r1"),
            {"wait": 3},
        ],
        files={
            "state/harnexus-crew/cloud-observe/opening/a791366f6f620125.json": '{"key":"7419687f80b7267449159b3d2b775812","text":"first review text","sessionId":"session_01AbC","showing":false}'
        },
    ),
    g.adapter(
        "adapter-serve-write-no-project",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"list_projects","callerThreadId":"parent-chat"}\n{"v":1,"type":"observed","eventId":"e3"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"list_projects","callerThreadId":"parent-chat"}\n',
            keys=r.OTHER_POST_KEYS,
            files={
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R9",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}',
                "state/harnexus-crew/cloud-observe/pending.json": '[\n {\n  "parentThreadId": "parent-chat",\n  "sessionId": "session_01AbC",\n  "review": {\n   "key": "{{key:0}}",\n   "reviewer": "R9",\n   "verdict": "LGTM",\n   "taskId": "harnexus-1",\n   "head": "aaa1111",\n   "answer": "判定: LGTM aaa1111"\n  }\n }\n]',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R9","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111"}',
            },
        ),
        steps=[
            *g.REVIEW_PENDING,
            g.send(
                '{"v":1,"type":"response","id":"harnexus-crew-1","bridgeId":"b1","outcome":"done","result":{"content":[{"type":"text","text":"{\\"projects\\":[{\\"projectId\\":\\"other\\",\\"path\\":\\"/elsewhere\\"}]}"}]}}'
            ),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R9","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R9","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R9","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R9","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R9\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 7},
            g.response(2, "not_sent", reason="down"),
        ],
    ),
    g.adapter(
        "adapter-serve-write-open-chat",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"list_projects","callerThreadId":"parent-chat"}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"create_conversation","conversationId":"R2","callerThreadId":"parent-chat","arguments":{"target":{"type":"project","projectId":"review-home","environment":{"type":"local"}},"title":"☁️ Review｜harnexus-1","model":"claude-sonnet-5-5"}}\n{"v":1,"type":"turn_output","turnId":"t1","text":"判定: LGTM bbb2222\\n\\n_Codex reviewer `R2` on `bbb2222`, run in a Cloud session. Ask for changes in the worker\'s chat._","phase":"final"}\n{"v":1,"type":"turn_end","turnId":"t1","status":"completed"}\n',
            keys=[
                {"text": "R1\x00aaa1111\x00\x00判定: LGTM aaa1111", "length": 32},
                {"text": "R2\x00bbb2222\x00\x00判定: LGTM bbb2222", "length": 32},
            ],
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-bbb2222-R2",\n "excluded": [],\n "taken": [\n  "{{key:0}}",\n  "{{key:1}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"},"R2":{"threadId":"chat-r2","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.reserved": '{"reservedAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.json": '{"key":"{{key:1}}","reviewer":"R2","verdict":"LGTM","taskId":"harnexus-1","head":"bbb2222","answer":"判定: LGTM bbb2222","sent":true,"threadId":"chat-r2","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.LINKED,
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e2","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}},{"type":"assistant","uuid":"a-t-bbb2222-R2","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-bbb2222-R2","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-bbb2222-R2","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-bbb2222-R2","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"bbb2222\\",\\n \\"reviewer\\": \\"R2\\",\\n \\"answer\\": \\"判定: LGTM bbb2222\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 5},
            g.response(1, "done", threadId="chat-r1"),
            {"wait": 6},
            g.send(
                '{"v":1,"type":"response","id":"harnexus-crew-2","bridgeId":"b1","outcome":"done","result":{"content":[{"type":"text","text":"{\\"projects\\":[{\\"projectId\\":\\"review-home\\",\\"path\\":\\"{{home}}/review-home\\"}]}"}]}}'
            ),
            {"wait": 7},
            g.response(3, "done", threadId="chat-r2"),
            g.turn("t1", "chat-r2", "R2", "opened", ""),
            {"wait": 9},
        ],
        files=g.BOUND_CHAT,
    ),
    g.adapter(
        "adapter-serve-write-post-to-chat",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"observed","eventId":"e3"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"post","conversationId":"R1","text":"判定: LGTM bbb2222\\n\\n_Codex reviewer `R1` on `bbb2222`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n',
            keys=r.TWO_POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-bbb2222-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}",\n  "{{key:1}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.json": '{"key":"{{key:1}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"bbb2222","answer":"判定: LGTM bbb2222","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.reserved": '{"reservedAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.WITH_CHAT,
            g.response(1, "done", threadId="chat-r1"),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}},{"type":"assistant","uuid":"a-t-bbb2222-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-bbb2222-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-bbb2222-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-bbb2222-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"bbb2222\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM bbb2222\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 7},
            g.response(2, "done"),
        ],
        files=g.OLD_CHAT,
    ),
    g.adapter(
        "adapter-serve-write-refused-then-shown",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"observed","eventId":"e3"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"observed","eventId":"e4"}\n{"v":1,"type":"request","id":"harnexus-crew-3","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n',
            keys=r.POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.WITH_CHAT,
            g.response(1, "rejected", reason="binding_conflict"),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 7},
            g.response(2, "invalid"),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e4","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 9},
            g.response(3, "done"),
        ],
        files=g.OLD_CHAT,
    ),
    g.adapter(
        "adapter-serve-write-retry-outcomes",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"response","id":"settle","outcome":"done","entries":[]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n{"v":1,"type":"request","id":"harnexus-crew-1","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"observed","eventId":"e3"}\n{"v":1,"type":"request","id":"harnexus-crew-2","op":"post","conversationId":"R1","text":"判定: LGTM aaa1111\\n\\n_Codex reviewer `R1` on `aaa1111`, run in a Cloud session. Ask for changes in the worker\'s chat._"}\n{"v":1,"type":"observed","eventId":"e4"}\n',
            keys=r.POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-aaa1111-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":{"threadId":"chat-r1","session":"session_01AbC"}}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.reserved": '{"reservedAt":"<TIME>"}',
            },
        ),
        steps=[
            *g.WITH_CHAT,
            g.response(1, "not_sent", reason="busy"),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e3","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 7},
            g.response(2, "unknown", reason="busy"),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e4","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 8},
        ],
        files=g.OLD_CHAT,
    ),
    g.adapter(
        "adapter-serve-write-skips-sent-and-reserved",
        r.result(
            0,
            stdout='{"v":1,"type":"hello","adapterId":"taskctl","bindings":[{"conversationId":"R1","threadId":"chat-r1"}]}\n{"v":1,"type":"observed","eventId":"e1"}\n{"v":1,"type":"observed","eventId":"e2"}\n',
            keys=r.TWO_POST_KEYS,
            files={
                **r.NO_PENDING,
                "state/harnexus-crew/cloud-observe/sessions/session_01AbC.json": '{\n "sessionId": "session_01AbC",\n "parentThreadId": "parent-chat",\n "baseline": {\n  "uuid": null,\n  "estimated": false,\n  "at": "<TIME>"\n },\n "cursor": "u-t-bbb2222-R1",\n "excluded": [],\n "taken": [\n  "{{key:0}}",\n  "{{key:1}}"\n ]\n}',
                "home/.local/state/harnexus/cloud-reviews/chats.json": '{"R1":"chat-r1"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:0}}.json": '{"key":"{{key:0}}","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"<TIME>"}',
                "home/.local/state/harnexus/cloud-reviews/{{key:1}}.reserved": "{}",
            },
        ),
        steps=[
            *g.GREETING,
            g.send('{"v":1,"type":"ready","bridgeId":"b1","bindings":[],"pending":[],"conflicts":[]}'),
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e1","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"linked","linkedAt":null,"records":[]}'
            ),
            {"wait": 2},
            g.send(
                '{"v":1,"type":"event","event":"session_records","eventId":"e2","sessionId":"session_01AbC","parentThreadId":"parent-chat","link":"parent-chat","shownBefore":null,"phase":"continued","records":[{"type":"assistant","uuid":"a-t-aaa1111-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-aaa1111-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-aaa1111-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-aaa1111-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"aaa1111\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM aaa1111\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}},{"type":"assistant","uuid":"a-t-bbb2222-R1","message":{"role":"assistant","content":[{"type":"tool_use","id":"t-bbb2222-R1","name":"Bash","input":{}}]}},{"type":"user","uuid":"u-t-bbb2222-R1","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t-bbb2222-R1","content":"{\\n \\"status\\": \\"completed\\",\\n \\"verdict\\": \\"LGTM\\",\\n \\"taskId\\": \\"harnexus-1\\",\\n \\"base\\": \\"b1\\",\\n \\"head\\": \\"bbb2222\\",\\n \\"reviewer\\": \\"R1\\",\\n \\"answer\\": \\"判定: LGTM bbb2222\\",\\n \\"state\\": \\"/tmp/state.json\\"\\n}","is_error":false}]}}]}'
            ),
            {"wait": 3},
        ],
        files={
            **g.OLD_CHAT,
            "home/.local/state/harnexus/cloud-reviews/7419687f80b7267449159b3d2b775812.json": '{"key":"7419687f80b7267449159b3d2b775812","reviewer":"R1","verdict":"LGTM","taskId":"harnexus-1","head":"aaa1111","answer":"判定: LGTM aaa1111","sent":true,"threadId":"chat-r1","shownAt":"2026-11-01T00:00:00.000Z"}',
            "home/.local/state/harnexus/cloud-reviews/69a672596356f0cb4c8243a03754317f.reserved": "{}",
        },
    ),
    g.case("adapter-usage-help", r.result(0, stdout=USAGE), compare=g.EXACT, argv=["adapter", "-h"]),
    g.case("adapter-usage-long-help", r.result(0, stdout=USAGE), argv=["adapter", "--help", "serve"]),
    g.case("adapter-usage-none", usage_error("expected serve"), argv=["adapter"]),
    g.case(
        "adapter-usage-serve-ambiguous-value",
        usage_error(
            "Option '--id' argument is ambiguous.\nDid you forget to specify the option argument for '--id'?\nTo specify an option argument starting with a dash use '--id=-XYZ'."
        ),
        argv=["adapter", "serve", "--id", "-x"],
    ),
    g.case(
        "adapter-usage-serve-bad-id", usage_error(INVALID_ID), argv=["adapter", "serve", "--id", "bad id!"]
    ),
    g.case(
        "adapter-usage-serve-long-id", usage_error(INVALID_ID), argv=["adapter", "serve", "--id", "a" * 65]
    ),
    g.case(
        "adapter-usage-serve-missing-value",
        usage_error("Option '--id <value>' argument missing"),
        argv=["adapter", "serve", "--id"],
    ),
    g.case(
        "adapter-usage-serve-stray-argument",
        usage_error("Unexpected argument 'extra'. This command does not take positional arguments"),
        argv=["adapter", "serve", "--id", "x", "extra"],
    ),
    g.case(
        "adapter-usage-serve-unknown-option",
        usage_error("Unknown option '--help'"),
        argv=["adapter", "serve", "--help"],
    ),
    g.case("adapter-usage-serve-without-id", usage_error(INVALID_ID), argv=["adapter", "serve"]),
    g.case("adapter-usage-unknown", usage_error("unknown adapter command bogus"), argv=["adapter", "bogus"]),
]
