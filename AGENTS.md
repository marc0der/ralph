# AGENTS.md

The runbook for agents working in this repository: what it holds, how to verify a change, and
where the rules live. It does not describe how the code works — read the code, `specs/` and the
prompts for that.

## What this is

Ralph is an autonomous coding-agent loop runner: a single Bash script, `bin/ralph`, that runs
plan, build, review, fix and retro passes through a backend CLI (Claude Code, Codex, Copilot or pi)
inside a devcontainer. The repository layout is the install layout: an install is a copy of `bin/`
and `share/` under one prefix.

## Map

| Path | Holds |
|------|-------|
| `bin/ralph` | The whole CLI |
| `share/ralph/prompts/` | The prompt for each pass: `plan.md`, `build.md`, `review.md`, `retro.md` |
| `share/ralph/templates/` | `IMPLEMENTATION_PLAN.md`, `PROGRESS.md` and `config.yaml` templates |
| `share/ralph/container/` | The devcontainer `Dockerfile` and `devcontainer.json` |
| `test/` | The BATS suite; shared helpers and mock backends in `test/test_helper.bash` |
| `specs/` | Numbered specs, in the order they were decided |
| `docs/` | User docs, with decision records in `docs/adr/` |
| `rules/` | The project rules |

## Verify

The full verification command, the same checks CI runs:

```bash
shellcheck bin/ralph test/*.bats test/test_helper.bash && bats test/
```

While you iterate:

```bash
bats test/review.bats                              # one file
bats test/review.bats -f "review fails with no shipped items"   # one test
```

The sandbox has `bats`, `shellcheck` and mikefarah `yq` v4. Tests that need `yq` skip when it is
missing, so a green run without it proves less than it shows.

## Install layout

The repository layout is the install layout: an install is a copy of `bin/` and `share/` under
one prefix. `bin/ralph` finds its shipped files in `RALPH_SHARE_DIR` when set, else in
`../share/ralph` beside the script it resolves through every symlink (`specs/031-install-layout.md`
§3.2).

No dev install exists. The suite runs `bin/ralph` from the checkout, but a cycle on this
repository runs an installed release, never the files it edits.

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
