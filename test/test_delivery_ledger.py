import json
import subprocess
import unittest

from harness.rig import with_rig
from harness.wake import GENERATION, PR, Monitor, scenario


UPSTREAM = "https://github.com/o/r/pull/2"
HEAD = "a" * 40
NEXT = "b" * 40


class DeliveryLedger(unittest.TestCase):
    def test_reservation_recovery_and_stale_head(self):
        with_rig(scenario(), self.exercise)

    def exercise(self, rig):
        monitor = Monitor(rig)
        manifest = json.loads(monitor.manifest.read_text())
        spec = manifest["tasks"]["TR1"]
        spec["deliveryConditions"] = [{"id": "integrate", "upstream": UPSTREAM, "downstream": PR}]
        monitor.manifest.write_text(json.dumps(manifest))
        monitor.run("init")
        monitor.env["CODEX_THREAD_ID"] = "caller"
        request = monitor.state.parent / "delivery.json"

        def invoke(action, body):
            request.write_text(json.dumps(body))
            return monitor.invoke(action, "--input", str(request))

        reserve = {"eventId": "reserve-1", "taskId": "TR1", "conditionId": "integrate",
                   "upstream": UPSTREAM, "mergeState": "MERGED", "mergeCommit": "c" * 40,
                   "mergeEvidence": "confirmed by parent", "downstream": PR, "head": HEAD}

        for mutation in ({"mergeState": "CLOSED"}, {"taskId": "missing"}, {"conditionId": "missing"},
                         {"downstream": "https://github.com/outside/repo/pull/1"}):
            denied = invoke("reserve-delivery", reserve | mutation)
            self.assertNotEqual(denied.returncode, 0)

        monitor.env["CODEX_THREAD_ID"] = "other"
        self.assertNotEqual(invoke("reserve-delivery", reserve).returncode, 0)
        monitor.env["CODEX_THREAD_ID"] = "caller"
        request.write_text(json.dumps(reserve))
        command = [*monitor.cli, "reserve-delivery", "--input", str(request),
                   "--manifest", str(monitor.manifest), "--state", str(monitor.state)]
        processes = [subprocess.Popen(command, cwd=monitor.state.parent, env=monitor.env,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for _ in range(2)]
        results = [process.communicate(timeout=30) for process in processes]
        self.assertEqual([process.returncode for process in processes], [0, 0], results)
        created = [json.loads(out) for out, _ in results]
        self.assertEqual(sorted(item["recorded"] for item in created), [False, True])
        self.assertEqual(created[0]["id"], created[1]["id"])
        delivery = created[0]["id"]
        last_event = "reserve-1"
        self.assertNotEqual(invoke("reserve-delivery", reserve | {"eventId": "another"}).returncode, 0)
        self.assertNotEqual(invoke("reserve-delivery", reserve | {"mergeEvidence": "changed"}).returncode, 0)

        monitor.env["TEST_GENERATION"] = "other-generation"
        self.assertNotEqual(monitor.invoke("list-deliveries").returncode, 0)
        monitor.env["TEST_GENERATION"] = GENERATION

        def change(event, action, head=HEAD, **extra):
            nonlocal last_event
            result = invoke("record-delivery", {"id": delivery, "eventId": event, "action": action,
                                                "previousEventId": last_event, "head": head,
                                                "evidence": "observed", **extra})

            if result.returncode == 0 and json.loads(result.stdout)["recorded"]:
                last_event = event

            return result

        self.assertEqual(change("unknown", "delivery_unknown").returncode, 0)
        repeated = change("unknown", "delivery_unknown", previousEventId="reserve-1")
        self.assertEqual(repeated.returncode, 0)
        self.assertFalse(json.loads(repeated.stdout)["recorded"])
        self.assertNotEqual(change("retry", "reserved", observedHead=HEAD).returncode, 0)
        self.assertEqual(change("no-send", "not_sent").returncode, 0)
        spec["deliveryConditions"] = []
        monitor.manifest.write_text(json.dumps(manifest))
        self.assertNotEqual(change("retry", "reserved", observedHead=HEAD).returncode, 0)
        spec["deliveryConditions"] = [{"id": "integrate", "upstream": UPSTREAM, "downstream": PR}]
        monitor.manifest.write_text(json.dumps(manifest))
        self.assertEqual(change("retry", "reserved", observedHead=HEAD).returncode, 0)
        self.assertNotEqual(change("late-unsent", "not_sent", previousEventId="reserve-1").returncode, 0)
        self.assertNotEqual(change("start", "started").returncode, 0)
        self.assertEqual(change("start", "started", observedHead=HEAD).returncode, 0)
        self.assertEqual(change("stop", "stopped").returncode, 0)
        self.assertEqual(change("resume", "started", head=NEXT, observedHead=NEXT).returncode, 0)
        self.assertNotEqual(change("old", "applied", observedHead=HEAD, sourceHead=HEAD).returncode, 0)
        pushed = "d" * 40
        self.assertNotEqual(change("bad-source", "applied", head=pushed, observedHead=pushed, sourceHead=HEAD).returncode, 0)
        self.assertEqual(change("applied", "applied", head=pushed, observedHead=pushed, sourceHead=NEXT).returncode, 0)
        self.assertNotEqual(change("old-accept", "accepted", head=NEXT, observedHead=NEXT).returncode, 0)
        self.assertEqual(change("accepted", "accepted", head=pushed, observedHead=pushed).returncode, 0)
        self.assertNotEqual(change("duplicate", "started", head=pushed, observedHead=pushed).returncode, 0)

        listed = monitor.run("list-deliveries")
        item, = listed["deliveries"]
        self.assertIsNone(item["matchesHead"])
        request.write_text(json.dumps({PR: HEAD}))
        listed = monitor.run("list-deliveries", "--input", str(request))
        item, = listed["deliveries"]
        self.assertFalse(item["matchesHead"])
        self.assertEqual(item["events"][-1]["action"], "accepted")
        request.write_text(json.dumps({PR: pushed}))
        item, = monitor.run("list-deliveries", "--input", str(request))["deliveries"]
        self.assertTrue(item["matchesHead"])

        spec["deliveryConditions"].append({"id": "late", "upstream": UPSTREAM, "downstream": PR})
        monitor.manifest.write_text(json.dumps(manifest))
        late_reserve = reserve | {"eventId": "late-reserve", "conditionId": "late"}
        created = invoke("reserve-delivery", late_reserve)
        self.assertEqual(created.returncode, 0, created.stderr)
        delivery = json.loads(created.stdout)["id"]
        last_event = "late-reserve"
        self.assertNotEqual(change("late-start", "started", observedHead=NEXT).returncode, 0)
        self.assertEqual(change("late-start", "started", observedHead=NEXT, recovery=True).returncode, 0)
        self.assertEqual(change("late-applied", "applied", head=NEXT, observedHead=NEXT, sourceHead=HEAD).returncode, 0)
        self.assertEqual(change("late-accepted", "accepted", head=NEXT, observedHead=NEXT).returncode, 0)

        manifest["generation"] = "other-generation"
        monitor.manifest.write_text(json.dumps(manifest))
        self.assertNotEqual(monitor.invoke("list-deliveries").returncode, 0)


if __name__ == "__main__":
    unittest.main()
