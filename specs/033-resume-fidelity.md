---
id: "033"
created: 2026-12-17
area: [auto, build, output]
amends: ["032"]
---

# Resume Fidelity

Spec 032 makes an unfinished build or fix a resumable failure: `auto` exits 1, keeps a resume
point and prints a resume command. Two gaps remain. A lifecycle can lose plan items it was asked to
deliver across a resume, and the printed resume command drops options that the failed run used.

This amends `specs/032-build-completion.md` section 3.3 on the resume command and on resuming
build and fix. Other clauses of spec 032 stand, including the removal diagnostic in section 3.2
for a single build or fix run.

## 1. Problem

### 1.1. Removed items vanish on resume

Spec 032 fails a build or fix whose queue empties because an open item was deleted rather than
resolved. `auto` records the phase and exits 1. On `ralph auto --resume`, though, the queue is
empty, so the phase is skipped with `skipped — no open items`. The lifecycle then continues to
review, and can finish with exit 0 without the removed work.

The same loss follows other failures. Suppose build stops at its iteration cap with three items
open, after deleting a fourth. The resumed build only sees the three open items, resolves them and
exits 0. The fourth item is lost without a diagnostic.

The removal check belongs to a single build or fix run. It does not survive into the resumed
attempt, so the lifecycle forgets what the phase was asked to deliver.

### 1.2. The resume command drops options

Every resume command prints `ralph auto --resume -g <goal>`, plus `--force` if the run used it.
The run might have been started with `--skip-push`, `--no-metrics`, `-m`, `-b`, `-e` or `-q`. The
pasted command then pushes, records metrics or uses a different model, backend, effort or output
mode. The operator gets a different run from the one that failed, with no warning.

## 2. Rule

**A resumed lifecycle delivers what the phase was first asked to deliver, and every resume
command it prints repeats the options of the invocation that printed it.**

- The original queue of build or fix is the items open, counted per title occurrence, when the
  lifecycle first entered that phase. A resume never shrinks it.
- `auto` does not leave phase 4 or phase 6 while an original-queue item is missing from the plan.
- A printed resume command reproduces the options of the invocation that printed it.

## 3. Behaviour

### 3.1. Original queue

The first time a lifecycle enters phase 4 (build) or phase 6 (fix), the items open at that point
form that phase's original queue. Items are identified by title, as in spec 032 section 3.1. A
`ralph auto` run without `--resume` or `--dry-run` discards every earlier original queue before
phase 1, even if it later fails before phase 4. A resume keeps the queues its lifecycle has
already formed. A phase with no queue yet forms one on its first entry that passes the artifact
check. The record keeps each original-queue item's full text: its title line and its field lines.
The record lasts across resumes, with metrics on or off. It does not depend on
`auto.json`.

Titles count per occurrence, as in the build removal check. For each original-queue title, the
plan must hold at least as many `- [ ]`, `- [x]` or `- [~]` items with that title as it held
when the queue formed. Each one short is a missing item. Items appended later do not join the
original queue, but appending them is still allowed.

### 3.2. Leaving phase 4 or 6

Before `auto` moves from build to review, or from fix to retro, it checks the original queue of
the phase it is leaving. The check runs whether the phase ran in this attempt or was skipped
because its queue was empty. On a resume, the check also runs when `auto` enters phase 4 or 6,
before it starts a child. If any original-queue item is missing:

- `auto` prints `Error:` with the phase name, the number of missing items and the full text of
  each missing item, as it stood when the queue formed, ready to paste back under `## Items`.
- It tells the operator to restore each item, or mark it `[~]` to drop it on purpose, and prints
  `Re-run:` followed by the resume command.
- The lifecycle row reads `failed — N items removed unresolved`. `.ralph/auto-state` keeps that
  phase, review or retro is `not reached`, and `auto` exits 1.

This check comes before the open-item check in spec 032 section 3.3. When items are also
open, the `Error:` output adds `N open items remain`. The lifecycle row stays
`failed — N items removed unresolved`.

Once no item is missing, an item restored as `- [ ]` is built by the resumed phase. An item
restored as `[x]` or `[~]` resolves it. The phase then proceeds as spec 032 describes. A resume
that still lacks a missing item fails the same way and starts no child.

A build or fix child that fails on its own removal check (spec 032 section 3.2) is still reported
as `failed — exit 1`. The next resume reaches this check whether or not the child runs again.

Standalone `ralph build` and `ralph fix` are unchanged. They know only their own run, as spec 032
describes.

