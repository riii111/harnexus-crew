# Work reports

`harnexus-crew reports` lists active parent registrations from Harnexus. It does not claim that the list includes stopped registrations or every task.

`harnexus-crew reports --parent PARENT --generation GENERATION` returns a version 1 JSON report for the matching registration, including one stopped or expired in the same generation. `--task-id TASK` selects one task. A missing task is an error because the available launch records cannot establish that a parent-only task does not exist. Collection fails if the host, identity or launch records cannot be checked, or if the registration changes while collecting. A restarted parent with a different generation cannot be read through the previous generation.

Task identity consists of the parent, generation and task ID. Launches with the same identity across projects are grouped. A launch's permitted target is recorded separately from the completion target: permission to implement or create a draft does not prove what work was requested or completed. If no report was registered, the actual target, claim, validation, questions and completeness of the PR list remain unknown, and `updatedAt` is null. `coverage` identifies those gaps.

Missing progress alone leaves `blocker` null. A recorded launch refusal remains a blocker. An empty question list with `coverage.questions: "unavailable"` does not establish that there are no questions.

An autonomous launch may include a `report` object with `title`, `goal`, `target`, and `expectedPullRequests`. The parent supplies the actual target; Crew checks it against `completionTarget` and any research-only instruction. After the worker is created and bound, Crew uses the normal report-write checks to register it. `reportRegistration.status` is `registered` with the write result, `unconfirmed` with the input and error, or `saved_inconsistent` when the write succeeded but the assignment changed. Inspect the report and launch records after an unconfirmed result; an identical write can use the same event ID and input. For `saved_inconsistent`, inspect the records and do not resend automatically. An existing launch returns `not_attempted`; an unbound launch returns `not_attempted_unbound`. None of these outcomes starts another worker.

For one new draft, the parent may add `"draftCandidate":{"repository":"owner/repo","author":"login","headBranch":"feature","baseBranch":"main"}` to the autonomous launch request. This requires a draft or merge target and an initially empty `expectedPullRequests`. Crew records the request time before creating the worker. For an existing PR, use `expectedPullRequests` instead.

Run `harnexus-crew reports --parent PARENT --generation GENERATION --task-id TASK --draft-candidates` to compare watched PRs with those conditions and the parent's current selection. This opt-in query checks the active generation, unique bound worker, watch, GitHub author, creation time, repository, branches, draft state, and a matching head in a Crew review record. Candidate matching reads each relevant PR once in addition to any normal report observations and rechecks the relevant watch assignments. A PR created within the same second as the request, a watch being handed over, a missing fixed head, an unavailable source, or ambiguous records remain unconfirmed. `comparison` is `match`, `different`, or `unconfirmed`; multiple eligible PRs are ambiguous. The query does not register a PR or change completion evidence. Older launches have no recorded permission or request time and remain unconfirmed. Ordinary reports perform no additional candidate queries.

The optional launch field `stackPullRequest` declares the confirmed stacking target. A URL must also appear in `documentRefs` and have a `startingBranch`. Explicit null declares no stacking dependency; omission means unknown. `prepare_launch` generates the URL from an explicit stack in the plan; callers may pass `facts.stackPullRequest: null` only after confirming that neither a stack nor a handoff is intended. Reports emit `dependsOn` only when the task has one PR and one launch. A declared parent must be in the same report, remain unmerged, and have a head matching the child's observed base. Once the declared parent is merged, the dependency is unknown until the child's target is independently confirmed. An explicit null produces an empty list only when the base is observed and no other unmerged PR in the report has that head. Conflicting declarations or insufficient observations leave the field absent. All appearances of a PR share the same display data.

For PR URLs registered by the parent, reported by the worker, or found in matching review records within the parent's repositories, the report collects current PR facts and calls the same review-status evaluation as the rest of Crew. A URL shared by these sources uses one observation. `observations` contains those results separately from the worker's claim; a parent registration alone does not add to the claim or its completion evidence. `completion.reason` and `completion.evidence` explain the available verification; a null evidence value or a negative result does not remove the reported result. Draft completion is verified only when the parent declares a nonempty expected PR list, the worker claims completion and validation for exactly that list, every observed PR used for verification is on that list, and each open draft has the claimed head, passing required checks, no unresolved threads and a matching independent LGTM for that head. Coordinator acceptance and permission to merge are separate.

## Record a report

`harnexus-crew report-write --input FILE` sends one JSON object to the local Harnexus report store. The command uses the current `CODEX_THREAD_ID` and the host's existing trust boundary. The parent registers the task and sets the goal, target and expected PRs; an assigned worker can update only its own progress. A parent-only task has a null `workerThreadId` and may place its progress in `selfReport`. Assigned tasks require one confirmed, bound launch for the task and the same worker. The target must fit the launch permission and any research-only launch instruction. The registered goal and target cannot be changed through this command.

