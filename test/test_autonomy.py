"""Exercise the optional Skills installer and the native launch → host gate → outcome path."""
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from harness.cases import REPO
from harness.rig import with_rig

GEN = "dc15c29c-c304-463b-bdc2-387bb2b667d4"
REQUEST = "launch.json"
GATED = ["launch", "--request", REQUEST, "--autonomy-generation", GEN]
INSTALL = REPO / "scripts" / "link-autonomy-skills.py"


def scenario(name, outcome, body, *, extra_env=None):
    base = json.loads((REPO / "test/cases/launch-creates-worker.json").read_text())
    base.update(name=name, argv=[], bridge=None, commands={})
    base["env"] = {"CODEX_THREAD_ID": "caller", "HARNEXUS_CALL_SOCKET": "off", **(extra_env or {})}

    if outcome is not None:
        base["env"]["HARNEXUS_CALL_SOCKET"] = "{{bridge}}"
        base["bridge"] = [{"match": {"tool": "autonomy_delegate"}, "answer": outcome}]

    return with_rig(base, body)


class AutonomyLaunch(unittest.TestCase):
    def test_host_receives_normal_worker_settings_and_generation_bound_return(self):
        answer = {"outcome": "done", "threadId": "w1", "model": "opus", "effort": "xhigh"}
        argv = [*GATED, "--model", "opus", "--thinking", "xhigh"]
        result = scenario("autonomy-once", answer, lambda rig: (rig.run(argv), rig.run(argv), rig.run([*GATED[:-1], "later"])))
        first, repeated, later = result.result
        raw = json.loads(result.requests[0])
        payload = raw["arguments"]
        sent = payload["arguments"]
        record = next(json.loads(v) for k, v in result.files.items() if k.endswith("/state.json"))

        self.assertEqual(0, first["code"], first)
        self.assertEqual("w1", json.loads(repeated["stdout"])["existing"])
        self.assertIn("another launch", later["stderr"])
        self.assertEqual(1, len(result.requests))
        self.assertEqual(("caller", "autonomy_delegate"), (raw["threadId"], raw["tool"]))
        self.assertEqual(GEN, payload["generation"])
        self.assertEqual("crew-launch-" + hashlib.sha256(b"project\nTR1").hexdigest(), payload["eventId"])
        self.assertEqual(("opus", "xhigh", "project"), (sent["model"], sent["thinking"], sent["target"]["projectId"]))
        self.assertIn(json.dumps({"threadId": "caller", "generation": GEN}, separators=(",", ":")), sent["prompt"])
        self.assertIn("harnexus autonomy event", sent["prompt"])
        self.assertEqual(("caller", GEN), (record["parentThreadId"], record["autonomyGeneration"]))

    def test_lost_or_unrecognized_host_answer_is_unknown_and_blocks_another_attempt(self):
        result = scenario("autonomy-unknown", "drop", lambda rig: (rig.run(GATED), rig.run(GATED)))
        first, second = result.result

        self.assertIn("result is unknown", first["stderr"])
        self.assertNotEqual(0, second["code"])
        self.assertEqual(1, len(result.requests))
        self.assertTrue(any(k.endswith("/pending.json") for k in result.files))

    def test_rejected_generation_cannot_fall_back_to_ordinary_launch(self):
        reject = {"outcome": "rejected", "message": "inactive"}
        result = scenario("autonomy-inactive", reject, lambda rig: rig.run(GATED))

        self.assertIn("inactive", result.result["stderr"])
        self.assertEqual(1, len(result.requests))
        self.assertFalse(any(k.endswith(("/state.json", "/pending.json")) for k in result.files))

    def test_unsupported_hosts_are_not_substituted(self):
        for env, expected in (({"T3CODE_THREAD_ID": "t3"}, "T3 Code is unsupported"),
                              ({"HARNEXUS_EXECUTION_ENV": "cloud"}, "cloud"),
                              ({}, "socket is off")):
            with self.subTest(env=env):
                result = scenario("autonomy-no-host", None, lambda rig: rig.run(GATED), extra_env=env)

                self.assertNotEqual(0, result.result["code"])
                self.assertIn(expected, result.result["stderr"].lower() if expected == "cloud" else result.result["stderr"])
                self.assertEqual([], result.commands)


class AutonomySkillInstall(unittest.TestCase):
    def test_explicit_skills_link_idempotently_without_touching_other_skills(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "skills"

            for _ in range(2):
                subprocess.run([sys.executable, str(INSTALL), str(target)], check=True)

            self.assertEqual(["autonomy-start", "autonomy-stop"], sorted(p.name for p in target.iterdir()))

            for dest in target.iterdir():
                self.assertTrue(dest.is_symlink())
                self.assertEqual((REPO / "skills" / dest.name).resolve(), dest.resolve())
                self.assertIn("disable-model-invocation: true", (dest / "SKILL.md").read_text())
                self.assertIn("allow_implicit_invocation: false", (dest / "agents/openai.yaml").read_text())

    def test_conflict_is_refused_before_other_links_are_changed(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            (target / "autonomy-stop").symlink_to("missing")
            ran = subprocess.run([sys.executable, str(INSTALL), str(target)], capture_output=True)

            self.assertNotEqual(0, ran.returncode)
            self.assertTrue((target / "autonomy-stop").is_symlink())
            self.assertFalse((target / "autonomy-start").is_symlink())


class AutonomyRecovery(unittest.TestCase):
    def test_resolve_reconciles_host_receipt_and_keeps_stopped_grant_historical(self):
        event = "crew-launch-" + hashlib.sha256(b"project\nTR1").hexdigest()
        base = json.loads((REPO / "test/cases/launch-creates-worker.json").read_text())
        base.update(name="recover-historical", argv=[], bridge=None, env={"CODEX_THREAD_ID": "caller", "HARNEXUS_CALL_SOCKET": "off"})
        pending = "state/harnexus-crew/launch/" + event[len("crew-launch-"):][:16] + "/pending.json"
        base["files"][pending] = json.dumps({
            "status": "unknown",
            "tool": "create_thread",
            "threadId": "child",
            "parentThreadId": "caller",
            "autonomyGeneration": GEN,
            "autonomyEventId": event,
            "request": json.loads(base["files"]["work/launch.json"]),
            "arguments": {"model": "opus", "thinking": "xhigh"},
        })
        receipt = dict(outcome="done", threadId="child", generation=GEN, eventId=event, bound=False)
        base["commands"] = {"harnexus": {"stdout": json.dumps(receipt)}}
        argv = ["resolve", "--request", REQUEST, "--sent", "--thread-id", "child"]
        result = with_rig(base, lambda rig: rig.run(argv))
        stdout = json.loads(result.result["stdout"])

        self.assertEqual(0, result.result["code"], result.result)
        self.assertEqual("child", stdout["threadId"])
        self.assertIs(stdout["autonomyBound"], False)
        self.assertNotIn(pending, result.files)
        self.assertEqual([], result.requests)
        self.assertEqual(1, len(result.commands))
        self.assertEqual(["autonomy", "recover"], result.commands[0]["argv"])
        self.assertEqual({"threadId": "child", "generation": GEN, "eventId": event, "verified": True},
                         json.loads(result.commands[0]["stdin"]))
