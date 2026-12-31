"""Exercise the optional Skills installer and the native launch → host gate → review path."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from harness.cases import REPO
from harness.rig import with_rig
from recordings import inputs

GEN = "dc15c29c-c304-463b-bdc2-387bb2b667d4"
# A saved receipt for project/TR1 predating this run; recovery depends on keeping its ID.
LAUNCH_KEY = "6279de90d3447943af68adb859566212905659cbeb09be941bf6d2841673a0ac"
LAUNCH_EVENT = "crew-launch-" + LAUNCH_KEY
REQUEST = "launch.json"
GATED = ["launch", "--request", REQUEST, "--autonomy-generation", GEN]
INSTALL = REPO / "scripts" / "link-autonomy-skills.py"


def scenario(name, outcomes, body, *, extra_env=None):
    base = inputs("launch-creates-worker")
    base.update(name=name, argv=[], bridge=None, commands={})
    base["env"] = {"CODEX_THREAD_ID": "caller", "HARNEXUS_CALL_SOCKET": "off", **(extra_env or {})}

    if outcomes:
        base["env"]["HARNEXUS_CALL_SOCKET"] = "{{bridge}}"
        base["bridge"] = [{"match": {"tool": "autonomy_delegate"}, "answer": outcome} for outcome in outcomes]

    return with_rig(base, body)


class AutonomyLaunch(unittest.TestCase):
    def test_not_sent_reuses_the_same_generation_bound_launch_and_worker_settings(self):
        answer = {"outcome": "done", "threadId": "w1", "model": "opus", "effort": "xhigh"}
        argv = [*GATED, "--model", "opus", "--thinking", "xhigh"]

        def exercise(rig):
            first = rig.run(argv)
            confirmed = rig.run(argv)
            repeated = rig.run(argv)
            later = rig.run([*GATED[:-1], "later"])
            return first, confirmed, repeated, later

        result = scenario("autonomy-retry", [{"outcome": "not_sent"}, answer], exercise)
        first, confirmed, repeated, later = result.result
        raw, retried = map(json.loads, result.requests)
        payload = raw["arguments"]
        sent = payload["arguments"]
        record = next(json.loads(v) for k, v in result.files.items() if k.endswith("/state.json"))

        self.assertNotEqual(0, first["code"])
        self.assertEqual(0, confirmed["code"], confirmed)
        self.assertEqual("w1", json.loads(repeated["stdout"])["existing"])
        self.assertNotEqual(0, later["code"])
        self.assertEqual(raw, retried)
        self.assertEqual(("caller", "autonomy_delegate"), (raw["threadId"], raw["tool"]))
        self.assertEqual(GEN, payload["generation"])
        self.assertEqual(LAUNCH_EVENT, payload["eventId"])
        self.assertEqual(("opus", "xhigh", "project"), (sent["model"], sent["thinking"], sent["target"]["projectId"]))
        # To let the wording change, check each rule the worker must keep by its key phrase.
        self.assertIn(json.dumps({"threadId": "caller"}, separators=(",", ":")), sent["prompt"])
        self.assertIn("harnexus autonomy send --request", sent["prompt"])
        self.assertIn("autonomy_send", sent["prompt"])
        self.assertIn("current_thread_id", sent["prompt"])
        self.assertIn("CLIを使えなければレビューを依頼済みにせず", sent["prompt"])
        self.assertIn("追加の worker と通常経路の reviewer は起動しない", sent["prompt"])
        self.assertNotIn("PR監視は起動しない", sent["prompt"])
        self.assertIn("後から親に頼まれて作った場合も", sent["prompt"])
        self.assertIn("harnexus-crew name --pr", sent["prompt"])
        self.assertIn("親への完了報告に含める", sent["prompt"])
        self.assertIn("親へは転送しない", sent["prompt"])
        self.assertNotIn("作業を再開しない", sent["prompt"])
        self.assertIn("PRの更新は元の委任と担当の通常手順に従い、本人の保留を優先する", sent["prompt"])
        self.assertNotIn("届いた指摘はこのPRの範囲で直して push する", sent["prompt"])
        self.assertIn("親への報告・相談と再レビューの依頼は送らず", sent["prompt"])
        self.assertIn("範囲外の指摘は手を付けずに残す", sent["prompt"])
        self.assertIn("同じファイルと内容", sent["prompt"])
        self.assertIn("別経路での送信・起動もしない", sent["prompt"])
        self.assertIn(f"--autonomy-generation {GEN}", sent["prompt"])
        self.assertIn("送信元と base・head", sent["prompt"])
        self.assertEqual(("caller", GEN), (record["parentThreadId"], record["autonomyGeneration"]))

    def test_lost_or_unrecognized_host_answer_is_unknown_and_blocks_another_attempt(self):
        result = scenario("autonomy-unknown", ["drop"], lambda rig: (rig.run(GATED), rig.run(GATED)))
        pending = next(json.loads(v) for k, v in result.files.items() if k.endswith("/pending.json"))

        self.assertTrue(all(step["code"] != 0 for step in result.result))
        self.assertEqual(1, len(result.requests))
        self.assertEqual(("unknown", GEN, LAUNCH_EVENT),
                         (pending["status"], pending["autonomyGeneration"], pending["autonomyEventId"]))

    def test_both_state_views_keep_the_creation_binding_when_the_thread_id_is_missing(self):
        def exercise(rig):
            failed = rig.run(GATED)
            detail = rig.run(["state", "--request", REQUEST])
            parent = rig.run(["state", "--parent", "caller", "--generation", GEN])
            return failed, detail, parent, rig.run(GATED)

        for answer, expected in [
            ({"outcome": "done", "bound": False}, False),
            ({"outcome": "done", "bound": True}, True),
            ({"outcome": "done", "bound": None}, None),
            ({"outcome": "unknown", "bound": False}, None),
        ]:
            with self.subTest(answer=answer):
                result = scenario("pending-binding", [answer], exercise)
                failed, detail, parent, retry = result.result
                session, = json.loads(parent["stdout"])["sessions"]

                self.assertEqual((1, 0, 0, 1), (failed["code"], detail["code"], parent["code"], retry["code"]))
                self.assertEqual(1, len(result.requests))

                for view in (session, json.loads(detail["stdout"])):
                    self.assertEqual("unknown", view["pending"])
                    self.assertIs(view["autonomyBound"], expected)

    def test_rejected_generation_cannot_fall_back_to_ordinary_launch(self):
        reject = {"outcome": "rejected", "message": "inactive"}
        result = scenario("autonomy-inactive", [reject], lambda rig: rig.run(GATED))

        self.assertNotEqual(0, result.result["code"])
        self.assertEqual(["autonomy_delegate"], [json.loads(line)["tool"] for line in result.requests])
        self.assertFalse(any(k.endswith(("/state.json", "/pending.json")) for k in result.files))

    def test_unsupported_hosts_are_not_substituted(self):
        for env in ({"T3CODE_THREAD_ID": "t3"}, {"HARNEXUS_EXECUTION_ENV": "cloud"}, {}):
            with self.subTest(env=env):
                result = scenario("autonomy-no-host", None, lambda rig: rig.run(GATED), extra_env=env)

                self.assertNotEqual(0, result.result["code"])
                self.assertEqual([], result.commands)
                self.assertEqual([], result.requests)


class AutonomyReview(unittest.TestCase):
    def test_worker_requests_each_candidate_and_reuses_reviewer(self):
        launch = inputs("launch-creates-worker")
        review = inputs("review-creates-reviewer")
        launch.update(name="autonomy-worker-review", argv=[], git=review["git"])
        launch["env"]["FAKE_AUTONOMOUS_WORKER"] = "w1"
        launch["files"].update(review["files"])
        launch["files"]["config/harnexus/models.json"] = '{"reviewer":{"model":"configured-reviewer","thinking":"high"}}'
        impact = {"topics": {"rollout": {"applies": False, "basis": "no deploy starts on merge"}},
                  "conditions": [{"id": "c1", "when": "after_merge", "owner": "worker", "trigger": "next data refresh",
                                  "done": "the screen shows the expected values"}]}
        launch["files"]["work/review.json"] = json.dumps(dict(json.loads(launch["files"]["work/review.json"]), impact=impact))
        launch["bridge"] = [
            {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "threadId": "w1"}},
            review["bridge"][0],
            {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "threadId": "r1"}},
            {"match": {"tool": "autonomy_send"}, "answer": {"outcome": "done", "threadId": "r1"}},
        ]
        review_args = ["review", "--request", "review.json", "--autonomy-generation", GEN]

        def exercise(rig):
            started = rig.run(GATED)
            rig.sandbox.env["CODEX_THREAD_ID"] = "w1"
            first = rig.run(review_args)
            duplicate = rig.run(review_args)
            first_state = json.loads(rig.run(["state", "--request", "review.json"])["stdout"])
            receipt = Path(rig.sandbox.root) / "return.json"
            receipt.write_text(json.dumps({"parentThreadId": "caller", "generation": GEN,
                "eventId": first_state["autonomyReturnEventId"], "requestEventId": first_state["autonomyEventId"],
                "workerThreadId": "w1", "reviewerThreadId": "r1", "taskId": "TR1",
                "base": first_state["base"], "head": first_state["head"], "verdict": "lgtm",
                "findingIds": [], "evidence": "checked", "deliveryOutcome": "done"}))
            rig.sandbox.env["FAKE_AUTONOMY_RETURN"] = str(receipt)
            rig.commit("test: candidate 2", "{{home}}/.codex/worktrees/ab12/repo")
            second = rig.run([*review_args, "--model", "changed-reviewer", "--thinking", "xhigh"])
            state = rig.run(["state", "--request", "review.json"])
            returned = json.loads(state["stdout"])["returnDelivery"]["eventId"]
            saved = json.loads(receipt.read_text())
            shown = json.loads(state["stdout"])
            saved.update(eventId=shown["autonomyReturnEventId"], requestEventId=shown["autonomyEventId"],
                         base=shown["base"], head=shown["head"])
            history = receipt
            views = []

            for outcome in ("pending", "done"):
                history.write_text(json.dumps(dict(saved, deliveryOutcome=outcome)))
                views.append(rig.run(["state", "--request", "review.json", "--compact"]))

            rig.sandbox.env["CODEX_THREAD_ID"] = "caller"
            views.append(rig.run(["state", "--parent", "caller", "--generation", GEN]))
            return started, first, duplicate, second, state, views

        seen = with_rig(launch, exercise)
        started, first, duplicate, second, state, views = seen.result
        requests = [json.loads(line) for line in seen.requests]

        self.assertEqual([0, 0, 1, 0, 0], [x["code"] for x in seen.result[:5]], seen.result)
        self.assertIn("previous structured review return is unconfirmed", duplicate["stderr"])
        self.assertEqual(["autonomy_delegate", "list_projects", "autonomy_delegate", "autonomy_send"],
                         [x["tool"] for x in requests])
        listed, created, continued = requests[1:]

        self.assertEqual("w1", listed["threadId"])
        self.assertEqual(("w1", "caller", GEN),
                         (created["threadId"], created["arguments"]["parentThreadId"], created["arguments"]["generation"]))
        self.assertEqual(("w1", "r1"),
                         (continued["threadId"], continued["arguments"]["threadId"]))
        self.assertNotIn("parentThreadId", continued["arguments"])
        self.assertNotEqual(created["arguments"]["eventId"], continued["arguments"]["eventId"])
        sent = created["arguments"]["arguments"]
        prompt = sent["prompt"]

        self.assertEqual(("configured-reviewer", "high"), (sent["model"], sent["thinking"]))
        self.assertEqual(("changed-reviewer", "xhigh"), (continued["arguments"]["model"], continued["arguments"]["thinking"]))
        # Reviewer templates link to this heading in place of the worker-direct reply.
        self.assertTrue(prompt.startswith("## autonomy-review-return\n"))
        self.assertIn('"threadId":"w1"', prompt)
        self.assertIn('reviewId', prompt)
        self.assertIn('autonomy_send', prompt)
        self.assertIn('"caller"', prompt)
        self.assertIn("- impact (from the review request): " + json.dumps(impact, separators=(",", ":")), prompt)
        self.assertIn("同じファイルと内容", prompt)
        self.assertIn("別経路への転送もしない", prompt)
        shown = json.loads(state["stdout"])

        self.assertEqual(("w1", "r1", GEN), (shown["workerThreadId"], shown["reviewerThreadId"], shown["autonomyGeneration"]))
        self.assertIn(shown["base"], continued["arguments"]["prompt"])
        self.assertIn(shown["head"], continued["arguments"]["prompt"])
        returned = shown["returnDelivery"]

        self.assertEqual(("unverifiable", "verdict_unavailable"), (returned["status"], returned["reason"]))
        self.assertIn(json.dumps(returned["eventId"]), continued["arguments"]["prompt"])
        self.assertNotIn(returned["eventId"], prompt)
        self.assertIn("crew-return-", prompt)
        pending, done, parent = (json.loads(view["stdout"]) for view in views)
        review, = (s for s in parent["sessions"] if s["kind"] == "review")

        self.assertEqual({"status": "pending", "eventId": returned["eventId"]}, pending["returnDelivery"])
        self.assertEqual({"status": "processed", "eventId": returned["eventId"]}, done["returnDelivery"])
        self.assertEqual(done["returnDelivery"], review["returnDelivery"])
        requested = json.loads(launch["files"]["work/review.json"])

        self.assertEqual((2, requested.get("prUrl"), requested["documentRefs"], impact),
                         (review["round"], review["prUrl"], review["documentRefs"], review["impact"]))


class AutonomySkillInstall(unittest.TestCase):
    def test_explicit_skills_link_idempotently_without_touching_other_skills(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "skills"

            for _ in range(2):
                subprocess.run([sys.executable, str(INSTALL), str(target)], check=True)

            self.assertEqual(["autonomy-start", "autonomy-stop", "autonomy-wake-setup"],
                             sorted(p.name for p in target.iterdir()))

            for dest in target.iterdir():
                self.assertTrue(dest.is_symlink())
                self.assertEqual((REPO / "skills" / dest.name).resolve(), dest.resolve())
                frontmatter = (dest / "SKILL.md").read_text().split("---", 2)[1]
                self.assertIn("disable-model-invocation: true", frontmatter.splitlines())
                agent = (dest / "agents/openai.yaml").read_text()
                self.assertIn("  allow_implicit_invocation: false", agent.split("policy:\n", 1)[1].splitlines())

                if dest.name == "autonomy-start":
                    self.assertTrue((dest / "operations.md").is_file())

    def test_conflict_is_refused_before_other_links_are_changed(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            (target / "autonomy-wake-setup").symlink_to("missing")
            ran = subprocess.run([sys.executable, str(INSTALL), str(target)], capture_output=True)

            self.assertNotEqual(0, ran.returncode)
            self.assertEqual(["autonomy-wake-setup"], [p.name for p in target.iterdir()])
            self.assertEqual(Path("missing"), (target / "autonomy-wake-setup").readlink())
