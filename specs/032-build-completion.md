---
id: "032"
created: 2026-12-16
area: [build, auto, config, output]
amends: ["011", "012", "013", "019", "021", "023"]
related: ["010", "031"]
---

# Build Completion Before Review

Build currently treats two iterations without repository movement as a stall, even when both
complete plan items. An unfinished build exits 0, so `auto` skips review and uses `fix` to finish
original work. That work never returns to review. This spec makes plan-item resolution count as
progress and makes an unfinished build a resumable failure, not permission to bypass review.

This amends `specs/011-nested-git-repos.md` sections 1, 3, 4 and 8 on build progress and noops;
`specs/012-auto-lifecycle.md` sections 1–3, 5–6 and 11 on unfinished builds, fallback builds and
success; `specs/013-meta-repo-hardening.md` section 9 on builds that exit 0 after two noops;
`specs/019-phase-config.md` sections 4 and 13 on iteration limits and patience;
`specs/021-retro-phase.md` section 7 on the re-run command; and `specs/023-run-logs-and-metrics.md`
section 3 on the build/fix noop verdict. Other clauses stand. The seven phases introduced by spec
021 and the single review round remain unchanged. The goal-config skill added by spec 031 remains an
independent preparation step; its model and effort recommendations do not change this completion
contract.

## 1. Problem

### 1.1. Evidence from reveng

The retained run is
`.ralph/logs/feat-005-workspace-manifest-20261215-161100-582431/` in the reveng workspace.
Its `auto.json`, phase `metrics.jsonl` files and raw backend streams show:

| Phase / iteration | Work completed | Commits | Recorded noop |
|-------------------|----------------|---------|---------------|
| build 1–25 | 25 plan items | 41 total | false |
| build 26 | Smoke-run init, then the doctor on its proposal | 0 | true |
| build 27 | Smoke-run the doctor in RPC mode | 0 | true |
| fix 1 | Update README | 1 | false |
| fix 2 | Update AGENTS.md | 1 | false |
| fix 3 | Run the full verification | 0 | true |
| fix 4 | Report no open items | 0 | true |

Build iterations 26 and 27 each recorded `plan_items_completed: 1`. Their result messages explain
that the smoke runs passed without code changes and that the checkbox and progress log were
updated. These are successful verification tasks, not stalled implementation attempts.

The first build iteration's retained tool output includes the configuration used by the run:
`build.headroom_pct: 30`, with no fixed build iteration count. Thirty open items gave a cap of
39 iterations. Build ended after iteration 27, following two consecutive repository noops;
it did not exhaust its iteration allowance. All 27 build metrics records report backend
`result_status: success`.

`auto.json` records build exit 0, review `skipped — 3 open items remain`, fix exit 0 and retro
exit 0. Fix completed those three original items, not review findings. There is no review phase
execution in that lifecycle. The final `Completed 1 iterations.` belongs to retro; it says
nothing about build completion.

### 1.2. Causal chain

1. Build measures progress only by repository membership and HEAD movement.
2. Verification-only items update local, uncommitted plan artifacts and therefore look idle.
3. Two such iterations exhaust `noop_patience`, although the queue is advancing.
4. Both a patience stop and an exhausted iteration cap currently exit 0 with open work.
5. `auto` interprets child exit 0 as success and skips review because open items remain.
6. Fix accepts those original items. The fixed sequence never returns to review.
7. Reaching the end reports success and removes resume state, even if fix also leaves work open.

Review's precondition is correct: it must not audit an unsettled queue. Increasing headroom or
changing models does not fix commitless progress being misclassified. A fixed iteration count
can avoid the patience exit, but still hides unfinished work when that count is exhausted.

### 1.3. Isolated reproduction

Use a phase-aware mock backend. In build and fix it ticks one real open item, appends a dated
progress entry, returns success and makes no commit. In review it files nothing. In retro it changes
nothing. Start with five open items and default patience 2.

- `ralph build --skip-push` currently runs twice, exits 0, and leaves three items open. Both
  iterations record one completion and `git.noop: true`.
- Resume `auto` at phase 4 over the same initial five-item queue. Build completes two items;
  review skips with three open; fix completes two more. The lifecycle exits 0 with one item
  open and removes `.ralph/auto-state`.

