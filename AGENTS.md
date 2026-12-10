# AGENTS.md

The runbook for agents working in this repository: what it holds, how to verify a change, and
where the rules live. It does not describe how the code works — read the code, `specs/` and the
prompts for that.

## What this is

Ralph is an autonomous coding-agent loop runner: a single Bash script, `ralph`, that runs plan,
build, review, fix and retro passes through a backend CLI (Claude Code, Codex, Copilot or pi)
inside a devcontainer. `install.sh` installs the script with its prompts, templates and container
config.

## Map

| Path | Holds |
|------|-------|
| `ralph` | The whole CLI |
| `install.sh` | Copies the script, prompts, templates and container config into place |
| `prompts/` | The prompt for each model call: `plan.md`, `branch.md`, `build.md`, `review.md`, `retro.md` |
| `templates/` | `IMPLEMENTATION_PLAN.md`, `PROGRESS.md` and `config.yaml` templates |
| `container/` | The devcontainer `Dockerfile` and `devcontainer.json` |
| `test/` | The BATS suite; shared helpers and mock backends in `test/test_helper.bash` |
| `specs/` | Numbered specs, in the order they were decided |
| `docs/` | User docs, with decision records in `docs/adr/` |
| `rules/` | The project rules |

## Verify

The full verification command, the same checks CI runs:

```bash
shellcheck ralph install.sh test/*.bats test/test_helper.bash && bats --jobs "$(getconf _NPROCESSORS_ONLN)" test/
```

While you iterate:

```bash
bats test/review.bats                              # one file
bats test/review.bats -f "review fails with no shipped items"   # one test
```

`bats --jobs` needs GNU `parallel`; without it, bats runs no tests and fails. The sandbox has
`bats`, `shellcheck` and mikefarah `yq` v4. Tests that need `yq` skip when it is missing, so a
green run without it proves less than it shows.

## Branch

Commit on the current branch. On a detached `HEAD`, check out `main` first.

## Rules

The rules directory is `rules/`. Read every file there before you change anything:

- `rules/shell.md` — the script: one file, failure handling, Linux and macOS portability
- `rules/testing.md` — keeping the BATS suite green on both Linux and macOS
- `rules/specs.md` — naming and relating specs
- `rules/commits.md` — commit messages and staging
- `rules/coupling.md` — files that must change together

Each rule states one checkable requirement and why it exists. Cite a rule as
`rules/<file>.md, RULE-NNN`. A rule carries no severity: a finding's severity comes from the
consequence of the breach.
