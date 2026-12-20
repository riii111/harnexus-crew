"""Isolated monitor with real Crew sessions and simulated external services."""

import json
from pathlib import Path
import subprocess
import sys

from .cases import REPO

GENERATION = "dc15c29c-c304-463b-bdc2-387bb2b667d4"
PR = "https://github.com/o/r/pull/3"


def scenario():
    launch = json.loads((REPO / "test/cases/launch-creates-worker.json").read_text())
    review = json.loads((REPO / "test/cases/review-creates-reviewer.json").read_text())
    launch.update(name="monitor-contract", argv=[], git=review["git"])
    launch["files"].update(review["files"])
    launch["env"]["FAKE_AUTONOMOUS_WORKER"] = "w1"
    launch["bridge"] = [
        {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "bound": True, "threadId": "w1"}},
        review["bridge"][0],
        {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "bound": True, "threadId": "r1"}},
    ]
    return launch


class Monitor:
    def __init__(self, rig):
        env = rig.sandbox.env

        for action, caller in [("launch", "caller"), ("review", "w1")]:
            env["CODEX_THREAD_ID"] = caller
            result = rig.run([action, "--request", f"{action}.json", "--autonomy-generation", GENERATION])
            if result["code"] != 0:
                raise AssertionError(result)

        root = Path(rig.sandbox.root)
        commands = root / "bin"
        (commands / "harnexus-crew").symlink_to(Path(rig.cli[0]).resolve())

        for name in ("harnexus", "pr-wake", "gh-loupe"):
            path = commands / name
            path.write_bytes((REPO / "test/harness/monitor_commands.py").read_bytes())
            path.chmod(0o700)

        manifest = root / "task manifest.json"
        state = root / "monitor.json"
        events = root / "events"
        manifest.write_text(json.dumps({
            "parent": "caller", "generation": GENERATION, "observer": "watcher",
            "historyReconciled": "reviewed", "resolvedEvents": [],
            "tasks": {"TR1": {"worker": "w1", "prsKnown": True, "prs": [PR], "acknowledged": False}},
        }))
        env.pop("CODEX_THREAD_ID")
        env.update(TEST_PR=PR, TEST_GENERATION=GENERATION, TEST_EVENTS=str(events), TEST_STATE=str(state))
        self.env = env
        self.manifest = manifest
        self.state = state
        self.events = events
        self.cli = [*rig.cli, "monitor"]

    def invoke(self, *args, legacy=False):
        command = [sys.executable, "-m", "scripts.autonomy_wake"] if legacy else self.cli
        return subprocess.run([*command, *args, "--manifest", str(self.manifest), "--state", str(self.state)],
                              cwd=REPO if legacy else self.state.parent, env=self.env,
                              capture_output=True, text=True, timeout=30)

    def run(self, action, *args, legacy=False):
        result = self.invoke(action, *args, legacy=legacy)

        if result.returncode:
            raise AssertionError(result.stderr)

        if action != "init":
            return json.loads(result.stdout)