Both cases were reproduced against the repository script using temporary repositories and mock
backends, without a model call. The installed script matched the repository script during the
investigation. Existing tests explicitly expect exit 0 after a stall and after skipping review
with open items; the bug is protected behaviour, not an uncovered backend failure.

## 2. Rule

**A build succeeds when its open queue is resolved, not merely when its backend exits cleanly.**

- Resolving an existing open item is progress even when no repository moves.
- No open items means stop immediately, including under explicit iteration limits.
- Reaching an iteration or no-progress limit with open items means exit 1.
- An unfinished build stops `auto` at that phase and preserves a resume point.
- Fix follows a successful review; it is not a second chance to finish an unaudited first build.

Resolution means an existing `- [ ]` item becomes `- [x]` or `- [~]`. A `[~]` item remains visibly
blocked or superseded, not shipped. This spec does not change the existing rule that `[~]` items
do not block review. No automatic extra attempts or unbounded loops are added.

## 3. Behaviour

### 3.1. Build and fix progress

`ralph build` and `ralph fix` use the same progress contract. An iteration makes progress when:

- any repository moves, appears or disappears under the existing repository-discovery rules; or
- at least one item that was open before the iteration becomes shipped or explicitly
  blocked/superseded afterward.

An item is identified by its title line with the marker removed. An iteration resolves an item
when a title that was open before it is present afterward as `[x]` or `[~]`. Edits to an item's
other lines keep its identity; a changed title counts as a deletion plus an append.

A progressing iteration resets consecutive no-progress patience. This remains true when new open
items are appended during the same iteration and the total open count therefore stays the same
or grows. A mere decrease caused by deleting an open item is not resolution.

Appending progress-log prose, editing an item's text, adding open items, appending an already
shipped item, or making unrelated uncommitted edits does not alone count as progress. This is not
a general dirty-worktree detector. Existing plan immutability and blocker-recording rules remain
in force; recognizing a terminal marker does not prove that the underlying work was done.

The contract applies with metrics enabled or disabled and to all backends. Backend narration,
result text and token usage are not evidence of queue completion.

### 3.2. Completion, limits and exit status

After each successful iteration, including its required push, build/fix checks the current queue.
When no open item remains, it stops without another backend invocation. Completion takes priority
when the last open item resolves on the final allowed iteration or the patience boundary.

CLI `-n` and a section's `iterations` are maximum counts, not exact counts. They continue to
disable the no-progress patience exit, but never disable the empty-queue completion stop.
Self-sizing still uses the starting open count and configured headroom. New items do not extend
the original cap.

| Outcome | Exit | Required diagnostic |
|---------|------|---------------------|
| No open items, and every item open at the start of the run is now `[x]` or `[~]` | 0 | Queue resolved; completed iteration count; remaining `[~]` count |
| No open items, but an item open at the start of the run was removed unresolved | 1 | `Error:`; phase name; count of removed items |
| Cap reached with open items | 1 | `Error:`; phase name; open count; iteration limit reached |
| Patience exhausted with open items | 1 | `Error:`; phase name; open count; consecutive no-progress limit reached |
| Required plan artifacts disappear | 1 | `Error:` naming the missing artifact; never claim an empty queue |
| Backend, parsing or push failure | Existing non-zero behavior | Existing failure diagnostic takes precedence |
| Interrupt | 130 | Existing interrupt behavior |

The completion diagnostic must not call `[~]` items shipped. A run can resolve its open queue
with explicitly blocked items still recorded; report that distinction.

The existing hard precondition rejecting standalone build/fix with no open items at entry remains.
The runner still relies on the builder to run and report project verification; it does not
independently infer test success from checkbox changes.
Plan, review and retro keep their own convergence and exit contracts. Dry runs remain previews:
they execute no work and do not fail merely because the preview leaves the queue open.

All normal build/fix stops name the stop reason and remaining open count. `Completed N iterations.`
may remain as an iteration count, but it must not be the only outcome message. Incomplete runs
retain their plan, progress log and available stream/iteration metrics, and name available
metrics just as completed runs do. Failure must not hide the evidence from the last iteration.

### 3.3. Auto sequencing and resume

If phase 4 build stops incomplete, `auto` exits 1, records phase 4 in `.ralph/auto-state`, and
reports build failed. Review, fix and retro are `not reached`. It neither skips forward to fix nor
removes the state file. The build child's `Error:` line names the remaining count and stop reason;
`auto`'s row stays `failed — exit <n>`. If a build or fix child exits 0 while open items remain,
`auto` reports that phase as `failed — N open items remain`, records that phase with the child's
real exit as `child_exit`, and exits 1.

