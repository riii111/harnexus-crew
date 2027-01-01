"""Exercise automatic draft comparison through the native worker commands."""
import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

from harness.rig import with_rig
from recordings import inputs

GENERATION = "dc15c29c-c304-463b-bdc2-387bb2b667d4"
URL = "https://github.com/a/b/pull/1"

HOST = r'''import json, os, sys
from pathlib import Path
p = Path(os.environ["FAKE_MEASUREMENT_DIR"]) / "host.json"
s = json.loads(p.read_text())
op = sys.argv[2]
if op == "origin":
    out = {"threadId": sys.argv[3], "delegated": sys.argv[3] == "w1"}
elif op == "review-capabilities": out = {"reviewProtocol": 1, "sendProtocol": 1}
elif op == "report-capabilities": out = {"reportProtocol": 1}
elif op == "review-register": sys.stdin.read(); out = {"registered": True}
elif op == "review-status" and os.environ.get("FAKE_AUTONOMY_RETURN"):
    sys.stdin.read(); out = json.loads(Path(os.environ["FAKE_AUTONOMY_RETURN"]).read_text())
elif op == "status":
    with Path("status-count").open("a") as f: f.write("1\n")
    out = {"threadId": "caller", "generation": s["generation"], "active": s["active"], "repositories": ["a/b"]}
elif op == "list": out = [{"threadId": "caller", "generation": s["generation"], "active": s["active"], "repositories": ["a/b"]}]
elif op == "report-list": sys.stdin.read(); out = {"records": list(s["records"].values())}
elif op == "report-write":
    data = json.load(sys.stdin)
    task = data["taskId"]
    old = s["records"].get(task)
    revision = old["revision"] if old else 0
    if revision != data["expectedRevision"]:
        print(json.dumps({"outcome": "rejected", "reason": "report_revision_conflict"})); sys.exit(4)
    record = old or {"taskId": task, "workerThreadId": data["workerThreadId"], "parentPayload": None, "workerPayload": None}
    key = "parentPayload" if os.environ["CODEX_THREAD_ID"] == "caller" else "workerPayload"
    record[key] = data["payload"]
    record["revision"] = revision + 1
    record["updatedAt"] = "2027-01-01T00:00:00Z"
    s["records"][task] = record
    p.write_text(json.dumps(s))
    out = {"revision": revision + 1, "updatedAt": record["updatedAt"]}
else: sys.exit(1)
print(json.dumps(out))
'''

WATCH = r'''import json, sys
from pathlib import Path
p = Path("watch.json")
args = sys.argv[1:]
if args[:2] == ["watch", "link"]:
    p.write_text(json.dumps({"prs": [{"pr": args[2], "worker": "w1", "status": "watching", "handingOver": False}]}))
    print(json.dumps({"watched": args[2]}))
elif args == ["watch", "status", "--json"]:
    with Path("watch-status-count").open("a") as f: f.write("1\n")
    print(p.read_text() if p.exists() else '{"prs":[]}')
else: sys.exit(1)
'''

GH = r'''import json, os, sys, time
from pathlib import Path
with Path("gh-count").open("a") as f: f.write("1\n")
if Path("slow").exists(): time.sleep(10)
if Path("rollover").exists():
    p = Path(os.environ["FAKE_MEASUREMENT_DIR"]) / "host.json"
    state = json.loads(p.read_text())
    state["generation"] = "replacement-generation"
    p.write_text(json.dumps(state))
if Path("launch-change").exists():
    p = Path(os.environ["FAKE_LAUNCH_STATE"])
    state = json.loads(p.read_text())
    state["draftMeasurementStartedAt"] -= 1
    p.write_text(json.dumps(state))
print(Path("gh.json").read_text())
'''


def executable(path, code):
    path.write_text(f"#!{sys.executable}\n" + code)
    path.chmod(0o755)


