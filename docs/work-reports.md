# Work reports

`harnexus-crew reports` lists active parent registrations from Harnexus. It does not claim that the list includes stopped registrations or every task.

`harnexus-crew reports --parent PARENT --generation GENERATION` returns a version 1 JSON report for the matching active registration. `--task-id TASK` selects one task. A missing task is an error because the available launch records cannot establish that a parent-only task does not exist. Collection fails if the host, identity or launch records cannot be checked, or if the registration changes while collecting.

Task identity consists of the parent, generation and task ID. Launches with the same identity across projects are grouped. A launch's permitted target is recorded separately from the completion target: permission to implement or create a draft does not prove what work was requested or completed. If no report was registered, the actual target, claim, validation, questions and completeness of the PR list remain unknown, and `updatedAt` is null. `coverage` identifies those gaps.

For reported PR URLs and matching review records within the parent's repositories, the report collects current PR facts and calls the same review-status evaluation as the rest of Crew. `observations` contains those results separately from the worker's claim. Draft completion is verified only when the parent declares a nonempty expected PR list, the worker claims completion and validation for exactly that list, every observed PR is on that list, and each open draft has the claimed head, passing required checks, no unresolved threads and a matching independent LGTM for that head. Research, implementation and merge completion remain unverified because the current sources do not independently establish those outcomes. Coordinator acceptance and permission to merge are separate.

## Record a report

`harnexus-crew report-write --input FILE` sends one JSON object to the local Harnexus report store. The command uses the current `CODEX_THREAD_ID` and the host's existing trust boundary. The parent registers the task and sets the goal, target and expected PRs; an assigned worker can update only its own progress. A parent-only task has a null `workerThreadId` and may place its progress in `selfReport`. Assigned tasks require one confirmed, bound launch for the task and the same worker. The target must fit the launch permission and any research-only launch instruction. The registered goal and target cannot be changed through this command.

For example, the parent registers a parent-only investigation:

```json
{
  "parentThreadId": "parent", "generation": "generation", "taskId": "R1",
  "eventId": "R1-register", "expectedRevision": 0, "workerThreadId": null,
  "payload": {
    "title": "Compare options", "goal": "Choose a migration path", "target": "research",
    "expectedPullRequests": [],
    "selfReport": {
      "progress": "Comparison recorded", "artifacts": ["memo"], "validation": ["checked examples"],
      "blocker": "", "nextActor": "coordinator", "claimed": "Comparison complete", "complete": true,
      "questions": [], "pullRequests": [], "heads": {}
    }
  }
}
```

For an assigned task, omit `selfReport`, set `workerThreadId` to the confirmed worker, and set `target` to `research`, `implementation`, `draft_pr` or `merge`. `expectedPullRequests` is an array of authorized GitHub PR URLs. Owner and repository names are compared case-insensitively; a PR can appear only once in each list, and output URLs are lowercase. The worker uses the same outer fields and supplies the progress object as `payload`. The `heads` object maps every reported PR URL to its full lowercase head SHA; use an empty object when there are no PRs. Its `questions` contain `id`, `recipient`, `kind`, `text` and `options`; each option has `text` and optional `recommended`. Question IDs must be unique. Questions are display data, not authorization to send.

Use the returned `revision` as the next `expectedRevision` and a new `eventId` for a different update. When the outcome is unknown, retry the identical request with the same event ID; do not substitute a new event. Harnexus checks the current generation, assignment, revision and duplicate event atomically with storage. `updatedAt` is the host's recorded content update time; an identical retry or new event with unchanged content keeps it unchanged. An unavailable or malformed capability or store response fails closed. The one recognized older host response permits the previous incomplete read-only report but rejects new writes; other errors are not treated as old-host compatibility.

Crew checks the task's launch before and after a successful host write. If the second check finds an inconsistent or unavailable assignment, the command reports that the write was saved and requires inspection; it does not automatically resend or reassign the report. Inspect the saved report, launch records and current generation before choosing a recovery action. Reads fail for a task whose report and launch disagree. A concurrent change to an unrelated task does not prevent a task-specific read or write. The host does not atomically bind a launch's task ID to a report, so the consistency check cannot prevent the write itself in that race.

Research completion needs an independently readable, versioned result and an assessment tied to that result and the agreed research goal; an artifact name alone cannot establish that the investigation answered the goal. Implementation completion needs an independently observed repository and commit, plus validation evidence tied to that commit from a trusted execution or attestation. The current string fields provide neither binding. A future evidence contract must define how to obtain and authenticate those records, how to handle missing or changed evidence, and what each verified result means. Coordinator acceptance remains a separate decision.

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

Legacy mappings still require independently verified launch or handoff records. Recording and reading reports neither sends a question nor starts a scheduled task.
