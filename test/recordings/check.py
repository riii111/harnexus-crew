from . import given as g
from . import recorded as r

ROWS = [
    g.check(
        "check-refuses-reviewer-field-in-worker",
        r.failed("the worker template <ROOT>/templates/worker.md: unknown template field {pr_url}"),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/worker.md": "[url]({pr_url})\n",
        },
    ),
    g.check(
        "check-empty-templates",
        r.result(0, stdout='{"templates":{"worker":null,"reviewer":null},"cursor":null}\n'),
        files={"config/harnexus/task.json": '{"templates": {}}'},
    ),
    g.check(
        "check-fixture-templates-ready",
        r.result(
            0,
            stdout='{"templates":{"worker":"<ROOT>/skills/task-session-launch/references/worker.md","reviewer":"<ROOT>/skills/task-review-cycle/references/reviewer.md"},"cursor":{"ready":true}}\n',
        ),
        seed=g.SKILLS,
        files=g.CONFIG,
    ),
    g.check(
        "check-no-config",
        r.result(0, stdout='{"templates":{"worker":null,"reviewer":null},"cursor":null}\n'),
    ),
    g.check(
        "check-refuses-config-not-json",
        r.failed("<ROOT>/config/harnexus/task.json is not valid JSON"),
        files={"config/harnexus/task.json": "{"},
    ),
    g.check(
        "check-refuses-unsupported-relative-links",
        r.failed(
            "the worker template <ROOT>/templates/worker.md: unsupported template link; use an explicit link field or an absolute target"
        ),
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/templates/worker.md"}}',
            "templates/worker.md": "[n](notes/task.md)\n",
            "templates/notes/task.md": "",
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
        "check-reviewer-only",
        r.result(
            0,
            stdout='{"templates":{"worker":null,"reviewer":"<ROOT>/skills/task-review-cycle/references/reviewer.md"},"cursor":{"ready":true}}\n',
        ),
        seed=g.SKILLS,
        files={
            "config/harnexus/task.json": '{"templates": {"reviewer": "{{root}}/skills/task-review-cycle/references/reviewer.md"}}'
        },
    ),
    g.check(
        "check-worker-only",
        r.result(
            0,
            stdout='{"templates":{"worker":"<ROOT>/skills/task-session-launch/references/worker.md","reviewer":null},"cursor":null}\n',
        ),
        seed=g.SKILLS,
        files={
            "config/harnexus/task.json": '{"templates": {"worker": "{{root}}/skills/task-session-launch/references/worker.md"}}'
        },
    ),
]
