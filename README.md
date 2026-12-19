# harnexus-crew

harnexus-crew is a CLI that helps an AI orchestrator manage parallel tasks from assignment through post-merge follow-up.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/crew-dark.svg">
  <img src="docs/crew.svg" alt="The orchestrator uses Crew to launch workers, request independent reviews and track PRs and CI. The optional task list shows whose turn it is.">
</picture>

With [local monitoring](#local-monitoring) enabled, the orchestrator can pick up where it left off without reopening every chat.

For example, if a worker pushes a fix after approval, Crew shows that the approval covers an earlier commit.
The orchestrator decides whether to merge. Afterward, any recorded follow-up stays on the list until the orchestrator accepts the result.

## Get started

Install Git, a C compiler and either Nix or the MoonBit version pinned in [flake.nix](flake.nix).
Then run the installer from this checkout and add `~/.local/bin` to your `PATH`.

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

Run `harnexus-crew check` to verify the paths.
For local reviews, add `~/review-home` as a project in the Codex App.

## Usage

Run these commands from a Codex App chat. See the [workflow examples](docs/autonomy-workflow.md) for request files and the review cycle.

| Command | Action |
| --- | --- |
| `harnexus-crew launch --request launch.json` | Start a worker in its own worktree. |
| `harnexus-crew review --request review.json` | Request an independent review. |
| `harnexus-crew state` | List tracked workers and reviews. |
| `harnexus-crew state --request review.json --compact` | Check a review without printing the last prompt. |
| `harnexus-crew watch --link <PR URL>` | Link the PR to this chat via [pr-wake](https://github.com/riii111/pr-wake). |
| `harnexus-crew cloud --prompt-file request.md` | Start a Claude Cloud session. |

Use `harnexus-crew --help` for options and `harnexus-crew environment` to check the current environment.

<details>
<summary>Using T3 Code</summary>

Crew supports `launch`, `review`, `state` and `resolve` through the `t3` CLI.
Run `t3 project add ~/review-home` before the first review and put `reply-T3.md` beside the other reviewer replies.
Then check the `t3` section of `harnexus-crew check`.

Set thinking levels and change the model for re-reviews in T3 Code.
PR monitoring requires a T3-compatible version of pr-wake. Cloud sessions require the Codex App.

</details>

## Local monitoring

To keep the current [harnexus](https://github.com/riii111/harnexus) thread in charge, link the autonomy skills from a checkout you plan to keep.

```sh
python3 scripts/link-autonomy-skills.py "${CODEX_HOME:-$HOME/.codex}/skills"
```

In that thread, invoke `$autonomy-start` with a goal, permissions and a stopping condition.
Use `$autonomy-stop` to end the delegation.

For a live task list, follow the [monitoring guide](docs/autonomy-wake.md) to configure the observer and initialize the state file.
The monitor runs from this checkout and needs Python 3, `harnexus observer progress`, `harnexus-crew` and [gh-loupe](https://github.com/riii111/gh-loupe).

To see just the steps that need the orchestrator's attention, run this read-only query.
Omit `--actor orchestrator` to include other participants and steps with no known assignee.

```sh
python3 -m scripts.autonomy_wake list \
  --manifest /absolute/manifest.json --state /absolute/state.json \
  --actor orchestrator
```

The list includes [merge evidence and gaps](docs/autonomy-wake.md#マージ判断の根拠) and [follow-ups recorded during review](docs/autonomy-wake.md#影響の調査結果と条件).

For alerts, schedule [`run`](docs/autonomy-wake.md#実行).
It notifies the orchestrator about stalls, failed checks and delivery problems while normal progress stays quiet.
