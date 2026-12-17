import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_history import observe


class WakeHistoryTest(unittest.TestCase):
    def test_unresolved_receipt_survives_leaving_the_window(self):
        state, findings = check(None, [receipt("first", "unknown")])

        self.assertEqual(findings, [("receipt:worker:event:first", "delivery_unknown")])
        state, findings = check(state, [receipt(str(i), "done") for i in range(200)])

        self.assertIn(("receipt:worker:event:first", "delivery_unknown"), findings)
        self.assertIn(("history", "coverage_unknown"), findings)

    def test_confirmed_receipt_clears_unknown(self):
        state, _ = check(None, [receipt("first", "unknown")])
        _, findings = check(state, [receipt("first", "done")])

        self.assertEqual(findings, [])

    def test_overlap_maintains_coverage(self):
        state, _ = check(None, [receipt("old", "done")])
        _, findings = check(state, [receipt("old", "done")] + [receipt(str(i), "done") for i in range(199)])

        self.assertEqual(findings, [])

    def test_only_explicit_new_reconciliation_clears_gap(self):
        state, _ = check(None, [receipt("old", "done")])
        state, findings = check(state, [receipt(str(i), "done") for i in range(200)])

        self.assertIn(("history", "coverage_unknown"), findings)
        _, findings = observe(state, [], generation="g", reconciled="reviewed-again", resolved=[])

        self.assertEqual(findings, [])


def receipt(event, outcome):
    return {"generation": "g", "caller": "worker", "kind": "event", "eventId": event, "outcome": outcome}


def check(previous, receipts):
    return observe(previous, receipts, generation="g", reconciled="reviewed", resolved=[])