class DraftMeasurementFlow(unittest.TestCase):
    def run_flow(self, review_first, authorized, failure=False, rollover=False, timeout=False, second_head=False, launch_change=False):
        launch = inputs("launch-creates-worker")
        review = inputs("review-creates-reviewer")
        launch.update(name=f"draft-flow-{review_first}-{authorized}", argv=[], git=review["git"])
        launch["files"].update(review["files"])
        request = json.loads(launch["files"]["work/launch.json"])
        request["report"] = {"title": "Task", "goal": "Build", "target": "draft_pr", "expectedPullRequests": []}
        if authorized:
            request["draftCandidate"] = {"repository": "a/b", "author": "alice", "headBranch": "feature", "baseBranch": "main"}
        launch["files"]["work/launch.json"] = json.dumps(request)
        launch["files"]["work/host.json"] = json.dumps({"generation": GENERATION, "active": True, "records": {}})
        launch["env"]["FAKE_AUTONOMOUS_WORKER"] = "w1"
        launch["env"]["FAKE_MEASUREMENT_DIR"] = "{{work}}"
        create_worker = {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "threadId": "w1", "bound": True}}
        create_review = {"match": {"tool": "autonomy_delegate"}, "answer": {"outcome": "done", "threadId": "r1", "bound": True}}
        named = {"match": {"tool": "name_thread"}, "answer": {"outcome": "done"}}
        review_steps = [review["bridge"][0], create_review]
        launch["bridge"] = [create_worker, *(review_steps + [named] if review_first else [named] + review_steps), named]
        if second_head:
            launch["bridge"].append({"match": {"tool": "autonomy_send"}, "answer": {"outcome": "done", "threadId": "r1"}})

        def exercise(rig):
            root = Path(rig.sandbox.root)
            work = Path(rig.sandbox.cwd)
            executable(root / "bin/harnexus", HOST)
            executable(root / "bin/pr-wake", WATCH)
            executable(root / "bin/gh", GH)
            repo = root / "home/.codex/worktrees/ab12/repo"
            head = rig.run_git("-C", str(repo), "rev-parse", "HEAD")
            created = (datetime.now(timezone.utc) - timedelta(seconds=2)).strftime("%Y-%m-%dT%H:%M:%SZ")
            details = {"url": URL, "state": "OPEN", "isDraft": True, "createdAt": created,
                "headRefOid": head, "author": {"login": "alice"}, "headRefName": "feature", "baseRefName": "main",
                "headRepository": {"name": "b"}, "headRepositoryOwner": {"login": "a"}}
            (work / "gh.json").write_text(json.dumps({} if failure else details))
            if rollover: (work / "rollover").touch()
            if timeout: (work / "slow").touch()
            first = rig.run(["launch", "--request", "launch.json", "--autonomy-generation", GENERATION])
            self.assertEqual(first["code"], 0, first)
            self.assertEqual(json.loads(first["stdout"])["reportRegistration"]["status"], "registered")
            state_path = next((root / "state/harnexus-crew/launch").glob("*/state.json"))
            state = json.loads(state_path.read_text())
            state["draftMeasurementStartedAt"] -= 10000
            if authorized: state["draftCandidateRequestedAt"] -= 10000
            state_path.write_text(json.dumps(state))
            rig.sandbox.env["FAKE_LAUNCH_STATE"] = str(state_path)
            if launch_change: (work / "launch-change").touch()
            rig.sandbox.env["CODEX_THREAD_ID"] = "w1"
            do_name = lambda: rig.run(["name", "--pr", URL])
            do_review = lambda: rig.run(["review", "--request", "review.json", "--autonomy-generation", GENERATION])
            if review_first:
                first_step, second_step = do_review, do_name
            else:
                first_step, second_step = do_name, do_review
            status_file = work / "status-count"
            status_before = status_file.read_text() if status_file.exists() else ""
            watch_status_file = work / "watch-status-count"
            watch_before = len(watch_status_file.read_text().splitlines()) if watch_status_file.exists() else 0
            step = first_step()
            self.assertEqual(step["code"], 0, step)
            self.assertFalse((work / "gh-count").exists())
            if not review_first:
                self.assertEqual(status_file.read_text() if status_file.exists() else "", status_before)
                self.assertEqual(len(watch_status_file.read_text().splitlines()), watch_before + 2)
            step = second_step()
            self.assertEqual(step["code"], 0, step)
            self.assertEqual(do_name()["code"], 0)
            self.assertEqual((work / "gh-count").read_text().splitlines(), ["1"])
            if not (rollover or launch_change):
                rig.write_work("worker-patch.json", json.dumps({"parentThreadId": "caller", "generation": GENERATION, "taskId": "TR1", "workerThreadId": "w1", "eventId": "worker-progress", "changes": {"progress": "Reviewing", "claimed": "In progress"}}))
                progress = rig.run(["report-patch", "--input", "worker-patch.json"])
                self.assertEqual(progress["code"], 0, progress)
            rig.sandbox.env["CODEX_THREAD_ID"] = "caller"
            if rollover or launch_change:
                result = rig.run(["draft-measurements", "--parent", "caller", "--generation", GENERATION])
                self.assertEqual(result["code"], 0, result)
                summary = json.loads(result["stdout"])
                self.assertEqual(summary["candidateReasons"]["sources_changed"], 1, summary)
                self.assertEqual(summary["cost"]["apiAttempts"], 1, summary)
                return
            rig.write_work("patch.json", json.dumps({"parentThreadId": "caller", "generation": GENERATION, "taskId": "TR1", "workerThreadId": "w1", "eventId": "selection", "changes": {"expectedPullRequests": [URL]}}))
            selected = rig.run(["report-patch", "--input", "patch.json"])
            self.assertEqual(selected["code"], 0, selected)
            if second_head:
                rig.sandbox.env["CODEX_THREAD_ID"] = "w1"
                state_result = rig.run(["state", "--request", "review.json", "--compact"])
                self.assertEqual(state_result["code"], 0, state_result)
                state = json.loads(state_result["stdout"])
                receipt = {"parentThreadId": "caller", "generation": GENERATION,
                    "eventId": state["autonomyReturnEventId"], "requestEventId": state["autonomyEventId"],
                    "workerThreadId": "w1", "reviewerThreadId": "r1", "taskId": "TR1",
                    "base": state["base"], "head": state["head"], "verdict": "lgtm",
                    "findingIds": [], "evidence": "checked", "deliveryOutcome": "done"}
                receipt_path = work / "review-return.json"
                receipt_path.write_text(json.dumps(receipt))
                rig.sandbox.env["FAKE_AUTONOMY_RETURN"] = str(receipt_path)
                rig.commit("test: candidate 2", "{{home}}/.codex/worktrees/ab12/repo")
                details["headRefOid"] = rig.run_git("-C", str(repo), "rev-parse", "HEAD")
                details["isDraft"] = False
                (work / "gh.json").write_text(json.dumps(details))
                again = do_review()
                self.assertEqual(again["code"], 0, again)
                rig.sandbox.env["CODEX_THREAD_ID"] = "caller"
            status = json.loads((work / "host.json").read_text())
            status["active"] = False
            status["generation"] = "replacement-generation"
            (work / "host.json").write_text(json.dumps(status))
            (work / "watch.json").write_text('{"prs":[]}')
            (work / "gh.json").write_text('{"state":"MERGED"}')
            result = rig.run(["draft-measurements", "--parent", "caller", "--generation", GENERATION])
            self.assertEqual(result["code"], 0, result)
            summary = json.loads(result["stdout"])
            if timeout:
                self.assertEqual(summary["counts"]["unconfirmed"], 1, summary)
                self.assertEqual(summary["candidateReasons"]["probe_incomplete"], 1, summary)
                self.assertEqual(summary["cost"]["incompleteProbes"], 1, summary)
            elif failure:
                self.assertEqual(summary["counts"]["unconfirmed"], 1, summary)
                self.assertEqual(summary["candidateReasons"]["pr_details_unavailable"], 1, summary)
            else:
                self.assertEqual(summary["counts"]["match"], 1, summary)
                self.assertEqual(summary["counts"]["preauthorizedBefore" if authorized else "noPermissionBefore"], 1, summary)
                self.assertEqual(summary["cost"]["storedObservations"], 2 if second_head else 1, summary)
            expected_calls = 2 if second_head else 1
            self.assertEqual(summary["cost"]["apiAttempts"], expected_calls, summary)
            self.assertEqual((work / "gh-count").read_text().splitlines(), ["1"] * expected_calls)
            if second_head:
                self.assertEqual(summary["candidateReasons"]["pr_changed_or_not_draft"], 1, summary)
        with_rig(launch, exercise)

    def test_name_and_review_in_either_order_with_and_without_permission(self):
        for review_first in (False, True):
            for authorized in (False, True):
                with self.subTest(review_first=review_first, authorized=authorized):
                    self.run_flow(review_first, authorized)

    def test_probe_failure_and_generation_change_do_not_change_worker_results(self):
        self.run_flow(False, False, failure=True)
        self.run_flow(True, False, rollover=True)
        self.run_flow(True, False, launch_change=True)

    def test_slow_probe_does_not_change_worker_result_or_retry(self):
        self.run_flow(False, False, timeout=True)

    def test_after_selection_ready_recheck_keeps_preselection_match(self):
        self.run_flow(False, True, second_head=True)
