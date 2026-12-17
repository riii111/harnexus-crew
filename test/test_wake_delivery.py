import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_delivery import prepare, settle


class WakeDeliveryTest(unittest.TestCase):
    def test_unchanged_findings_are_not_sent_twice(self):
        reserved, event = plan(None, [("worker", "stalled")])
        self.assertIsNotNone(event)
        delivered = settle(reserved, "done")
        _, event = plan(delivered, [("worker", "stalled")])
        self.assertIsNone(event)

    def test_new_finding_is_delivered_after_the_first(self):
        reserved, event = plan(None, [("worker", "stalled")])
        delivered = settle(reserved, "done")
        _, next_event = plan(delivered, [("worker", "stalled"), ("worker", "ci_failed")])
        self.assertNotEqual(event["eventId"], next_event["eventId"])
        self.assertIn("ci_failed", next_event["prompt"])
        self.assertNotIn("stalled", next_event["prompt"])

    def test_not_sent_retries_the_original_input(self):
        reserved, event = plan(None, [("worker", "stalled")])
        retryable = settle(reserved, "not_sent")
        retry_reserved, retry = plan(retryable, [("worker", "ci_failed")])
        self.assertEqual(retry, event)
        _, after_interruption = plan(retry_reserved, [("worker", "ci_failed")])
        self.assertIsNone(after_interruption)

    def test_interrupted_send_is_not_retried(self):
        reserved, event = plan(None, [("worker", "stalled")])
        self.assertIsNotNone(event)
        _, retry = plan(reserved, [("worker", "stalled")])
        self.assertIsNone(retry)

    def test_unknown_outcome_is_not_retried(self):
        reserved, _ = plan(None, [("worker", "stalled")])
        unknown = settle(reserved, "unknown")
        _, retry = plan(unknown, [("worker", "stalled")])
        self.assertIsNone(retry)

    def test_uncertain_observation_does_not_forget_previous_findings(self):
        reserved, _ = plan(None, [("worker", "ci_failed")])
        delivered = settle(reserved, "done")
        waiting, event = prepare(delivered, parent="p", generation="g", findings=[], uncertain_targets=["worker"])
        self.assertIsNone(event)
        _, event = plan(waiting, [("worker", "ci_failed")])
        self.assertIsNone(event)

    def test_resolved_then_recurring_finding_has_a_new_id(self):
        reserved, first = plan(None, [("worker", "stalled")])
        delivered = settle(reserved, "done")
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
