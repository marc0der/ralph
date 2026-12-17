<p align="center">
  <img src="assets/ralph-loop-logo.png" alt="Ralph Loop mascot" width="600">
</p>

# ralph

**Hand your AI coding agent a spec, walk away, come back to finished, reviewed commits.**

Ralph runs [Claude Code](https://claude.ai/code), [Codex](https://openai.com/index/codex/), [Copilot CLI](https://github.com/features/copilot) or [pi](https://www.npmjs.com/package/@earendil-works/pi-coding-agent) in a loop, inside a sandbox. Each pass does one small job and leaves notes for the next. A plan becomes commits, and the commits get checked against the spec.

```bash
ralph plan -g specs/checkout-flow.md   # turn a spec into a task list
ralph build                            # work through it, one commit at a time
ralph review                           # check the result against the spec
```

## Quick start

```bash
git clone git@github.com:marc0der/ralph.git && cd ralph && ./install.sh

cd your-project
ralph sandbox                          # step into an isolated container
ralph init                             # create the plan and progress files
git add specs/my-feature.md && git commit -m 'docs(specs): add my feature'
ralph plan -g specs/my-feature.md
ralph build
```

Or let it run the whole thing for you: `ralph auto -g specs/my-feature.md`.

You'll need Docker (rootful) and the devcontainer CLI (`npm install -g @devcontainers/cli`) for the sandbox, plus the CLI of whichever agent you use. Ralph reads its config file with [mikefarah `yq` v4](https://github.com/mikefarah/yq), so install that on the host too; the sandbox already has it.

## How it works

```
  spec ──▶  plan  ──▶  build  ──▶  review  ──▶  build
             │           │           │            │
          writes     ticks off      adds        fixes
             │           │        findings        │
             ▼           ▼           ▼            ▼
      ═════════════ IMPLEMENTATION_PLAN.md ═════════════
```

An agent forgets everything between sessions, so ralph keeps its memory in three files:

- **`IMPLEMENTATION_PLAN.md`** is the to-do list. `plan` writes it, `build` ticks items off, and `review` adds whatever it finds.
- **`PROGRESS.md`** is the diary. Every pass writes down what it did, what it learned and what broke.
- **`.ralph/learnings.md`** is the short list of lessons worth keeping. `retro` writes it, and it survives from one goal to the next.

Each command stops by itself when there's nothing left to do. `build` stops once no open task remains, and exits 1 after `noop_patience` passes in a row that neither move a repository nor resolve a task, `plan` stops when a pass leaves the plan unchanged, and `review` and `retro` run exactly one pass.

The four phases have different jobs:

- **`plan`** reads your spec and the code, and writes small, self-contained tasks. It needs a goal: a spec file, a directory, or a sentence.
- **`build`** picks the next open task, implements it, runs the tests, commits and pushes. It sizes itself to the plan: one pass per open task, plus 20% headroom.
- **`review`** checks the cycle's work in one pass against the specs the plan cited, your project's written rules and a fixed catalogue of code-quality defects. It adds every finding as a new task, and only runs once every task has shipped.
- **`retro`** reads the cycle's `PROGRESS.md` in one pass and keeps the few lessons that will still save a future run an iteration in `.ralph/learnings.md`. It needs one dated progress entry.

A capable model writing the plan and a cheaper one following it works well, and with `claude` that is the default:

```bash
ralph plan -g specs/checkout-flow.md   # opus writes the plan
ralph build                            # sonnet follows the steps
```

*The name comes from the [Ralph Wiggum pattern](https://github.com/ghuntley/how-to-ralph-wiggum) and Ralph's cheerful "I'm helping!", which is an agent working through a list without needing its hand held.*

## Running unattended

`ralph auto` runs the whole cycle in one go: `archive`, `init`, `plan`, `build`, `review`, `fix` to fix what review found, and a final `retro` to keep what the cycle taught.

```bash
git add specs/checkout-flow.md && git commit -m 'docs(specs): add checkout flow'
ralph auto -g specs/checkout-flow.md
```

- **It skips a phase only when it has nothing to do.** That means a build with no open tasks, a review with no shipped task, a fix after a clean review, or a retro with no dated progress entry.
- **It stops on unfinished work.** A build or fix that stops with open tasks fails, and `auto` stops at that phase. Review never runs over unfinished build work.
- **It only runs in a container.** Outside one it refuses to start. Pass `--force` if your runner is already isolated.
- **It tells you what happened.** At the end you get a `Lifecycle summary`, one row per phase: ran, skipped and why, failed, or not reached.
- **It can pick up where it stopped.** After a failure or `Ctrl-C`, fix the problem and run the command `auto` prints, such as `ralph auto --resume -g specs/checkout-flow.md`. It never re-runs `archive` or `init`, and never rebuilds shipped items. Resume keeps the original queue of build and fix, so a removed item must be restored under `## Items`, or marked `[~]` to drop it on purpose. The printed command repeats the options of the run that failed, such as `-m`, `--skip-push` and `--force`.

`--dry-run` shows the seven commands it would run, without running any. Every phase gets your `-m`, `-b`, `-e`, `--skip-push`, `--push`, `--no-metrics`, `--metrics`, `-q` and `--verbose` flags, which beat every section of the config file. Only `-n` is refused, because each phase sizes itself.

## Day to day

### Starting a new goal

Finish the old cycle with `ralph review` first, because the plan is the only record of which specs it covered. Then run `ralph retro` to keep what the cycle taught, because `archive` moves the progress log it reads. Then clear the way:

```bash
ralph retro                    # distil the cycle's progress into .ralph/learnings.md
ralph archive                  # keep the old plan and progress under .ralph/
ralph init                     # fresh plan and progress files
ralph plan -g "New goal"
```

Use `ralph clean` instead of `archive` if you don't need the history. `plan` enforces this step: it refuses to run over a built cycle that was not archived or cleaned.

### Preparing the config for a goal

One set of phase defaults rarely fits every goal. The `ralph-config` skill assesses an upcoming goal and proposes a `model` and `effort` for each of the five phases. Give it goal text, one or more spec paths, or a goal already clear from the conversation. It reads the specs, the project's instructions, the code and tests, and your current config, and asks only what they cannot answer. It tunes phases that resolve to the `claude` or `pi` backend. It stops when a phase resolves to `codex` or `copilot`, and never changes a phase's backend or a pi provider.

Nothing runs it automatically. It shows its complexity assessment, the evidence and a before and after table for every phase, and waits for your approval. Silence, rejection or a no-change result writes nothing. By default it leans effort left: a stronger model for plan and review, a cheaper one for build, a stronger one for fix than for build, and an economical retro. Each exception needs a reason specific to the goal.

An approved change touches only `model` and `effort` under `plan`, `build`, `review`, `fix` and `retro` in `./ralph.yaml`. Every comment, unrelated key and the central config stay as they were. The skill validates the proposed file and writes it all or nothing.

```text
/ralph-config specs/checkout-flow.md        # Claude Code
/skill:ralph-config specs/checkout-flow.md  # pi
```

Then start the run as a separate step:

```bash
ralph auto -g specs/checkout-flow.md
```

`-m` or `-e` on `ralph auto` replaces the per-phase values for every phase, which defeats the allocation. Leave both off to use what the skill wrote.

### Keeping learnings

`ralph retro` reads `PROGRESS.md` and rewrites `.ralph/learnings.md`, the only file it may touch. Plan, build and review read that file as advice, and the project's `AGENTS.md` or `CLAUDE.md` wins wherever they disagree. A learning earns a place only when it saves an iteration, no prose in the repository states it, and it stays true for the next goal.

The file is one list of at most 10 one-line bullets, ranked by importance with the most important first. When more than 10 learnings remain, the retro removes the least important learning, never the oldest. Ralph checks the format after the pass. A pass that commits, edits any other file or breaks the format fails, and the old file comes back. The check skips a file that git ignores, unless it is one of Ralph's artifacts. An untracked file can change in place, so a growing log does not fail the pass.

- **The undo file.** A successful pass keeps the old file as `.ralph/learnings.prev.md`. A second retro overwrites it.

`archive`, `clean` and `init` leave both files alone, and neither is committed.

### Choosing an agent and model

```bash
ralph build -b codex           # use Codex
ralph build -b copilot -n 10   # use Copilot, at most 10 passes
ralph build -m haiku           # use a different model
```

| Backend   | Default model               |
|-----------|-----------------------------|
| `claude`  | opus or sonnet, by phase    |
| `codex`   | `gpt-5.2-codex`             |
| `copilot` | `claude-sonnet-4.6`         |
| `pi`      | `anthropic/claude-opus-4-8` |

### Watching a run

A run shows the agent work as it happens: one line per tool call and per message. Add `-q` for one line per pass. (Codex and Copilot show only the path to the raw output.) Each pass opens with an iteration card, a divider naming the backend, model, effort and times above a line saying what the pass works on, and closes with a footer of its wall time and metric figures. Colour shows only on a terminal, and setting `NO_COLOR` turns it off.

Every run also keeps a record under `.ralph/logs/`: how long each pass took, what it cost, and what it committed. Run `ralph metrics` to see the latest run as a table. `auto` keeps one run for the whole lifecycle, and `ralph metrics` shows it phase by phase. In `build` and `fix`, a pass that resolves an open item is not a noop, because the noop flag counts item resolution as well as repository movement. Commit counts stay literal: a pass that only ticks an item records zero commits. Cost and token counts are recorded for the `claude` backend only.

### When something goes wrong

Just run the command again. All a pass needs is the plan and the progress log, so the next `build` carries on from wherever the last one stopped. If a push is rejected, Ralph names the repository whose push git rejected. Pull and resolve the conflict there yourself, then re-run.

## Sandbox and safety

Agents run headless, so they can't stop and ask before running a command. Ralph turns on each agent's "don't ask" mode (`--dangerously-skip-permissions`, `--yolo` and friends; pi needs none). That's only safe somewhere the agent can't do damage, which is what the sandbox is for.

```bash
ralph sandbox              # start or reuse this project's container
ralph sandbox --rebuild    # rebuild the image, e.g. after updating ralph
ralph sandbox clean        # remove the container
```

Each project gets its own container, with every supported agent, Node.js, Bun, uv, SDKMAN and the Docker CLI pre-installed. Your agent logins, git and GitHub config, SSH agent and API keys come with you. [docs/sandbox.md](docs/sandbox.md) lists exactly what is mounted and forwarded.

Outside a container, ralph warns you and asks `Continue anyway? [y/N]` before it starts. Pass `-y` to skip the question. Scripts and CI, which have no terminal, go ahead without it.

## Customising

**Your project's rules.** Ralph reads your `CLAUDE.md` or `AGENTS.md` on every pass, but never writes to it. Put your build and test commands, conventions and gotchas there. If it points to a directory of written rules, every phase follows those rules and review reports code that breaks them.

**The prompts.** `ralph init --prompts` copies the prompts into your project as `PROMPT_plan.md`, `PROMPT_build.md`, `PROMPT_review.md` and `PROMPT_retro.md`, where they override the installed ones. A local copy doesn't update when ralph does, so refresh it after an upgrade.

**The config file.** A YAML file sets the backend, model, effort, iteration count and loop tuning for each phase. Ralph reads `./ralph.yaml` when it exists and ignores the central copy, otherwise `~/.config/ralph/config.yaml`, which `install.sh` writes on every install, otherwise nothing, and then it uses the built-in defaults. The winning file is read whole: a key it leaves out takes the built-in default, never the central copy's value. A CLI flag beats the file. `ralph init --config` copies the central copy into your project as `ralph.yaml`, which `ralph init` gitignores.

The file holds up to six sections: `defaults`, `plan`, `build`, `fix`, `review` and `retro`. Each phase section inherits from `defaults` key by key, but when it sets a different `backend` it inherits no `model`, `effort` or `extra_args`. `fix` configures `ralph fix`, the build that `auto` runs as phase 6, before `retro`, and does not inherit from `build`. Ralph validates the whole file before every run, so a typo in one section fails every phase.

| Key             | Type                                    | Phases           | Default                                   | Flag |
|-----------------|-----------------------------------------|------------------|-------------------------------------------|------|
| `backend`       | `claude`, `codex`, `copilot` or `pi`    | all              | `claude`                                  | `-b` |
| `model`         | non-empty string                        | all              | claude: phase default; else the backend's | `-m` |
| `effort`        | a level the backend lists               | all              | claude: phase default; else none          | `-e` |
| `extra_args`    | list of strings                         | all              | `[]`                                      | none |
| `metrics`       | boolean                                 | all              | `true`                                    | `--no-metrics` / `--metrics` |
| `quiet`         | boolean                                 | all              | `false`                                   | `-q` / `--verbose` |
| `iterations`    | positive integer                        | plan, build, fix | plan: 3; else self-sizing                 | `-n` |
| `headroom_pct`  | non-negative integer                    | build, fix       | `20`                                      | none |
| `noop_patience` | positive integer                        | build, fix       | `2`                                       | none |
| `skip_push`     | boolean                                 | build, fix       | `false`                                   | `--skip-push` / `--push` |

With the `claude` backend, a phase that gets no `model` or `effort` from a flag or the file takes these defaults. A flag, a section key or a `defaults` key beats them. The other backends keep their default model and pass no effort flag.

| Phase    | Model    | Effort   |
|----------|----------|----------|
| `plan`   | `opus`   | `xhigh`  |
| `build`  | `sonnet` | `xhigh`  |
| `review` | `opus`   | `max`    |
| `fix`    | `opus`   | `high`   |
| `retro`  | `sonnet` | `high`   |

`skip_push` governs every repository the cycle moved, and the workspace. `defaults` takes only the keys whose phases read "all". `iterations` turns self-sizing off, so a section that sets it can't also set `headroom_pct` or `noop_patience`. `iterations` is a maximum and keeps the stop on an empty queue. `noop_patience` counts consecutive iterations without repository movement or item resolution. Every run prints a run card to stderr naming the file, the section and the values it used.

**The ralph-config skill.** Plain `ralph init` seeds the `ralph-config` skill, which [prepares the config for a goal](#preparing-the-config-for-a-goal). Init picks the destinations from the agent directories already at the workspace root:

| Existing directories | Skill destinations |
|----------------------|--------------------|
| `.claude/` only      | `.claude/skills/ralph-config/SKILL.md` |
| `.pi/` only          | `.pi/skills/ralph-config/SKILL.md` |
| Both                 | Both of the above |
| Neither              | `.agents/skills/ralph-config/SKILL.md` |

Init creates the missing folders below a destination, never `.claude/` or `.pi/` itself. It gitignores only the three `ralph-config/` skill folders, not the agent directories or your other skills. A copy that already exists stays as it is, local edits included, and init still seeds a missing peer. If an `.agents/skills/ralph-config/` copy remains once `.claude/` or `.pi/` exists, init leaves it alone and warns that an agent may discover the skill twice. To refresh a copy after an upgrade, remove it and rerun `ralph init`. Whether the agent finds the skill depends on the agent: if it doesn't look in `.agents/skills/`, tell it to read `.agents/skills/ralph-config/SKILL.md`.

**Commit style.** The build prompt asks for small [Conventional Commits](https://www.conventionalcommits.org/), with only the relevant files staged. The planner edits specs but commits nothing. When the plan run ends, Ralph commits the planner's spec changes as one `docs(specs)` commit per repository. The plan file, progress log and `.ralph/` are never committed. Edit `PROMPT_build.md` to change this.

**Further reading:**
- [docs/plan-format.md](docs/plan-format.md): what a plan item looks like and the rules it follows
- [docs/meta-repositories.md](docs/meta-repositories.md): using ralph in a workspace that clones several services

## Reference

### Commands

| Command             | What it does |
|---------------------|--------------|
| `plan`              | Turn a goal into `IMPLEMENTATION_PLAN.md`. Requires `-g`. At most 3 passes |
| `build`             | Implement, test, commit and push the next open item (default: open items plus 20% headroom). Stops once no open item remains; any other stop exits 1 |
| `fix`               | Run `build` with the `fix` section of the config file. `auto` runs it as phase 6 |
| `review`            | Review the cycle's work against its specs, rules and catalogue, and add findings as new items. One pass |
| `retro`             | Distil the cycle's `PROGRESS.md` into `.ralph/learnings.md`. One pass |
| `auto`              | Run the whole lifecycle unattended: archive, init, plan, build, review, fix, retro. Requires `-g`; refuses to run outside a container |
| `sandbox`           | Enter this project's devcontainer. `--rebuild` rebuilds the image |
| `sandbox clean`     | Remove this project's devcontainer |
| `init`              | Create `IMPLEMENTATION_PLAN.md`, `PROGRESS.md` and `specs/`, and seed the `ralph-config` skill. `--prompts` also copies the prompts, `--config` copies the config file to `ralph.yaml` |
| `archive`           | Move the plan and progress log to `.ralph/<timestamp>/` |
| `clean`             | Delete the plan and progress log |
| `metrics`           | Summarise the latest run under `.ralph/logs/`, or a given run, phase folder or `metrics.jsonl` |
| `version`           | Print the version |

### Options (plan, build, fix, review, retro and auto)

| Flag                 | Description |
|----------------------|-------------|
| `-g`, `--goal`       | The spec, directory or sentence to plan from. `plan` and `auto` only, and required there |
| `-n`, `--iterations` | Maximum passes. In `build` and `fix` it disables the no-progress exit, never the stop on an empty queue. A `build` or `fix` that stops with open items exits 1. `review`, `retro` and `auto` refuse it |
| `-m`, `--model`      | Model to use (default depends on the backend and phase) |
| `-b`, `--backend`    | `claude`, `codex`, `copilot` or `pi` (default: `claude`) |
| `-e`, `--effort`     | Effort level, one the backend lists (default: the phase's for `claude`, else the backend's own) |
| `--skip-push`        | Skip the push of every repository the cycle moved, and the workspace, after each build pass. Plan, review and retro never push |
| `--push`             | Push every repository the cycle moved, and the workspace, after each build pass, overriding `skip_push: true` |
| `--dry-run`          | Show what would run, without running it |
| `--no-metrics`       | Don't record metrics under `.ralph/logs/` |
| `--metrics`          | Record metrics, overriding `metrics: false` |
| `-q`, `--quiet`      | Don't stream the agent's activity live |
| `--verbose`          | Stream the agent's activity live, overriding `quiet: true` |
| `-y`, `--yes`        | Skip the `Continue anyway? [y/N]` prompt outside a sandbox |
| `--resume`           | `auto` only: continue from the phase that failed |
| `--force`            | `auto` only: run outside a container |
| `-h`, `--help`       | Show help |

### Files

| File                     | Purpose |
|--------------------------|---------|
| `IMPLEMENTATION_PLAN.md` | The task list shared between passes |
| `PROGRESS.md`            | Append-only log of what each pass did, learned and broke |
| `specs/`                 | Your specifications: what to build |
| `CLAUDE.md`, `AGENTS.md` | Your project's rules for the agent. You own these |
| `PROMPT_*.md`            | Optional project-local prompts |
| `ralph.yaml`             | Optional project-local config file. Gitignored by `ralph init` |
| `.claude/skills/ralph-config/`, `.pi/skills/ralph-config/`, `.agents/skills/ralph-config/` | Persistent local copies of the `ralph-config` skill, seeded by `ralph init` and gitignored. Not cycle output: `clean` and `archive` leave them |
| `config.yaml`            | The central config file under `~/.config/ralph/`, written by `install.sh` |
| `.ralph/`                | Archives, run logs in `logs/`, `auto` state, and `learnings.md` with its undo file `learnings.prev.md`. Gitignored by `ralph init` |

### Environment

| Variable           | Default           | Description |
|--------------------|-------------------|-------------|
| `RALPH_BIN_DIR`    | `~/.local/bin`    | Where `install.sh` puts the CLI |
| `RALPH_CONFIG_DIR` | `~/.config/ralph` | Where prompts, templates, `config.yaml`, the `ralph-config` skill and container config live |

## Troubleshooting

**`ralph: command not found` after installing.** Add `~/.local/bin` to your `PATH`.

**Ralph can't find the agent's CLI.** Install the one you're using: [Claude Code](https://docs.anthropic.com/en/docs/claude-code), `npm install -g @openai/codex`, `npm install -g @github/copilot` or `npm install -g @earendil-works/pi-coding-agent`.

**The sandbox is broken or out of date.** Run `ralph sandbox clean`, then `ralph sandbox`. After updating ralph, use `ralph sandbox --rebuild`.

**`sandbox` fails with `invalid mount config ... operation not supported`.** Your SSH agent socket can't be shared with Docker, which is common with Colima on macOS. Run `SSH_AUTH_SOCK="" ralph sandbox`. [docs/sandbox.md](docs/sandbox.md#ssh-agent-socket-cannot-be-mounted) explains why.

**`build` never stops early.** Your tests probably create git repositories inside the project, which looks like progress on every pass. Create them under `$TMPDIR` instead.

**Problems in a meta repository.** See [docs/meta-repositories.md](docs/meta-repositories.md#troubleshooting).

## Development

```bash
nix-shell                      # provides bats and shellcheck
bats test/
shellcheck ralph install.sh
shellcheck test/*.bats test/test_helper.bash
```
