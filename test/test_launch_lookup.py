import json
from pathlib import Path
import unittest

from harness.rig import codes, with_rig
from recordings import inputs


class LaunchLookup(unittest.TestCase):
    def test_issue_reports_evidence_and_separates_pending_and_unqualified_numbers(self):
        def record(task, *refs):
            return json.dumps({"request": {"taskId": task, "documentRefs": refs}, "parentThreadId": "p",
                               "threadId": "w", "autonomyGeneration": "g"})

        fields = {"name": "issue-lookup", "files": {
            "state/harnexus-crew/launch/a/state.json": record("gh:A/b#7"),
            "state/harnexus-crew/launch/a/pending.json": record("T", "https://github.com/a/B/issues/7/"),
            "state/harnexus-crew/launch/b/state.json": record("#7"),
            "state/harnexus-crew/launch/c/state.json": record("7", "https://github.com/a/c/issues/7"),
            "state/harnexus-crew/launch/d/state.json": record("a/b#70"),
            "state/harnexus-crew/launch/e/pending.json": json.dumps({
                "status": "unknown", "request": {"taskId": "T", "documentRefs": ["7"]},
            }),
            "state/harnexus-crew/review/key/state.json": "broken",
        }}

        result = with_rig(fields, lambda rig: rig.run(["state", "--issue", "a/b#7"])).result

        self.assertEqual(0, result["code"], result)
        rows = json.loads(result["stdout"])["candidates"]

        self.assertEqual([("state", "taskId", False), ("pending", "documentRefs", False), ("state", "taskId", True),
                          ("pending", "documentRefs", True)],
                         [(row["source"], row["evidence"][0]["field"], row["ambiguous"]) for row in rows])
        self.assertNotIn("status", rows[0])
        self.assertEqual("unknown", rows[-1]["status"])
        self.assertEqual([{"field": "documentRefs", "value": "7"}], rows[-1]["evidence"])
        self.assertEqual(("w", "p", "g"), tuple(rows[0][k] for k in ("threadId", "parentThreadId", "autonomyGeneration")))

    def test_missing_document_only_permitted_for_lookup(self):
        fields = inputs("launch-creates-worker")
        fields["name"] = "missing-document"

        def exercise(rig):
            document = Path(rig.sandbox.cwd) / "task.md"
            document.write_text("Task")
            request = json.loads(Path(rig.sandbox.cwd, "launch.json").read_text())
            request["documentRefs"] = [str(document)]
            rig.write_work("launch.json", json.dumps(request))
            args = ["--request", "launch.json"]

            launched = rig.run(["launch", *args])
            document.unlink()
            return [launched, rig.run(["state", *args, "--compact"]), rig.run(["launch", *args]),
                    rig.run(["resolve", *args, "--not-sent"])]

        results = with_rig(fields, exercise).result

        self.assertEqual([0, 0, 1, 1], codes(results), results)
        self.assertEqual("w1", json.loads(results[1]["stdout"])["workerThreadId"])

        for result in results[2:]:
            self.assertIn("existing absolute path", result["stderr"])

    def test_report_ignores_broken_reviews_but_rejects_broken_launch(self):
        launch = {"threadId": "w", "parentThreadId": "p", "autonomyGeneration": "g", "autonomyBound": True,
                  "request": {"taskId": "T", "completionTarget": "draft_pr"}}
        report = {"parentThreadId": "p", "generation": "g", "taskId": "T", "workerThreadId": "w",
                  "eventId": "e", "expectedRevision": 0,
                  "payload": {"title": "Task", "goal": "Build", "target": "draft_pr", "expectedPullRequests": []}}
        path = "state/harnexus-crew/launch/key/state.json"
        fields = {"name": "report-launch", "env": {"CODEX_THREAD_ID": "p"}, "files": {
            path: json.dumps(launch), "work/report.json": json.dumps(report),
            "state/harnexus-crew/review/key/state.json": "broken",
        }}

        def exercise(rig):
            host = Path(rig.sandbox.root, "bin/harnexus")
            host.write_text("""#!/bin/sh
case "$2" in
  report-capabilities) echo '{"reportProtocol":1}' ;;
  list) echo '[{"threadId":"p","generation":"g","active":true,"repositories":["a/b"]}]' ;;
  report-list) echo '{"records":[]}' ;;
  report-write) echo '{"revision":1,"updatedAt":"2026-12-23T01:00:00Z"}' ;;
  *) exit 1 ;;
esac
""")
            host.chmod(0o755)
            args = ["report-write", "--input", "report.json"]

            saved = rig.run(args)
            Path(rig.sandbox.root, path).write_text("broken")
            return saved, rig.run(args)

        saved, failed = with_rig(fields, exercise).result

        self.assertEqual([0, 1], codes([saved, failed]), (saved, failed))
        self.assertIn("launch/key/state.json", failed["stderr"])
