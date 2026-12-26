"""Template filling, run on the cases of the template tests through the Native build's probe."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from harness import jsonvalue
from harness.binaries import require_binary
from harness.cases import REPO


class NativeTemplateFilling(unittest.TestCase):
    def test_links_the_reviewer_prompt_to_the_files_beside_its_template(self):
        fixture = Fixture(self)
        fixture.configure({"templates": {"reviewer": str(SKILLS / "task-review-cycle" / "references" / "reviewer.md")}})

        def real(path):
            return os.path.realpath(SKILLS / path)

        ok, text = fixture.fill_prompt("reviewer", REVIEWER_FIELDS)

        self.assertIs(True, ok, text)
        self.assertIn(f"[$ai-code-review]({real('ai-code-review/SKILL.md')})", text)
        self.assertIn(f"({real('task-review-cycle/SKILL.md')}#レビュー時の確認事項)", text)
        self.assertIn(f"[返却方法]({real('task-review-cycle/references/reply-Codex.md')})", text)

    def test_explicit_links_match_the_standard_templates_for_each_route(self):
        fixture = Fixture(self)
        skills = shutil.copytree(SKILLS, fixture.root / "{task_id}")
        review = skills / "task-review-cycle/references"
        reviewer = review / "reviewer.md"
        worker = skills / "task-session-launch/references/worker.md"
        linked = fixture.root / "linked.md"
        linked.symlink_to(worker)
        fixture.configure({"templates": {"worker": str(linked), "reviewer": str(reviewer)}})

        for ai in ("Codex", "Claude"):
            (review / f"reply-{ai}.md").rename(review / f"reply-{ai.lower()}.md")

        fields = {**WORKER_FIELDS, "document_refs": "[doc](missing.md) {worker_skill}"}
        original = fixture.fill_prompt("worker", fields)
        worker.write_text(worker.read_text().replace("../../task-worker/SKILL.md", "{worker_skill}"))

        self.assertEqual(original, fixture.fill_prompt("worker", fields))
        self.assertTrue(original[0], original)
        self.assertIn(fields["document_refs"], original[1])
        self.assertIn(str(skills / "task-worker/SKILL.md"), original[1])

        legacy = reviewer.read_text()
        explicit = (
            legacy.replace("../../ai-code-review/SKILL.md", "{review_skill}")
            .replace("../SKILL.md", "{review_checklist}")
            .replace("reply-{reply_to}.md", "{reply_path}")
        )

        for route in ("Codex", "Claude", "Cloud", "Cursor", "T3"):
            with self.subTest(route):
                fields = {**REVIEWER_FIELDS, "reply_to": route}
                reviewer.write_text(legacy)
                original = fixture.fill_prompt("reviewer", fields)
                reviewer.write_text(explicit)
                rendered = fixture.fill_prompt("reviewer", fields)

                self.assertTrue(rendered[0], rendered)
                self.assertEqual(original, rendered)
                self.assertIn(f"reply-{route}.md".lower(), rendered[1].lower())
                self.assertIn("SKILL.md#レビュー時の確認事項", rendered[1])

    def test_refuses_unsupported_or_unsafe_targets(self):
        fixture = Fixture(self)
        template = fixture.root / "reviewer.md"
        fixture.configure({"templates": {"reviewer": str(template)}})

        for target in (
            "other.md",
            "../reply-{reply_to}.md",
            "/skills/reply-{reply_to}.md",
            "reply-{reply_to}.md#other",
            "{reply_path}/other",
        ):
            with self.subTest(target):
                template.write_text(f"[reply]({target})")

                ok, message = fixture.fill_prompt("reviewer", REVIEWER_FIELDS)

                self.assertFalse(ok)
                self.assertIn("unsupported template link", message)

        template.write_text("[reply]({reply_path})")
        ok, message = fixture.fill_prompt("reviewer", REVIEWER_FIELDS)

        self.assertFalse(ok)
        self.assertIn("which is not a file", message)

        for char in " #()\\":
            target = fixture.root / f"bad{char}name"
            target.touch()
            reply = fixture.root / "reply-Codex.md"
            reply.symlink_to(target)

            ok, message = fixture.fill_prompt("reviewer", REVIEWER_FIELDS)

            self.assertFalse(ok)
            self.assertIn("whose path has a space", message)
            reply.unlink()

    def test_refuses_a_config_it_cannot_use(self):
        for name, config, error in REFUSED_CONFIGS:
            with self.subTest(name):
                fixture = Fixture(self)
                fixture.configure(config)

                ok, message = fixture.fill_prompt("worker")

                self.assertIs(False, ok)
                self.assertIn(error, message)


class Fixture:
    def __init__(self, test):
        self.root = Path(os.path.realpath(tempfile.mkdtemp(prefix="harnexus-templates-")))
        test.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.home = self.root / "config"

    def configure(self, config):
        if config is None:
            return

        (self.home / "harnexus").mkdir(parents=True, exist_ok=True)
        (self.home / "harnexus" / "task.json").write_text(json.dumps(config), encoding="utf-8")

    def use_worker(self, template):
        self.configure({"templates": {"worker": str(template)}})

    def fill_prompt(self, kind, fields=None):
        """Returns (True, filled text) or (False, the refusal)."""
        fields = WORKER_FIELDS if fields is None else fields

        ran = subprocess.run(
            [
                require_binary("HARNEXUS_PROMPT_PROBE"),
                str(self.root),
                str(self.home),
                kind,
                *[f"{name}={value}" for name, value in fields.items()],
            ],
            capture_output=True,
        )

        if ran.returncode != 0:
            raise RuntimeError(f"probe exited {ran.returncode}: {ran.stderr.decode('utf-8', errors='replace')}")

        reply = jsonvalue.loads(ran.stdout.decode("utf-8"))
        if "prompt" in reply:
            return True, reply["prompt"]

        return False, reply.get("error", "")


SKILLS = REPO / "test" / "fixtures" / "task-skills"

WORKER_FIELDS = {"task_id": "TR1", "document_refs": "- /docs/agreement.md", "completion_target": "draft_pr"}
REVIEWER_FIELDS = {
    "task_id": "TR1",
    "document_refs": "- /docs/agreement.md",
    "worker_ai": "Codex",
    "reply_to": "Codex",
    "worker_chat_id": "worker",
    "checkout": "/checkout",
    "pr_url": "null",
    "base": "1" * 40,
    "head": "2" * 40,
}
REFUSED_CONFIGS = [
    ("a missing config", None, "harnexus/task.json does not exist; set templates.worker"),
    ("a config without the worker template", {"templates": {"reviewer": "/reviewer.md"}}, "templates.worker is not set in"),
    ("a relative template path", {"templates": {"worker": "worker.md"}}, "templates.worker must be an absolute path"),
    ("an unknown config field", {"templates": {}, "prompts": {}}, "is invalid"),
    (
        "a missing template",
        {"templates": {"worker": "/nonexistent/worker.md"}},
        "the worker template /nonexistent/worker.md: cannot read /nonexistent/worker.md",
    ),
]


if __name__ == "__main__":
    unittest.main()
