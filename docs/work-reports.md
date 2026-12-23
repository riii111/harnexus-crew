# Read-only work reports

`harnexus-crew reports` lists active parent registrations from Harnexus. It does not claim that the list includes stopped registrations or every task.

`harnexus-crew reports --parent PARENT --generation GENERATION` returns a version 1 JSON report for the matching active registration. `--task-id TASK` selects one task. A missing task is an error because the available launch records cannot establish that a parent-only task does not exist. Collection fails if the host, identity or launch records cannot be checked, or if the registration changes while collecting.

Task identity consists of the parent, generation and task ID. Launches with the same identity across projects are grouped. A launch's permitted target is recorded separately from the completion target: permission to implement or create a draft does not prove what work was requested or completed. Existing launch records do not establish the actual target, claim, validation, questions, or the completeness of the PR list. These fields remain unknown and `completion.verified` remains false. `coverage` identifies those gaps; an empty list does not establish the absence of a question, artifact or PR. `updatedAt` is null when the source update time is unknown.

For PR URLs in matching review records within the parent's repositories, the report collects the current PR facts and calls the same review-status evaluation as the rest of Crew. `observations` contains those results separately from the worker's claim. An unavailable PR or review remains unknown. The report does not infer other PRs from issue titles, watch configuration or repository activity. No coordinator acceptance is inferred.

## Selected morning report

`--selection FILE` takes a JSON object with the selected old `reportThread` and `items`. Each item has an `item` key and may explicitly include an `identity` object containing `parentThreadId`, `generation` and `taskId`. Only explicitly selected identities are displayed; entries without an identity are reported as unmatched. The caller selects entries using the original plan, decision notes and approval history, not issue similarity or all active delegations.

```json
{
  "reportThread": "old-report-thread",
  "items": [
    {"item": "manual:one", "identity": {"parentThreadId": "p", "generation": "g", "taskId": "t"}},
    {"item": "manual:two"}
  ]
}
```

The supplied identity limits display but does not establish a trustworthy migration mapping. Until the original launch or handoff records can be verified, every selected old item appears in `coverage.legacyUnmatched` and `legacyMappings` is empty. Its existing Desk view remains the source for old read state and drafts.

Parent-only task registration, claims, evidence, questions, trustworthy legacy mappings and stable source update times require a recording source. A later writer can supply these fields without changing the read-only command into a sender or scheduler.
