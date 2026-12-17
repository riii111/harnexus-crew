import unittest

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.wake_decision import evaluate, target_from_progress


class WakeDecisionTest(unittest.TestCase):
    def test_unchanged_work_is_reported_after_one_hour(self):
        initial, findings = check(None, 0, target())

        self.assertEqual(findings, [])
        later, findings = check(initial, 3599, target())

        self.assertEqual(findings, [])
        _, findings = check(later, 3600, target())

        self.assertEqual(findings, [("worker", "stalled")])

    def test_progress_restarts_the_stall_clock(self):
        initial, _ = check(None, 0, target())
        progressed, findings = check(initial, 3599, target(progress="two"))

        self.assertEqual(findings, [])
        _, findings = check(progressed, 3600, target(progress="two"))

        self.assertEqual(findings, [])

    def test_completed_work_is_not_reported_as_stalled(self):
        initial, _ = check(None, 0, target(complete=True))
        _, findings = check(initial, 3600, target(complete=True))

        self.assertEqual(findings, [])

    def test_unknown_progress_is_reported_and_does_not_hide_other_issues(self):
        initial, _ = check(None, 0, target())
        unknown, findings = check(initial, 3600, target(progress=None, issues=["delivery_unknown"]))

        self.assertEqual(findings, [("worker", "delivery_unknown"), ("worker", "unavailable")])
        _, findings = check(unknown, 3601, target())

        self.assertEqual(findings, [])

    def test_missing_observation_is_reported(self):
        _, findings = check(None, 0, None)

        self.assertEqual(findings, [("worker", "unavailable")])

    def test_findings_remain_visible_until_the_observation_clears(self):
        initial, findings = check(None, 0, target(issues=["ci_failed"]))

        self.assertEqual(findings, [("worker", "ci_failed")])
        later, findings = check(initial, 60, target(issues=["ci_failed"]))

        self.assertEqual(findings, [("worker", "ci_failed")])
        _, findings = check(later, 120, target())

        self.assertEqual(findings, [])

    def test_previous_state_cannot_be_reused_for_a_new_generation(self):
        initial, _ = check(None, 0, target())

        with self.assertRaises(ValueError):
            evaluate(initial, parent="parent", generation="new", now=60, targets={})

    def test_backwards_clock_is_not_used_to_infer_progress(self):
        initial, _ = check(None, 60, target())

        with self.assertRaises(ValueError):
            check(initial, 0, target())

    def test_progress_response_for_a_different_child_is_unavailable(self):
        self.assertIsNone(target_from_progress("worker", response(childThreadId="other"), 1000))

    def test_running_without_a_progress_token_is_unavailable(self):
        observed = target_from_progress("worker", response(progressToken=None), 1000)
        _, findings = check(None, 0, observed)

        self.assertEqual(findings, [("worker", "unavailable")])

    def test_finished_turn_is_not_treated_as_task_completion(self):
        observed = target_from_progress("worker", response(status="completed", progressToken=None), 1000)
        initial, findings = check(None, 0, observed)

        self.assertEqual(findings, [])
        _, findings = check(initial, 3600, observed)

        self.assertEqual(findings, [("worker", "stalled")])

    def test_interrupted_turn_is_reported(self):
        observed = target_from_progress("worker", response(status="interrupted"), 1000)
        _, findings = check(None, 0, observed)

        self.assertEqual(findings, [("worker", "interrupted")])


def response(**changes):
    result = {"outcome": "done", "observedAt": 1000, "childThreadId": "worker", "turnId": "turn", "status": "inProgress", "progressToken": "one"}
    result.update(changes)
    return result


def target(progress="one", complete=False, issues=()):
    return {"progress": progress, "complete": complete, "issues": issues}


def check(previous, now, observation):
    return evaluate(previous, parent="parent", generation="generation", now=now, targets={"worker": observation})
