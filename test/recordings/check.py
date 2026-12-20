from . import given as g
from . import recorded as r

ROWS = [
    g.check(
        "check-anchor-and-field-led-targets",
        r.failed("the worker template <ROOT>/templates/worker.md: unknown template field {pr_url}"),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/notes/task.md": "",
            "templates/worker.md": "[note](notes/task.md#{task_id}) [id]({task_id}) [url]({pr_url})\n",
        },
    ),
    g.check(
        "check-empty-templates",
        r.result(0, stdout='{"templates":{"worker":null,"reviewer":null},"t3":null,"cursor":null}\n'),
        files={"config/harnexus/task.json": '{"templates": {}}'},
    ),
    g.check(
        "check-fixture-templates-ready",
        r.result(
            0,
            stdout='{"templates":{"worker":"<ROOT>/skills/task-session-launch/references/worker.md","reviewer":"<ROOT>/skills/task-review-cycle/references/reviewer.md"},"t3":{"ready":true},"cursor":{"ready":true}}\n',
        ),
        seed=g.SKILLS,
        files=g.CONFIG,
    ),
    g.check(
        "check-no-config",
        r.result(0, stdout='{"templates":{"worker":null,"reviewer":null},"t3":null,"cursor":null}\n'),
    ),
    g.check(
        "check-refuses-config-not-json",
        r.failed("<ROOT>/config/harnexus/task.json is not valid JSON"),
        files={"config/harnexus/task.json": "{"},
    ),
    g.check(
        "check-refuses-link-angle-brackets",
        r.failed(
            'the worker template <ROOT>/templates/worker.md: links to "<notes/task.md>"; write a relative target without angle brackets, spaces or a title'
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/notes/task.md": "",
            "templates/worker.md": "[n](<notes/task.md>)\n",
        },
    ),
    g.check(
        "check-refuses-link-field-with-a-path",
        r.failed(
            "the worker template <ROOT>/templates/worker.md: {document_refs} may hold only letters, digits, _ and - inside a link target"
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/notes/task.md": "",
            "templates/worker.md": "[n](notes/{document_refs}.md)\n",
        },
    ),
    g.check(
        "check-refuses-missing-link-after-code-span",
        r.failed(
            "the worker template <ROOT>/templates/worker.md: links to <ROOT>/templates/missing.md, which is not a file"
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/worker.md": "`[a](b.md)` then [c](missing.md)\n",
        },
    ),
    g.check(
        "check-refuses-template-that-is-a-directory",
        r.failed("the worker template <ROOT>/templates: cannot read <ROOT>/templates"),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates"}}',
            "templates/worker.md": "",
        },
    ),
    g.check(
        "check-refuses-unknown-config-field",
        r.failed('<ROOT>/config/harnexus/task.json is invalid: unknown field "prompts"'),
        files={"config/harnexus/task.json": '{"templates": {}, "prompts": {}}'},
    ),
    g.check(
        "check-reviewer-not-ready-for-t3",
        r.result(
            0,
            stdout='{"templates":{"worker":null,"reviewer":"<ROOT>/templates/reviewer.md"},"t3":{"ready":false,"reason":"the reviewer template <ROOT>/templates/reviewer.md: links to <ROOT>/refs/reply-T3.md, which is not a file"},"cursor":{"ready":false,"reason":"the reviewer template <ROOT>/templates/reviewer.md: links to <ROOT>/refs/reply-Cursor.md, which is not a file"}}\n',
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"reviewer": "{{root}}/templates/reviewer.md"}}',
            "templates/reviewer.md": "[reply](../refs/reply-{reply_to}.md)\n",
            "refs/reply-Codex.md": "",
            "refs/reply-Claude.md": "",
            "refs/reply-Cloud.md": "",
        },
    ),
    g.check(
        "check-reviewer-only",
        r.result(
            0,
            stdout='{"templates":{"worker":null,"reviewer":"<ROOT>/skills/task-review-cycle/references/reviewer.md"},"t3":{"ready":true},"cursor":{"ready":true}}\n',
        ),
        seed=g.SKILLS,
        files={
            "config/harnexus/task.json": '{"templates": {"reviewer": "{{root}}/skills/task-review-cycle/references/reviewer.md"}}'
        },
    ),
    g.check(
        "check-values-and-urls-stay",
        r.failed(
            "the worker template <ROOT>/templates/worker.md: links to <ROOT>/{task_id}.md, which is not a file"
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/linked.md": "",
            "templates/worker.md": "{{task_id}} is {task_id}\n{document_refs}\n[guide](https://example.com/guide) [local](/nowhere.md) [top](#top) [linked](linked.md) [escaped](../{{task_id}}.md)\n[ref][r]\n\n[r]: linked.md\n[注意]: 先に読むこと\n",
            "{{task_id}}.md": "",
        },
    ),
    g.check(
        "check-worker-only",
        r.result(
            0,
            stdout='{"templates":{"worker":"<ROOT>/skills/task-session-launch/references/worker.md","reviewer":null},"t3":null,"cursor":null}\n',
        ),
        seed=g.SKILLS,
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/skills/task-session-launch/references/worker.md"}}'
        },
    ),
]