After operator repair or a configuration change, `ralph auto --resume -g <goal>` resumes build
against the retained queue, without archiving or initializing. Already resolved items are not
rebuilt. Once the queue is resolved, the same lifecycle proceeds to review, then fix only if
review filed open findings, then retro.

A clean review still skips fix and succeeds. An empty plan with no shipped or open items still
legitimately skips build/review/fix. At phase 5 the open-item check comes first: any `- [ ]` item
fails phase 5 as described below, whatever the shipped count, so `skipped — no shipped items` occurs
only with no open item.

If phase 6 fix stops incomplete, `auto` exits 1 and records phase 6; retro is `not reached`.
Resuming that failure continues fix, then retro, without rerunning an already successful review. A
successful fix is still not followed by a second review: this spec guarantees the original build
reaches review, not a review/fix fixed point. With a shipped item, no open item and no
`.ralph/cycle-base`, phase 5 fails instead of skipping: `auto` names the file, records phase 5 and
exits 1.

Auto rechecks required artifacts and queue state before crossing from build to review or finishing
fix. A nominally successful child must not authorize skipping over unfinished work. A resume at
phase 5 with open items launches nothing, keeps `phase=5`, reports `5 review refused — N open items
remain` and exits 1. Its message says the items are findings or un-ticks left by the failed review
pass. It tells the operator to remove them or restore the plan, then resume, which runs review once.
It never recommends `ralph build` and never falls through to fix. Before phases 4, 5 and 6, a
missing `IMPLEMENTATION_PLAN.md` or `PROGRESS.md` fails the lifecycle at that phase: `auto` names
the file, records the phase in `.ralph/auto-state` and exits 1. `skipped — no plan artifacts` is no
longer a skip reason. The `test/auto.bats` case 'phase 6 is skipped with no plan artifacts when
PROGRESS.md vanishes mid-run' changes to expect phase 4 failed.

The existing child-failure state format and lifecycle exit codes remain. Every message that tells
the operator to resume (the child-failure `Re-run:` line, the phase 3 refusals and the phase 5
failure) prints a runnable command: `ralph auto --resume -g` followed by the run's goal,
shell-quoted, plus `--force` when the run used it. The command names the script by the absolute
path `auto` runs its phases with, as the existing `Re-run:` line does, so it runs whether or not
`ralph` is on `PATH`. A fresh non-resume run retains its existing archive/init semantics.

### 3.4. Metrics and lifecycle reports

For new build/fix iteration records, `git.noop` reflects the combined progress contract in
section 3.1, as the existing caller-supplied verdict does for non-committing phases. A completed
verification item therefore records `git.noop: false`, `git.commits: 0` and the real
`plan_items_completed` delta. Repository counts remain actual git activity; never fabricate a
commit to make them agree with a progress verdict. Resolving an item as `[~]` is progress but
must not inflate `plan_items_completed`.

Historical metrics are not rewritten. No metrics schema change or new config key is required.
`ralph metrics` may therefore show fewer noop iterations for new verification-only runs.

`auto.json` and the terminal lifecycle summary agree on failed and unreached phases. Incomplete
build/fix records exit 1, not `ran` with exit 0. Available iteration metrics remain readable for
a failed phase. Resume keeps the existing run directory and appends the resumed attempt's records
under the existing run-store rules. Metrics-disabled runs behave identically, using the existing
resume state rather than depending on `auto.json`.

## 4. Documentation

Implementation updates:

- `README.md`: build progress, bounded completion, non-zero incomplete exits, `-n` as a maximum,
  and auto stopping/resuming instead of skipping review with unfinished work.
- CLI help: distinguish disabling patience from disabling completion, and state incomplete exits.
- Config documentation and `templates/config.yaml` comments where applicable: `noop_patience`
  means no repository movement and no item resolution; `iterations` is a maximum.
- `docs/plan-format.md`: verification-only completion and the distinction between open, shipped
  and blocked markers, without changing the entry schema.
- `README.md`, in the paragraph on `ralph metrics` and `.ralph/logs/`: explain that the build/fix noop flag includes item resolution while
  commit counts remain literal.

