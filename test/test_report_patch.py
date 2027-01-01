import json
from pathlib import Path
import unittest

from harness.rig import with_rig


class ReportPatch(unittest.TestCase):
    def exercise(self, body, actor="w", parent_only=False):
        launch = {"threadId": "w", "parentThreadId": "p", "autonomyGeneration": "g", "autonomyBound": True,
                  "request": {"taskId": "T", "completionTarget": "draft_pr"}}
        progress = {"progress": "working", "artifacts": [], "validation": [], "blocker": "", "nextActor": "worker",
                    "claimed": "working", "complete": False, "questions": [], "pullRequests": [], "heads": {}}
        record = {"taskId": "T", "revision": 1, "workerThreadId": "w",
                  "parentPayload": {"title": "Task", "goal": "Build", "target": "draft_pr", "expectedPullRequests": []},
                  "workerPayload": progress}
        patch = {"parentThreadId": "p", "generation": "g", "taskId": "T", "workerThreadId": "w",
                 "eventId": "e1", "changes": {"progress": "waiting"}}
        if parent_only:
            record["workerThreadId"] = None
            record["workerPayload"] = None
            record["parentPayload"]["selfReport"] = progress
            patch["workerThreadId"] = None
        fields = {"name": "patch-" + self._testMethodName, "env": {"CODEX_THREAD_ID": actor}, "files": {
            "work/patch.json": json.dumps(patch), "work/list.json": json.dumps({"records": [record]}),
            "work/mode": "success",
        }}
        if not parent_only:
            fields["files"]["state/harnexus-crew/launch/key/state.json"] = json.dumps(launch)

        def run(rig):
            host = Path(rig.sandbox.root, "bin/harnexus")
            host.write_text('''#!/bin/sh
case "$2" in
  report-capabilities) echo '{"reportProtocol":1}' ;;
  list) echo '[{"threadId":"p","generation":"g","active":true,"repositories":["a/b"]}]' ;;
  report-list) echo x >> list-count; cat list.json ;;
  report-write)
    cat >> writes
    echo >> writes
    case "$(cat mode)" in
      conflict) echo '{"outcome":"rejected","reason":"report_revision_conflict"}'; exit 4 ;;
      old) echo '{"outcome":"rejected"}'; exit 4 ;;
      unknown) echo '{"outcome":"unknown"}'; exit 1 ;;
      *) echo '{"revision":2,"updatedAt":"2026-12-23T01:00:00Z"}' ;;
    esac ;;
  *) exit 1 ;;
esac
''')
            host.chmod(0o755)
            return body(rig, record, patch)

        return with_rig(fields, run).result

    def test_finished_handoff_is_explicit_and_later_patch_clears_it(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            record["parentPayload"]["target"] = "merge"
            launch = Path(rig.sandbox.root, "state/harnexus-crew/launch/key/state.json")
            current = json.loads(launch.read_text())
            current["request"]["completionTarget"] = "merge"
            launch.write_text(json.dumps(current))
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["handoff"] = True
            patch["workerFinished"] = True
            rig.write_work("patch.json", json.dumps(patch))
            first = rig.run(["report-patch", "--input", "patch.json"])
            writes = [json.loads(line) for line in (work / "writes").read_text().splitlines()]
            record["workerPayload"] = writes[0]["payload"]
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch.pop("handoff")
            patch.pop("workerFinished")
            patch["eventId"] = "e2"
            rig.write_work("second.json", json.dumps(patch))
            second = rig.run(["report-patch", "--input", "second.json"])
            writes = [json.loads(line) for line in (work / "writes").read_text().splitlines()]
            return first, second, writes
        first, second, writes = self.exercise(run)
        self.assertEqual(first["code"], 0, first)
        self.assertEqual(second["code"], 0, second)
        self.assertTrue(writes[0]["payload"]["workerFinished"])
        self.assertFalse(writes[0]["payload"]["complete"])
        self.assertEqual(writes[0]["payload"]["nextActor"], "coordinator")
        self.assertNotIn("workerFinished", writes[1]["payload"])

    def test_partial_worker_and_parent_use_one_list_and_preserve_fields(self):
        for actor in ["w", "p"]:
            def run(rig, record, patch):
                if actor == "p":
                    patch["changes"] = {"expectedPullRequests": ["https://github.com/a/b/pull/1"]}
                    rig.write_work("patch.json", json.dumps(patch))
                result = rig.run(["report-patch", "--input", "patch.json"])
                work = Path(rig.sandbox.cwd)
                writes = [json.loads(line) for line in (work / "writes").read_text().splitlines()]
                return result, writes, (work / "list-count").read_text().splitlines()
            result, writes, count = self.exercise(run, actor)
            self.assertEqual(result["code"], 0, result)
            self.assertEqual(len(count), 1)
            if actor == "w":
                self.assertEqual(writes[0]["payload"]["progress"], "waiting")
                self.assertEqual(writes[0]["payload"]["claimed"], "working")
            else:
                self.assertEqual(writes[0]["payload"]["goal"], "Build")
                self.assertEqual(writes[0]["payload"]["expectedPullRequests"], ["https://github.com/a/b/pull/1"])

    def test_unknown_and_old_host_replay_exact_materialized_input(self):
        for mode in ["unknown", "old"]:
            def run(rig, record, patch):
                work = Path(rig.sandbox.cwd)
                (work / "mode").write_text(mode)
                first = rig.run(["report-patch", "--input", "patch.json"])
                record["workerPayload"]["validation"] = ["changed"]
                (work / "list.json").write_text(json.dumps({"records": [record]}))
                (work / "mode").write_text("success")
                second = rig.run(["report-patch", "--input", "patch.json"])
                writes = [json.loads(line) for line in (work / "writes").read_text().splitlines()]
                return first, second, writes
            first, second, writes = self.exercise(run)
            self.assertNotEqual(first["code"], 0, first)
            self.assertEqual(second["code"], 0, second)
            self.assertEqual(writes[0], writes[1])

    def test_confirmed_conflict_retry_preserves_unrelated_change(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            (work / "mode").write_text("conflict")
            first = rig.run(["report-patch", "--input", "patch.json"])
            record["workerPayload"]["validation"] = ["new check"]
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["eventId"] = "e2"
            rig.write_work("patch.json", json.dumps(patch))
            (work / "mode").write_text("success")
            second = rig.run(["report-patch", "--input", "patch.json", "--retry"])
            return first, second, [json.loads(line) for line in (work / "writes").read_text().splitlines()]
        first, second, writes = self.exercise(run)
        self.assertEqual(json.loads(first["stdout"])["status"], "conflict")
        self.assertEqual(second["code"], 0, second)
        self.assertEqual(writes[1]["payload"]["validation"], ["new check"])
        self.assertEqual(writes[1]["eventId"], "e2")

    def test_confirmed_conflict_stops_when_decision_basis_changed(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            (work / "mode").write_text("conflict")
            first = rig.run(["report-patch", "--input", "patch.json"])
            record["workerPayload"]["nextActor"] = "coordinator"
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["eventId"] = "e2"
            rig.write_work("patch.json", json.dumps(patch))
            second = rig.run(["report-patch", "--input", "patch.json", "--retry"])
            return first, second, (work / "writes").read_text().splitlines()
        first, second, writes = self.exercise(run)
        self.assertEqual(json.loads(first["stdout"])["status"], "conflict")
        self.assertNotEqual(second["code"], 0, second)
        self.assertEqual(len(writes), 1)

    def test_progress_retry_stops_if_worker_finishes_during_conflict(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            record["workerPayload"]["nextActor"] = "coordinator"
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            (work / "mode").write_text("conflict")
            first = rig.run(["report-patch", "--input", "patch.json"])
            record["workerPayload"]["workerFinished"] = True
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["eventId"] = "e2"
            rig.write_work("patch.json", json.dumps(patch))
            (work / "mode").write_text("success")
            second = rig.run(["report-patch", "--input", "patch.json", "--retry"])
            return first, second, (work / "writes").read_text().splitlines()
        first, second, writes = self.exercise(run)
        self.assertEqual(json.loads(first["stdout"])["status"], "conflict")
        self.assertNotEqual(second["code"], 0, second)
        self.assertEqual(len(writes), 1)

    def test_changed_assignment_stops_unknown_recovery(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            (work / "mode").write_text("unknown")
            first = rig.run(["report-patch", "--input", "patch.json"])
            launch = Path(rig.sandbox.root, "state/harnexus-crew/launch/key/state.json")
            current = json.loads(launch.read_text())
            current["request"]["completionTarget"] = "implementation"
            launch.write_text(json.dumps(current))
            (work / "mode").write_text("success")
            second = rig.run(["report-patch", "--input", "patch.json"])
            return first, second, (work / "writes").read_text().splitlines()
        first, second, writes = self.exercise(run)
        self.assertNotEqual(first["code"], 0, first)
        self.assertNotEqual(second["code"], 0, second)
        self.assertIn("launch records changed", second["stderr"])
        self.assertEqual(len(writes), 1)

    def test_completion_retry_stops_when_validation_changes(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            record["workerPayload"]["validation"] = ["passed"]
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["changes"] = {"complete": True}
            rig.write_work("patch.json", json.dumps(patch))
            (work / "mode").write_text("conflict")
            first = rig.run(["report-patch", "--input", "patch.json"])
            record["workerPayload"]["validation"] = ["failed"]
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["eventId"] = "e2"
            rig.write_work("patch.json", json.dumps(patch))
            second = rig.run(["report-patch", "--input", "patch.json", "--retry"])
            return first, second, (work / "writes").read_text().splitlines()
        first, second, writes = self.exercise(run)
        self.assertEqual(json.loads(first["stdout"])["status"], "conflict")
        self.assertNotEqual(second["code"], 0, second)
        self.assertEqual(len(writes), 1)

    def test_parent_completion_retry_stops_when_target_head_changes(self):
        def run(rig, record, patch):
            work = Path(rig.sandbox.cwd)
            record["parentPayload"]["implementationTarget"] = {"repository": "a/b", "head": "a" * 40}
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            progress = dict(record["parentPayload"]["selfReport"], complete=True)
            patch["changes"] = {"selfReport": progress}
            rig.write_work("patch.json", json.dumps(patch))
            (work / "mode").write_text("conflict")
            first = rig.run(["report-patch", "--input", "patch.json"])
            record["parentPayload"]["implementationTarget"]["head"] = "b" * 40
            (work / "list.json").write_text(json.dumps({"records": [record]}))
            patch["eventId"] = "e2"
            rig.write_work("patch.json", json.dumps(patch))
            second = rig.run(["report-patch", "--input", "patch.json", "--retry"])
            return first, second, (work / "writes").read_text().splitlines()
        first, second, writes = self.exercise(run, "p", parent_only=True)
        self.assertEqual(json.loads(first["stdout"])["status"], "conflict")
        self.assertNotEqual(second["code"], 0, second)
        self.assertEqual(len(writes), 1)
