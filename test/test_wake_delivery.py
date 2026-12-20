import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_delivery import prepare, reconcile, settle


class WakeDeliveryTest(unittest.TestCase):
    def test_unchanged_findings_are_not_sent_twice(self):
        reserved, event = plan(None, [("worker", "stalled")])

        self.assertIsNotNone(event)
        delivered = settled(reserved, "done")
        _, event = plan(delivered, [("worker", "stalled")])

        self.assertIsNone(event)

    def test_new_finding_is_delivered_after_the_first(self):
        reserved, event = plan(None, [("worker", "stalled")])
        delivered = settled(reserved, "done")
        _, next_event = plan(delivered, [("worker", "stalled"), ("worker", "ci_failed")])

        self.assertNotEqual(event["eventId"], next_event["eventId"])
        self.assertIn("必須CIが失敗しました", next_event["prompt"])
        self.assertNotIn("進捗が60分以上", next_event["prompt"])

    def test_stall_message_preserves_task_and_thread_identity(self):
        _, event = plan(None, [("launch:TASK-1:worker-1", "stalled")])

        self.assertIn("進捗が60分以上確認できません: TASK-1（ワーカー: worker-1）", event["prompt"])

    def test_ci_failure_message_puts_reason_first_and_url_once(self):
        url = "https://github.com/a/b/pull/1"
        _, event = plan(None, [(f"pr:TASK-1:{url}", f"ci_failed:{url}:abc123")])
        line = event["prompt"].splitlines()[0]

        self.assertEqual(line, f"- 必須CIが失敗しました（対象版: abc123）: TASK-1（PR: {url}）")
        self.assertTrue(event["prompt"].endswith("元の世代と対象を再確認してください。"))

    def test_not_sent_retries_the_original_input(self):
        reserved, event = plan(None, [("worker", "stalled")])
        retryable = settled(reserved, "not_sent")
        retry_reserved, retry = plan(retryable, [("worker", "stalled")])

        self.assertEqual(retry, event)
        _, after_interruption = plan(retry_reserved, [("worker", "stalled")])

        self.assertIsNone(after_interruption)

    def test_resolved_unsent_findings_are_not_retried(self):
        reserved, first = plan(None, [("worker-a", "stalled"), ("worker-b", "failed")])
        retryable = settle(reserved, first["eventId"], "not_sent")
        state, replacement = plan(retryable, [("worker-b", "failed")])

        self.assertNotEqual(first["eventId"], replacement["eventId"])
        self.assertIn("worker-b", replacement["prompt"])
        self.assertNotIn("worker-a", replacement["prompt"])
        self.assertEqual(len(state["pending"]), 1)

    def test_uncertain_unsent_finding_is_kept_for_safe_retry(self):
        reserved, first = plan(None, [("worker", "stalled")])
        retryable = settle(reserved, first["eventId"], "not_sent")
        held, retry = prepare(retryable, parent="p", generation="g", findings=[],
                           uncertain_findings=[("worker", "stalled")])

        self.assertIsNone(retry)
        _, resumed = plan(held, [("worker", "stalled")])

        self.assertEqual(resumed, first)

    def test_interrupted_send_is_not_retried(self):
        reserved, event = plan(None, [("worker", "stalled")])

        self.assertIsNotNone(event)
        _, retry = plan(reserved, [("worker", "stalled")])

        self.assertIsNone(retry)

    def test_unknown_outcome_is_not_retried(self):
        reserved, _ = plan(None, [("worker", "stalled")])
        unknown = settled(reserved, "unknown")
        _, retry = plan(unknown, [("worker", "stalled")])

        self.assertIsNone(retry)

    def test_unknown_event_does_not_block_a_different_finding(self):
        reserved, first = plan(None, [("worker-a", "stalled")])
        unknown = settle(reserved, first["eventId"], "unknown")
        next_state, second = plan(unknown, [("worker-a", "stalled"), ("worker-b", "failed")])

        self.assertNotEqual(first["eventId"], second["eventId"])
        self.assertEqual(len(next_state["pending"]), 2)
        self.assertIn("worker-b", second["prompt"])

    def test_later_receipt_reconciles_only_the_matching_event(self):
        reserved, first = plan(None, [("worker-a", "stalled")])
        unknown = settle(reserved, first["eventId"], "unknown")
        state, second = plan(unknown, [("worker-a", "stalled"), ("worker-b", "failed")])
        receipt = {"generation": "g", "caller": "observer:watcher", "kind": "event", "eventId": first["eventId"], "outcome": "done"}
        reconciled = reconcile(state, [receipt], "watcher", [])

        self.assertEqual([item["event"]["eventId"] for item in reconciled["pending"]], [second["eventId"]])
        self.assertIn(["worker-a", "stalled"], reconciled["reported"])

    def test_uncertain_observation_does_not_forget_previous_findings(self):
        reserved, _ = plan(None, [("worker", "ci_failed")])
        delivered = settled(reserved, "done")
        waiting, event = prepare(delivered, parent="p", generation="g", findings=[], uncertain_findings=[("worker", "ci_failed")])

        self.assertIsNone(event)
        _, event = plan(waiting, [("worker", "ci_failed")])

        self.assertIsNone(event)

    def test_resolved_then_recurring_finding_has_a_new_id(self):
        reserved, first = plan(None, [("worker", "stalled")])
        delivered = settled(reserved, "done")
        cleared, event = plan(delivered, [])

        self.assertIsNone(event)
        _, second = plan(cleared, [("worker", "stalled")])

        self.assertNotEqual(first["eventId"], second["eventId"])

    def test_previous_generation_cannot_be_reused(self):
        reserved, _ = plan(None, [("worker", "stalled")])

        with self.assertRaises(ValueError):
            prepare(reserved, parent="p", generation="new", findings=[])


def plan(state, findings):
    return prepare(state, parent="p", generation="g", findings=findings)


def settled(state, outcome):
    return settle(state, state["pending"][0]["event"]["eventId"], outcome)