No prompt instruction to create empty commits is allowed as a workaround. Verification-only
items remain valid. Existing build/review marker contracts stay aligned; no plan schema change
is needed. Earlier specs remain historical records and are not edited.

## 5. Testing

Use mock backends and temporary repositories. Do not require a real model or the reveng checkout.

### 5.1. Progress and completion

- Five verification-only items all complete without triggering patience 2. Assert invocation
  count 5, exit 0, no open items, no extra empty-queue call and zero commits.
- A verification-only completion between idle iterations resets patience.
- An open-to-`[~]` transition counts as progress, remains reported as blocked, and does not
  increment the shipped-item metric.
- Resolve one item and append another in one iteration. Unchanged queue size does not conceal
  progress; the original cap still applies.
- Progress-log-only edits, added open items, appended pre-ticked items, item deletion and unrelated
  dirty files do not postpone the no-progress limit.
- Repository-only progress still postpones patience, including nested-only commits, repository
  appearance/disappearance and commitless-repository transitions covered by existing tests.
- Entry-format examples are excluded; legacy plans without `## Items` still work.

### 5.2. Limits, errors and configuration

- A genuine stall exits 1 with the remaining count and patience reason.
- A progressing build that exhausts its cap with open work exits 1 with the cap reason.
- `-n` and configured `iterations` stop early on an empty queue but do not enable patience;
  reaching either explicit cap with open items exits 1.
- Resolving the last open item at the cap or patience boundary exits 0.
- Missing plan/progress artifacts do not become successful empty queues.
- Backend and push failures retain their diagnostics even if the last checkbox was ticked.
- Exercise build and fix, metrics on/off, config patience/headroom and dry runs. Check metrics
  and stop diagnostics on incomplete as well as successful runs.

### 5.3. Lifecycle and resume

- Reproduce section 1.3 as a passing lifecycle: all five commitless tasks complete, review runs
  once, a clean review skips fix, and retro runs.
- A genuinely stalled or capped phase 4 exits 1; review/fix/retro are unreached; resume state
  names phase 4. After repair, resume completes only remaining work and reaches review.
- A capped/stalled phase 6 records phase 6, leaves retro unreached, and resumes fix without
  repeating review or rebuilding shipped work.
- Resume at phase 5 with open items fails without launching fix.
- A completed build whose cycle base vanished fails phase 5 and keeps resume state.
- Empty-plan and clean-review skips remain successful. Incomplete runs retain resume state;
  successful completion removes it.
- Assert report rows, `auto.json` phase states/exits and retained/appended iteration records.
  Repeat resume tests with metrics disabled.

Update existing tests that expect success on unfinished builds, exact-count calls after queue
completion, or successful review skips followed by fallback fixes. Keep independent repository
movement coverage rather than deleting those assertions to make the suite pass.

Run the full repository verification after implementation:

```bash
shellcheck ralph install.sh test/*.bats test/test_helper.bash && bats test/
```

## 6. Accepted risks

- A checkbox is the builder's claim, not independent proof. Counting it prevents false stalls;
  review and project verification still establish correctness. False ticks remain possible.
- `[~]` can resolve the open queue without delivering all requested work. Reporting blocked
  counts preserves that existing distinction; automatically replanning blockers is not added.
- Repository movement can still postpone patience without completing a task. The fixed cap
  continues to bound this, including transient fixture repositories.
- Standalone callers that treated a partial `build -n N` as success must now handle exit 1.
  This intentional compatibility change prevents automation from mistaking partial work for
  completion.
- An incomplete lifecycle does not automatically run retro. Its progress remains available for
  resume or a manual retro, consistent with other phase failures.
- A corrected run may cost more than the previously truncated run because it actually finishes
  build and performs the intended review. Its iteration caps and single review round remain.

## 7. Out of scope

- Implementing the fix as part of this investigation/spec change.
- Reopening, repairing or automatically reviewing historical cycles that skipped review.
- Extra build retry budgets, automatic escalation to a stronger model, or cap extension.
- Multiple review/fix rounds, partial-queue review, or auditing fix output again.
- Changing repository discovery, git counts, push ownership, plan schema or item-selection order.
- Treating arbitrary dirty files, progress-log prose or backend success text as progress.
- New configuration keys, metrics schemas or backend-specific completion protocols.