### 3.3. Resume command

Every message that tells the operator to resume prints a command that repeats each option the
printing invocation was given, apart from the excluded ones listed below. An equivalent spelling
counts as repeating an option, for example `--model` for `-m`. This covers
`-m`/`--model`, `-b`/`--backend`, `-e`/`--effort`, `--skip-push`/`--push`,
`--no-metrics`/`--metrics`, `-q`/`--quiet`/`--verbose` and `--force`. Option values are
shell-quoted, as the goal already is. The command is the script path, `auto --resume -g <goal>`,
then the repeated options in the order the invocation gave them.

The command always contains `--resume` and `-g` with the goal. It leaves out `-y`/`--yes`, because
`auto` never prompts, and `--dry-run`, because a dry run executes no work. An option that was not
given is not added, even when config or a default supplied its value. A resumed run reads config
again, as a fresh run does.

The command still names the script by its absolute path, as spec 032 requires. A resumed run that
fails prints its own options. If the operator changes the model on resume and that run fails, the
next command carries the new model.

## 4. Documentation

- `README.md`, in the `auto` resume text: a resume keeps the phase's original queue; a removed item
  must be restored or marked `[~]`; the printed command repeats the run's options.
- CLI help for `auto --resume`: the same points, briefly.

## 5. Testing

Use mock backends and temporary repositories. Run each lifecycle test with metrics on and off.

### 5.1. Original queue

- Build deletes one open item and resolves the rest. `auto` fails phase 4. A `--resume` with the
  item still missing fails phase 4 again, starts no child, names the title and exits 1. Review is
  `not reached`, and `.ralph/auto-state` still names phase 4.
- Same start, with the item restored as `- [ ]` before resume: the resumed build runs and resolves
  it, and the lifecycle reaches review.
- Same start, with the item restored as `[~]` before resume: no build child runs, and the
  lifecycle reaches review.
- Build stops at its cap with items open after deleting another one. The resume starts no build
  child, fails phase 4 naming the deleted title and stating the open count, and exits 1.
- Count check: delete two items and assert that the count and both titles appear.
- An open item and a `[~]` item share a title, and build deletes the open one. The resume fails
  phase 4, naming that title.
- A seeded multi-line item that build deletes is printed whole.
- Fix: the same removal and restore cases at phase 6, with retro `not reached`.
- Appending a new item during build does not add it to the original queue. Changing an item's
  title counts as removing the original item.
- A fresh, non-resume `auto` starts a new original queue.
- A fresh run that fails at phase 3 and is then resumed forms phase 4's original queue from the
  new plan.

### 5.2. Resume command

- One run per option or option pair in section 3.3: fail a child and assert that the printed
  command contains that option and its value.
- A run started with `-y` and a value set only in config: the command contains neither.
- A value containing spaces or shell metacharacters round-trips: running the printed command
  passes the same value.
- A resumed run with a changed `-m` that fails again prints the new model.
- Every resume message carries the options: the child-failure and open-item `Re-run:` lines, the
  removal `Re-run:` line, the missing-artifact `Restore it, then run:` line at phases 4, 5 and 6,
  the phase 3 dirty-specs and detached-HEAD refusals, and the phase 5 refusal and failure.

Update the `test/auto.bats` cases that pin the spec 032 form, including 'the Re-run line quotes
the script path and ends with --force' and 'the Re-run line shell-quotes the goal so it parses
back to it'.

Run the full verification:

```bash
shellcheck ralph install.sh test/*.bats test/test_helper.bash && bats test/
```

## 6. Accepted risks

- The original queue is identified by title. A title edit during build counts as a removal and
  needs the operator to step in. Spec 032 accepted the same identity rule.
- Marking a removed item `[~]` lets the lifecycle go on without that work. This is the deliberate
  way to drop work, and `[~]` stays visible in the plan, which review reads. When the resumed
  phase starts no child, no completion count reports it.
- A repeated `-m` or `-b` keeps the model or backend that failed. The operator edits the command to
  change it. A silent change would be worse.

## 7. Out of scope

- The `child_exit` wording conflict between spec 032 sections 3.3 and 3.4.
- Rewording commits that changed exit behaviour without the breaking-change `!`.
- Removal checks for standalone `ralph build` or `ralph fix` across separate invocations.
- Plan, review and retro, which have no original queue.
- Storing options in `.ralph/auto-state` so that `--resume` alone restores them. The resume
  command carries them instead.
