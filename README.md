# harnexus-crew

My CLI for starting workers, requesting reviews, and monitoring PRs in [harnexus](https://github.com/riii111/harnexus).
Shared as a reference for Codex App and T3 Code setups using my workflow and prompt templates.

## Install

Requires Git, a C compiler, and either Nix or the MoonBit version pinned in [flake.nix](flake.nix).

From this checkout, run:

```sh
scripts/install.sh
```

Installs `harnexus-crew` to `~/.local/bin`.
Add that directory to `PATH`.
Use `scripts/install.sh --prefix /absolute/path` for another location.
The script builds with `moon` on `PATH`, or with the pinned toolchain through `nix develop` when there is none.
If the build or its checks fail, the installed binary stays as it was.

## Use

Run commands from a worker or orchestration chat in harnexus or T3 Code.

Set prompt template paths in `~/.config/harnexus/task.json` (under `$XDG_CONFIG_HOME` when set).
Both `templates.worker` and `templates.reviewer` take absolute paths.
For local reviews, add `~/review-home` as a project in Codex App.
PR monitoring requires [pr-wake](https://github.com/riii111/pr-wake) on `PATH`.
Local Codex reviews and PR links use `harnexus autonomy origin` when harnexus is installed; update harnexus to a version that supports it.
PR links, including an autonomous worker's, preserve an existing owner's registration.

| Command                                        | Purpose                                  |
| ---------------------------------------------- | ---------------------------------------- |
| `harnexus-crew launch --request task.json`     | Start a worker in its own worktree.      |
| `harnexus-crew review --request review.json`   | Request an independent review.           |
| `harnexus-crew state`                          | Inspect tracked workers and reviews.     |
| `harnexus-crew cloud --prompt-file request.md` | Start a Claude Cloud session in the app. |
| `harnexus-crew watch --link <PR URL>`          | Link PR monitoring to the current chat.  |

Use `harnexus-crew state --request review.json --compact` to inspect a session without its last prompt.
If the caller has no matching state or pending record, compact output says so and points to the parent and generation listing.

## Optional: keep the current thread in charge

Install the autonomy-capable harnexus host first. From a **stable** crew checkout, link the explicitly invoked Skills once:

```sh
python3 scripts/link-autonomy-skills.py "${CODEX_HOME:-$HOME/.codex}/skills"
```

For Claude Code's Skill directory use `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills"` instead. The links follow this checkout's updates and never overwrite an existing Skill. Linking installs instructions only: it does not activate a thread or start a service. To uninstall, remove only the links installed by this script.

In a supported local harnexus thread, use `$autonomy-start` with the goal, allowed work and stopping condition, and `$autonomy-stop` to return to ordinary conversation. An Issue is optional. Calling task-orchestration alone does not enable this mode. Autonomous launches use the normal crew request, but pass through the host's generation check via `launch --autonomy-generation ID`. T3 Code and unattached cloud sessions have no such host gate; never substitute an ordinary launch there. The registered worker requests reviews through `review --autonomy-generation ID` and receives the results directly through the host gate. See [the Issue-free and worker-to-parent walkthroughs](docs/autonomy-workflow.md) for autonomy examples.

To let Dots wake a parent, invoke [`$autonomy-wake-setup`](skills/autonomy-wake-setup/SKILL.md) once on the approved PC. It enables harnexus's observer inbox, records which workspaces and repositories the observer may see, and gives the steps for the Dots scheduled run. After setup, `$autonomy-start` permits the observer for each generation, so no link is needed for each case.

## T3 Code

`launch`, `review`, `state` and `resolve` also work in T3 Code through its `t3` CLI.
Before the first review, run `t3 project add ~/review-home`.
The reviewer template needs a `reply-T3.md` beside its other replies.
The task skills need `T3CODE_THREAD_ID` and T3 Code's thread tools, such as `t3_thread_wait`.
`harnexus-crew check` reports template readiness under `t3`.

Set thinking levels in T3 Code; `--thinking` is refused.
Change the model for a re-review in T3 Code; `--model` is refused for re-reviews.
PR monitoring in T3 Code needs a pr-wake that supports T3 Code.
`name --pr` keeps the thread's title in T3 Code.
`cloud` works only in the Codex App.
`t3` is found on `PATH` or at `~/.t3/bin/t3`.
Use `HARNEXUS_T3_BIN` to specify another path.

## Troubleshooting

- `harnexus-crew --help`: Command options.
- `harnexus-crew check`: Validate configured prompt templates.
- `harnexus-crew environment`: Identify the current execution environment.
- `unsupported`: Update harnexus and restart the app.
