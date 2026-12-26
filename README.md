# harnexus-crew

harnexus-crew gives AI orchestrators a CLI to track task state across the entire development workflow, from delegation through post-merge follow-up.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/crew-dark.svg">
  <img src="docs/crew.svg" alt="The orchestrator uses Crew to launch workers, request independent reviews and track PRs and CI. The optional task list shows whose turn it is.">
</picture>

## Task states

With [local monitoring](#local-monitoring) enabled, Crew reports one overall state per task and shows whose turn it is at each step.

| Overall state | What it means |
| --- | --- |
| `working` | A worker or reviewer is active. |
| `waiting` | All tracked workers and reviewers are idle. |
| `finished` | The orchestrator has accepted the completion report. |
| `unknown` | Crew lacks enough information to determine the state. |

Steps can overlap. For example, a task stays `working` while a reviewer is active, even if CI is still pending.
Once only CI is running, the task moves to `waiting`.

The default list shows steps that still need attention or have a pending result.

<!-- task-rules -->
| Step | Status | Whose turn |
| --- | --- | --- |
| Handoff | `pending` | Orchestrator |
| Handoff | `unconfirmed` | Orchestrator |
| Implementation | `working` | Worker |
| Implementation | `stalled` | Orchestrator |
| Implementation | `failed` | Orchestrator |
| Implementation | `interrupted` | Orchestrator |
| Implementation | `unobservable` | Orchestrator |
| Independent review | `requested` | Reviewer |
| Independent review | `stalled` | Orchestrator |
| Independent review | `failed` | Orchestrator |
| Independent review | `interrupted` | Orchestrator |
| Independent review | `unobservable` | Orchestrator |
| Review result delivery | `unconfirmed` | Orchestrator |
| Review result delivery | `processed` | None |
| PR review threads | `unresolved` | Unknown |
| Merge conflict | `conflicting` | Worker |
| Required CI checks | `pending` | CI |
| Required CI checks | `failed` | Worker |
| Required CI checks | `required_unknown` | Orchestrator |
| Required CI checks | `passed` | None |
| Pre-merge condition | `open` | Assigned participant |
| Pre-merge condition | `accepted` | None |
| Completion | `report_unconfirmed` | Orchestrator |
| Completion | `confirmation_needed` | Orchestrator |
| Completion | `accepted` | None |
| Post-merge follow-up | `open` | Assigned participant |
| Post-merge follow-up | `accepted` | None |
| PR monitoring | `unobservable` | Orchestrator |
| Overall monitoring | `unobservable` | Orchestrator |
<!-- /task-rules -->

When several statuses share a task, step and actor, the list shows `mixed` and includes the individual statuses in the breakdown.

A task can be `finished` while a recorded follow-up remains open.
Use `--all` to include [steps that need no further action](docs/autonomy-wake.md#工程別の判定).

## Get started

Install Git, a C compiler and either Nix or the MoonBit version pinned in [flake.nix](flake.nix).
Then run the installer from this checkout and add `~/.local/bin` to your `PATH`.

When upgrading from PID-based locks, finish any Cloud sends and stop all Crew commands and adapters that share the state directory before running the new version.
Restart any long-running adapters with the new binary. Keep the state directory on a local filesystem that supports `flock`.
An empty `.lock` file stays in place after release. Removing it while Crew is running can let two processes enter the same session.

```sh
scripts/install.sh
```

Set absolute paths to your [worker](https://github.com/riii111/dotfiles/blob/main/dot_codex/skills/task-session-launch/references/worker.md) and [reviewer](https://github.com/riii111/dotfiles/blob/main/dot_codex/skills/task-review-cycle/references/reviewer.md) templates in `~/.config/harnexus/task.json` (or `$XDG_CONFIG_HOME/harnexus/task.json`).

```json
{
  "templates": {
    "worker": "/absolute/path/to/worker.md",
    "reviewer": "/absolute/path/to/reviewer.md"
  }
}
```

Use `[$task-worker]({worker_skill})` in the worker template.
In the reviewer template, use `[$ai-code-review]({review_skill})`, `[checklist]({review_checklist}#レビュー時の確認事項)` and `[reply]({reply_path})`.
Crew resolves these files relative to the real template file. Autonomous reviews link to the inline return instructions.
The four original standard links still work. Crew checks literal `](` sequences even in code examples and rejects other relative links.

Run `harnexus-crew check` to verify the paths.
For local reviews, add `~/review-home` as a project in the Codex App.

## Usage

Run these commands from a Codex App chat. See the [workflow examples](docs/autonomy-workflow.md) for request files and the review cycle.

| Command | Action |
| --- | --- |
| `harnexus-crew launch --request launch.json` | Start a worker in its own worktree. |
| `harnexus-crew review --request review.json` | Request an independent review. |
| `harnexus-crew review-record --help` | Record a worker’s disposition and resolution of a review finding. |
| `harnexus-crew state` | List tracked workers and reviews. |
| `harnexus-crew state --issue OWNER/REPO#123` | Find recorded launches and pending requests by task ID or Issue reference. |
| `harnexus-crew state --request review.json --compact` | Check a review without printing the last prompt. |
| `harnexus-crew codex-cloud-worker get OWNER/REPO TASK_ID` | Look up a local Codex Cloud reservation. Use `prepare` to reserve, `attach OWNER/REPO TASK_ID THREAD_ID` to bind a worker or `cancel` to release a pending reservation. Requires `sqlite3` on PATH. |
| `harnexus-crew record-rework --input FILE` | Read one agent-rework observation from stdin and append it to the JSONL file unless already recorded. |
| `harnexus-crew watch --link <PR URL>` | Link the PR to this chat via [pr-wake](https://github.com/riii111/pr-wake). |
| `harnexus-crew watch --status` | Show PR watch status as JSON. |

Use `harnexus-crew --help` for options and `harnexus-crew environment` to check the current environment.

`state --issue` lists the matching fields in `evidence`. A bare number such as `#123` is marked `ambiguous` when the repository is unknown. Check the current thread before assigning work. A saved record alone cannot establish whether the worker is still active.

`state --request` can look up an earlier launch or review after a referenced document has been removed. Keep the request JSON and, for reviews, the checkout. Sending and resolving still require the referenced files.

### Scheduled dispatch

Each command reads JSON from standard input and prints a JSON result. Keep the dispatch lock while updating a ledger item. The caller supplies observations and handles launches and messages.

| Command | Action |
| --- | --- |
| `harnexus autonomy list \| harnexus-crew dispatch-check` | Map active assignments to ledger keys and report unresolved issues. |
| `harnexus-crew dispatch-purpose < candidates.json` | Select eligible keys in priority order, subject to the supplied limit. |
| `harnexus-crew dispatch-state items/job.yaml < observation.json` | Apply an operation with an offset timestamp and observed facts. Requires Mike Farah’s yq v4. |

For example, `{"operation":"approval","now":"2026-12-18T08:00:00+09:00"}` checks whether a plan is unused and approved. A successful `prepare_launch` writes `requests/job.json` and points the worker to the dispatch instructions in `~/.codex/skills`.

For `reconcile`, supply `facts.scheduled_parent_active: true` when the scheduled parent owns the item. Issue and PR observations are applied first; the legacy worker turn and resumption checks are skipped while the parent remains active. Omit it or pass `false` after the parent ends to use the legacy checks.

### Record a review finding

A worker started by `launch` can record its explicit decision and the finding’s resolution after receiving an independent review. Use the same review request and the full base and head SHAs of the review that identified the finding. The finding ID is the ID in that review. Use a new event ID for each change and keep the same event ID and fields when retrying.

```sh
harnexus-crew review-record --request review.json --event event-1 --finding B1 \
  --base 1111111111111111111111111111111111111111 --head 2222222222222222222222222222222222222222 \
  --decision accepted --resolution unknown
```

For a structured autonomous review, run `harnexus-crew state --request review.json` and pass its `autonomyReturnEventId` as `--review-event`. Keep that return ID for later updates; `--event` remains the unique ID of each update. The host must have recorded the matching return and finding ID.

Decision is `accepted`, `rejected`, `deferred`, or `unknown`. Resolution is `resolved`, `unresolved`, or `unknown`; recording a decision never implies a resolution. When either changes, record both current values with a new event ID. A previously recorded finding keeps its original base and head when a later review changes the candidate. Record an undecided finding with `unknown` before requesting the next review; after the candidate changes, only an already recorded finding can be updated. Update event IDs contain only ASCII letters, digits, `.`, `_`, or `-`. Structured-review finding IDs use the host's nonempty, trimmed IDs of at most 256 UTF-16 code units; legacy finding IDs retain the ASCII restriction. Do not put secrets or conversation text in IDs.

The command returns the path of an owner-only event list in the existing local review state. The same event and fields are saved once; reusing an event ID with different fields fails. A missing record means no information was recorded, not that there were no findings. The worker makes each entry explicitly, so coverage is not automatic. The command applies to local Codex App workers started by Crew; Cloud and workers started elsewhere are not covered.

### Migrating existing commands

Run local tasks from the Codex App. Crew rejects requests from T3 Code before sending them.

| Previous command | Use instead |
| --- | --- |
| `harnexus-crew cloud` | `harnexus cloud --prompt-file FILE` or `harnexus cloud --link SESSION_OR_URL` |
| `harnexus-crew watch` | `pr-wake watch run` |
| `harnexus-crew watch --dry-run` | `pr-wake watch dry-run` (optionally with `--pr PR`) |
| `harnexus-crew watch --sender` | `pr-wake watch sender` |
| `harnexus-crew watch --release PR` | `pr-wake watch release PR` |
| `python3 -m scripts.autonomy_wake` | [`harnexus-crew monitor`](docs/autonomy-wake.md#旧版からの移行) |

For Cloud sessions, check the project and prompt before sending. If the outcome is unclear, check the App before retrying to avoid starting a second session.
Reviews inside Cloud sessions still use `harnexus-crew review`.

## Local monitoring

To keep the current [harnexus](https://github.com/riii111/harnexus) thread in charge, link the autonomy skills from a checkout you plan to keep.

```sh
python3 scripts/link-autonomy-skills.py "${CODEX_HOME:-$HOME/.codex}/skills"
```

In that thread, invoke `$autonomy-start` with a goal, permissions and a stopping condition.
Use `$autonomy-stop` to end the delegation.

At each start, the skill runs `harnexus-crew bind-observer --generation ID` from the workspace root.
It grants the observer access for that generation only if the [observer configuration](skills/autonomy-wake-setup/SKILL.md#初回設定) covers the workspace and every repository in the task.

For read-only reports without a monitor manifest, use `harnexus-crew reports`.
The [work report guide](docs/work-reports.md) describes task selection, available evidence and missing records.

For a live task list, follow the [monitoring guide](docs/autonomy-wake.md) to configure the observer and initialize the state file.
The installed Crew binary runs the monitor without Python or a checkout.
It uses `harnexus observer progress`, pr-wake and [gh-loupe](https://github.com/riii111/gh-loupe).
If you already schedule the Python command, [migrate the existing state](docs/autonomy-wake.md#旧版からの移行) before starting the new job.

To see just the steps that need the orchestrator's attention, run this read-only query.
Omit `--actor orchestrator` to include other participants and steps with no known assignee.

```sh
harnexus-crew monitor list \
  --manifest /absolute/manifest.json --state /absolute/state.json \
  --actor orchestrator
```

Before merging, the orchestrator can check [merge evidence and gaps](docs/autonomy-wake.md#マージ判断の根拠).
For example, Crew flags approvals that cover an earlier commit and lists [conditions recorded during review](docs/autonomy-wake.md#影響の調査結果と条件).

For alerts, schedule [`run`](docs/autonomy-wake.md#実行).
It notifies the orchestrator about stalls, failed checks and delivery problems while normal progress stays quiet.