### Update selected fields

`harnexus-crew report-patch --input FILE` reads the latest registered task, replaces only fields in `changes`, and sends the resulting complete payload through the same authorization and assignment checks as `report-write`. The parent can update parent fields, such as `expectedPullRequests` and `expectedHeads`; the assigned worker can update worker progress fields. Fields not named in `changes` remain as saved. Arrays and objects named in `changes` are replaced as a whole. An absent first worker report starts with empty arrays and heads, an empty blocker, `nextActor: "unknown"`, and `complete: false`; supply `progress` and `claimed` for that first update. Set `handoff: true` on a worker update to set `nextActor` to `coordinator`; it cannot be combined with an explicit `nextActor`.

For example, an assigned worker can provide:

```json
{
  "parentThreadId": "example-parent", "generation": "example-generation", "taskId": "R1",
  "workerThreadId": "example-worker", "eventId": "R1-progress-2",
  "changes": {"progress": "Waiting for CI"}
}
```

Use a new input file and event ID for each new update. Before sending, Crew creates an owner-only `FILE.journal` containing the original input, the exact full request, the report and assignment used to prepare it. Keep this file for recovery; the adjacent lock file serializes operations on it. An unknown outcome leaves the journal prepared. Run the same command with the unchanged input to resend the exact same event and payload; a changed assignment stops recovery for inspection. Do not create a new event when the outcome is unknown. A saved-but-inconsistent result also requires inspection, not an automatic resend.

Only exit 4 with `outcome: "rejected"` and `reason: "report_revision_conflict"` establishes that the write was rejected for a revision conflict. `report-patch` returns `{"status":"conflict",...}` and records that outcome in the journal. To retry, change only `eventId` in the same input file and run the command with `--retry`. Crew rereads the task and checks the assignment, changed fields and decision context before preparing the new request; if they changed, it stops. The checks are conservative: a change to the other party's payload prevents a retry, and changes other than a worker's progress text require the entire previous payload to match. A handoff always requires the entire payload to match. If the retry's outcome becomes unknown, omit `--retry` and rerun the unchanged input to recover that exact request.

The new Crew accepts the existing full-payload `report-write` interface with either host. On an older host, a nonzero response without the exact conflict reason remains an unknown outcome. An older Crew can still write full payloads to a new host, but cannot distinguish this conflict and must retain the original event and input. Detect partial-update support by `harnexus-crew report-patch --help`; deploy the new host first to make confirmed conflict retries available.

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

## Goal evidence

The following optional fields extend the parent and progress payloads above. The host stores the two payloads separately and only the parent can update the parent payload. Each update uses the normal revision and event rules. The parent goal and target remain fixed; evidence can be updated with a new revision. Old records remain readable and unverified when the new evidence is missing. The whole selected record and launch are checked again after collection, so a concurrent change fails the read.

- **Research:** The worker adds `"researchResult":{"conclusion":"...","evidence":["..."]}` to the progress payload. After independently evaluating it against the task goal, the parent adds `"researchAssessment":{"goal":"...","result":{"conclusion":"...","evidence":["..."]},"verdict":"confirmed","reason":"..."}` to the parent payload. The goal and entire result must match the saved worker result. `unconfirmed` is also allowed. A parent-only result remains visible as `researchResult` but cannot be independently confirmed by that parent. An evaluation is a confirmation of the result against the goal, not final acceptance.
- **Implementation:** The parent adds `"implementationTarget":{"repository":"owner/repo","head":"<40-character SHA>","pr":"https://github.com/owner/repo/pull/1"}`; the worker adds `"implementation":{"repository":"owner/repo","head":"<same SHA>"}` and lists that PR and head in `pullRequests` and `heads`. For a parent-only task, use `selfReport` as the progress payload. Crew checks that the repository is authorized, the PR belongs to it, the reported head matches, and `gh-loupe pr checks --required --wait --head <SHA>` reports at least one required check, all successful, with required status confirmed. The current PR observation must also match that head. A missing PR may be represented by null or an omitted `pr`; the result remains unverified without a version-bound check and no PR is required to be created.
- **Merge:** The parent supplies a nonempty `expectedPullRequests` and `expectedHeads`, an object mapping each URL to its full head SHA. The progress payload reports exactly those URLs and heads. Crew observes each authorized PR and verifies every one is `MERGED` at the specified head. The merge commit is a separate GitHub value and is not substituted for the PR head. A parent-only task still requires the GitHub observations.

For all targets, a completion claim is required. Missing, changed, unavailable, duplicated or conflicting evidence remains unverified. The result only describes the stated target and does not grant authority or establish coordinator acceptance. Case variants of the same repository or PR URL are treated as one identity; commit IDs are full lowercase SHAs.
