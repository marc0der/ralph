---
id: "031"
created: 2026-12-09
area: [auto, plan, build, config, git]
amends: ["012", "013", "017", "019", "023", "024"]
extends: ["026", "029"]
---

# Branch Phase

Today `auto` runs the whole lifecycle on whatever branch each repository is on. Ralph never
creates a branch, so an operator who starts `auto` on `main` gets the cycle's commits on `main`,
pushed after every build pass. In a meta repository the commits spread across the workspace and
every service the plan touches. This spec adds a `branch` phase to `auto`, between `plan` and
`build`. It names one feature branch with a cheap model, and cuts it in every repository the plan
touches that is not already on a feature branch. To let the spec commits land on that branch, `plan` stops committing spec changes and
`build` commits them instead.

This spec amends six earlier specs:

- `017-plan-commits-specs.md`. It replaces the second paragraph of §2, §3 Preconditions before plan, §3 Commit at the end of
  the run, §3 No push and §3 `auto`, and the matching tests of §5. The guard after each plan pass
  stands. The sentence "Ralph never creates a branch on the operator's behalf" no longer holds
  for `auto`; it still holds for `plan`, `build` and `fix` run on their own.
- `012-auto-lifecycle.md`. It replaces the phase numbering of §2 and the guard table of §3: the
  lifecycle has eight phases. The state file of §5 counts phases 1 to 8. It replaces §1's
  "`auto` launches no backend, resolves no prompt template, and reads no prompt file" and amends
  §4: phase 4 runs inside the `auto` process, and any failure in it ends in the fallback name or
  in a refusal with the report, never in a bare exit.
- `013-meta-repo-hardening.md` and `024-nested-push.md`. It adds the push guard's refusal to the
  push tables of 013 §3 and 024 §3.
- `019-phase-config.md`. It adds a `branch` section to §4 and an `enabled` key to the key table.
- `023-run-logs-and-metrics.md`. It adds a `branch` phase folder to §3 Layout, three fields to
  `auto.json` in §3 `cmd_auto`, and a `Branch:` line to the rollup header of §3
  `ralph metrics [path]`.

It also extends two specs without overriding them. `026-richer-banners.md` §3 Run card gains a
`branch` card with an `enabled` row. The `claude` defaults table of
`029-claude-phase-default-values.md` §1 gains a `branch` row.

## 1. Problem

- **The cycle lands on the default branch.** `ralph auto -g specs/checkout-flow.md` started on
  `main` commits every build pass on `main` and pushes it. The operator must remember to cut a
  branch first, and an unattended run has no one to remember.
- **A meta repository needs more than one branch.** A feature spec in the workspace's own
  `specs/` drives commits in several service clones. Cutting a branch in the workspace alone
  leaves every service on its default branch, and `push_cycle_repos` pushes them there. Ralph
  cannot know which services a feature touches until `plan` has written the plan.
- **Plan commits too early.** `plan` commits its spec changes, and bumps a submodule gitlink in
  the workspace, on the current branch when its run ends. A branch cut after `plan` arrives too
  late for those commits.

### Revision

A revision of this spec, made before its branch merged, drops refusals that the first version had
and that `ralph` and its tests implement:

- the previous-cycle check before plan, `refused — <repo> on the previous cycle's branch`;
- the step 2 previous-cycle refusal;
- the step 2 mixed-branch refusal, `refused — mixed branches`, with its listing.

The tests that pin these refusals go with them.

## 2. Rule

- **`auto` gets a `branch` phase.** It runs after `plan` and before the first `build`. `branch` is
  a phase of `auto` only. `ralph branch` stays an unknown command, and `usage` does not list it.
- **Ralph finds the repositories; a model names the branch.** The set of repositories comes from
  the plan, with no model. One call to the `branch` section's model proposes the name. Ralph
  checks the name and falls back to a name built from the goal when the model fails.
- **One name for every cut.** Every repository the phase cuts gets the same branch name. A
  repository already on a feature branch stays on it.
- **A fresh base.** Each branch starts from the repository's `origin/<default>` after a fetch.
  Ralph refuses when the local `HEAD` is behind it or has diverged from it, so the plan always
  describes the code the branch starts from.
- **Plan no longer commits.** `plan` leaves its spec changes in the working tree. `build` and
  `fix` commit dirty `specs/` before their first pass.
- **Nothing reaches a default branch by accident.** Once `auto` has chosen a feature branch for
  the cycle, a push of a repository on its default branch fails the phase.

## 3. Behaviour

### Terms

- **Default branch.** For a repository with an `origin` remote, the branch that
  `refs/remotes/origin/HEAD` points to. Without that ref, or without `origin`: `main` when a
  local `main` exists, else `master` when a local `master` exists. A repository with none of
  these has no default branch.
- **Feature branch.** Any attached branch that is not the repository's default branch. A
  repository without commits is on no feature branch, whatever branch its `HEAD` names, so the
  `branch` phase cuts it from its `HEAD`. Assumption: this is the safer option, because the
  unborn branch of a new repository is its future default branch, and treating it as a feature
  branch would run the whole cycle there.
- **Goal repository.** The git repository that owns the goal path: a file's directory, or the
  directory itself. A goal that names no existing file or directory is a sentence goal; its goal
  repository is the workspace root.
- **Cycle branch.** The name the `branch` phase chose or found, recorded in
  `.ralph/feature-branch` as one line. Repositories that stayed on another feature branch keep
  theirs.

### `plan`

- `plan` no longer commits. When a plan run ends, the planner's spec changes stay in the working
  tree, staged or unstaged as the planner left them. Plan prints no commit line and no gitlink
  bump.
- `require_clean_specs` goes. `plan` runs over a dirty `specs/`, including its own changes from an
  earlier run. The `auto` phase 3 refusal for a dirty `specs/` goes with it (`rules/coupling.md`,
  RULE-003).
- `require_attached_spec_repos` leaves `plan`. `plan` runs on a detached `HEAD`. The `auto`
  phase 3 refusal for a detached `HEAD` goes with it.
- The guard after each plan pass fails a pass that moves a `HEAD`, or that deletes or moves a
  spec; a deletion that `git status --porcelain --no-renames -- specs` already listed before
  the pass is not the pass's, and does not fail it.
- When a backend failure or an interrupt ends the run before the guard checks the last pass,
  Ralph still runs the guard on that pass, and a failure exits 1. Assumption: keeping this check
  is the safer option, because it still reports a planner commit when the pass failed.

### `build` and `fix`

Before the first pass, and, for `build`, before `.ralph/cycle-base` is written, `build` and `fix`
commit the
dirty `specs/` of each repository that `dirty_spec_repos` lists. The commit is the one 017 §3
Commit at the end of the run describes, unchanged: `git add -A -- specs`, `git commit --only --
specs`, the subject `docs(specs): record plan decisions` with its path list, and the workspace
gitlink bump `chore: bump <path> to <short sha>` for a nested repository. A failed commit prints
git's output to stderr and exits 1.

Because the commit comes before the cycle base, review does not audit the spec commits, as it
does not audit them today.

Before that commit, `build` and `fix` refuse when a repository they must commit in is on a
detached `HEAD`. The check covers only repositories with a dirty `specs/`. It leaves every file
unchanged and exits 1:

```
Error: <repo> is on a detached HEAD.
Check out a branch before running 'ralph build'; build commits the plan's spec changes there.
```

`fix` prints `ralph fix` in place of `ralph build`. When no repository has a dirty `specs/`, both
commit nothing and print nothing. Under `--dry-run` both print
`[dry-run] Would commit specs/ in <repo>` for each repository, and commit nothing.

### `auto`: the sequence

```
1 archive → 2 init → 3 plan → 4 branch → 5 build → 6 review → 7 fix → 8 retro
```

Every surface that numbers phases uses this numbering: the report, `.ralph/auto-state`,
`auto.json` and `--dry-run`. `RESUME_FLOOR` stays 3. The phase 3 stale-base refusal is unchanged.

| # | Phase | Guard |
|---|-------|-------|
| 1 | `archive` | none |
| 2 | `init` | none |
| 3 | `plan` | the stale-base refusal; the base check before plan |
| 4 | `branch` | `enabled`; at least one open item |
| 5 | `build` | 012 §3, plus `refused — <repo> is on a detached HEAD` when a repository with a dirty `specs/` is detached; the state file records the phase |
| 6 | `review` | 012 §3 |
| 7 | `fix` | as phase 5 |
| 8 | `retro` | at least one progress entry |

The phase 5 and phase 7 refusal for a detached repository prints
`Error: <repo> is on a detached HEAD.` and `Check out a branch, then run 'ralph auto --resume'.`,
writes the state file at that phase, prints the report and exits 1.

### `auto`: the base check before plan

When the `branch` phase is enabled (§ Config), `auto` runs one check before phase 3.

**The base.** `auto` checks the base of two repositories: the workspace root and the goal
repository. A repository on a feature branch, or one without commits, is not checked, as step 3
of the `branch` phase lets a repository without commits branch from its `HEAD`. For each other
repository with an
`origin` remote and a default branch, `auto` runs `git fetch origin <default>` and compares
`HEAD` with `origin/<default>`. It refuses when the fetch fails for any reason other than
`origin` lacking `<default>`, or `origin/<default>` is not an ancestor of `HEAD`. A repository
ahead of `origin/<default>` branches from `HEAD`, so its local commits move to the feature
branch. A repository whose `origin` lacks `<default>` passes and branches from its `HEAD`:

```
Error: <repo> is not at origin/<default>; the branch phase cuts the feature branch from there.
Pull or push <default> in <repo>, then run 'ralph auto --resume'.
```

The refusal sets phase 3's state to `refused — <repo> not at origin/<default>`. The refusal
writes the state file at phase 3, prints the report and exits 1. The `branch` phase runs the same check through the
same predicate (`rules/coupling.md`, RULE-003).

### `auto`: the `branch` phase

The phase runs when the `branch` section resolves `enabled: true` and the plan holds at least one
open item. Otherwise it is skipped: `skipped — disabled` or `skipped — no open items`.

**1. The repository set.** Ralph collects, with no model:

- the workspace root;
- each repository that owns a path in the `Files:` field of an open item, the path read relative
  to the workspace root. A path that does not exist yet belongs to the repository of its deepest
  existing parent directory;
- each repository that `dirty_spec_repos` lists.

Ralph lists the set in `repo_state` order.

**2. The current state.** A repository on a feature branch stays where it is: the phase checks
nothing in it and cuts nothing in it. This holds for the cycle branch, for the branch the newest
`.ralph/<timestamp>/feature-branch` names, and for any other feature branch. Every repository on
its default branch or on a detached `HEAD` is still to cut.

When no repository is left to cut, the phase makes no model call and reports
`skipped — already on <name>`. `<name>` is the cycle branch when `.ralph/feature-branch` exists;
otherwise it is the workspace root's branch, which the phase records in `.ralph/feature-branch`,
and sets `branch_source` to `existing` and `branched_repos` to `[]`.
Otherwise the phase continues.

**3. The base.** A repository the check before plan passed branches from the commit that check
verified, with no second fetch. Each other repository still to cut passes the base check, and its
refusal writes the state file at phase 3, so `--resume` plans again against the pulled code. A
repository without `origin`, without a default branch on `origin`, or without commits, branches
from its `HEAD`. The refusal state is `refused — <repo> not at origin/<default>`.

**4. The name.** When `.ralph/feature-branch` exists, the phase uses its name and makes no model
call. Otherwise, when at least one repository in the set is on a feature branch and all such
repositories are on the same one, and that name passes the three checks below, the phase uses
that name and makes no model call; `branch_source` is `existing`. Otherwise
it makes one call to the `branch` section's backend and model, with the prompt
`prompts/branch.md`. The prompt carries the goal spec's text, or, for a directory goal, the names
of the specs in it, or, for a sentence goal, the sentence, and the titles of the open items. The prompt resolves as every phase's does: `PROMPT_branch.md`, else
`$CONFIG_DIR/prompts/branch.md`; a missing prompt counts as a failed call. The call runs without
Ralph's permission flag and asks for one line. Ralph reads the last non-empty line of the reply and accepts it when
all of these hold:

- it matches `<type>/<slug>`, where `<type>` is one of `feat`, `fix`, `docs`, `refactor`, `perf`,
  `test`, `build`, `ci`, `chore`;
- `<slug>` is lowercase `a-z`, `0-9` and single hyphens, starts and ends with a letter or digit,
  and has at most 50 characters;
- `git check-ref-format --branch` accepts it.

When the call fails or the line is not accepted, Ralph uses the fallback name
`feat/<stem>`. `<stem>` is the goal's basename, or the whole sentence for a sentence goal, without `.md` and without a leading `NNN-` number,
lowercased, with each run of other characters turned into one hyphen, trimmed of hyphens at the
ends, and cut to 50 characters. An empty stem gives `feat/ralph-<YYYYMMDD>`. A fallback never
fails the phase.

**5. A free name.** When the name exists as a local branch, or on `origin` as
`git ls-remote --heads origin <name>` lists it, in any repository still to cut, Ralph appends
`-2`, then `-3`, and so on, until the name is free in all of them. A name equal to the one the
newest `.ralph/<timestamp>/feature-branch` holds is not free either, even when no repository has
it. Ralph then writes the name to `.ralph/feature-branch`. When `.ralph/feature-branch` already
exists, the phase keeps the name and skips this step. When step 4 took the name from a feature
branch already checked out, the phase keeps the name and skips the suffix search, but refuses
with `refused — <name> exists in <repo>`, writing the state file at phase 4, when the name exists
locally or on `origin` in a repository still to cut. Otherwise it writes the name to
`.ralph/feature-branch` before step 6. Assumption: both rules are the safer option. A model-named branch that
reused the previous cycle's name would mix this cycle's commits into a branch that may already be
merged. An operator who stays on the previous cycle's branch chose to continue it; step 4 takes
that name. A renamed cycle branch would split the repositories already cut, or already on the
branch, from the rest.

The refusal for a name that exists prints, naming the first such repository in `repo_state`
order:

```
Error: <name> already exists in <repo>; the branch phase cannot cut it there.
Check out <name> in <repo>, then run 'ralph auto --resume'.
```

Assumption: this message is the safer option, because its hint names the operator action that
§6 "A reused name that exists elsewhere" describes.

**6. The cut.** In each repository still to cut, in `repo_state` order, Ralph runs
`git checkout -b <name>`, with no start point. The base check
leaves `HEAD` at or ahead of `origin/<default>`, so the base is the commit `HEAD` names in both
cases. Ralph therefore passes no start point: the new branch tracks no upstream until its first
push, and a repository without commits can branch. The checkout
carries the uncommitted spec changes, which are identical on both sides because the base check
passed. The phase commits nothing and pushes nothing; the first push of each repository on the
cycle branch sets its upstream, the workspace included (`git push -u origin <name>` when the
branch has none).

A checkout that fails prints git's output, sets `failed — exit 1`, writes the state file at
phase 4 and exits 1. The repositories already cut stay on the cycle branch, and `--resume`
continues with the rest, because `.ralph/feature-branch` holds the name.

**Report.** A phase that cut branches reports `ran — <name> in <N> repos`, with
` (fallback name)` appended when the model's name was not used.

### The push guard

`build` and `fix`, standalone or in `auto`, apply it. While `.ralph/feature-branch` exists, the
push after each `build` and `fix` pass refuses to push a repository on its default branch, the
workspace or a nested one. The pass fails and the phase exits 1:

```
Error: <repo> is on <default>, but this cycle works on <name>; Ralph does not push it.
Move the commits to <name> in <repo>, then run 'ralph auto --resume'.
```

A standalone `build` or `fix` ends the hint with `then run 'ralph <build|fix>'`.

Ralph does not move the commits itself. `--skip-push` skips the guard with the push.

`.ralph/feature-branch` is cycle state: `archive` moves it with the cycle, and `clean` removes it.
The standalone commands write it never, and read it only for the push guard.

### `auto`: resume

A resume into phase 4 runs the `branch` phase again. Repositories on a feature branch count as
done, so the phase cuts only what is left. When every repository is on one, the phase reports
`skipped — already on <name>`.

### `auto`: `--dry-run`

The dry run prints phase 4 as `branch (in auto) -b <backend> -m <model>` with the resolved backend
and model. It also prints the run card of the `branch` section, with `enabled`. It fetches
nothing, checks nothing, and calls no model.

### `auto`: flags

- `--no-branch` and `--branch` override the `branch` section's `enabled` for one run. They reject
  each other, as `--skip-push` and `--push` do.
- `-m`, `-b` and `-e` reach the `branch` phase as they reach every phase: the flag wins over the
  file, which wins over the built-in default.

### Config

`ralph.yaml` gains a `branch` section. It takes the keys whose Phases column reads "all":
`backend`, `model`, `effort`, `extra_args`, `metrics` and `quiet`, and inherits them from
`defaults` as every phase does. It also takes one new key:

| Key | Type | Kind | Phases | Built-in default | CLI flag |
|-----|------|------|--------|------------------|----------|
| `enabled` | boolean | neutral | branch | `true` | `--no-branch` / `--branch` |

`iterations`, `headroom_pct`, `noop_patience` and `skip_push` are invalid in `branch`, and
`enabled` is invalid in every other section and in `defaults`.

The `claude` backend's built-in default for `branch` is model `haiku` with effort `low`. The
other backends keep their single default model. The template's comment for the section tells an
operator on those backends to set a cheap model.

### Run logs and metrics

- The run folder gains a `branch/` phase folder with the call's stream file and one
  `metrics.jsonl` record. `ralph metrics` counts it like any phase.
- `auto.json` gains three top-level fields, all `null` until phase 4 sets them:
  `feature_branch` (the cycle branch), `branch_source` (`model`, `fallback` or `existing`) and
  `branched_repos` (the repositories the phase cut, as a list). A resume keeps a non-null
  `feature_branch` and `branch_source`, sets them when they are null, and appends each repository
  it cuts to `branched_repos`.
- The run directory name and the `branch` field keep the branch `auto` started on. The rollup header of
  `ralph metrics` gains `Branch: <branch>` after `Goal:`, followed by ` → <feature_branch>` when
  `feature_branch` is set.

## 4. Documentation

- `prompts/branch.md`: the new prompt. `install.sh` installs it (`rules/coupling.md`, RULE-004).
  `ARTIFACTS`, the `init` ignore entries, `init --prompts`, `.gitignore` and the artifact list in
  `prompts/build.md` gain `PROMPT_branch.md` (RULE-004).
- `prompts/plan.md`: the planner still never commits. The sentence "Ralph commits your spec
  changes when the run ends." becomes "Ralph commits your spec changes before the first build
  pass.", and every test that pins it changes with it (RULE-009).
- `templates/config.yaml`: the `branch` section, equal to the built-in defaults (RULE-008).
- `README.md`: the eight phases, the `branch` phase, `--no-branch`; the quick start and
  'Running unattended' drop the `git add specs/… && git commit` line, because build commits the
  spec on the cycle branch. "The cycle's branch" no longer lists a mix of branches or the
  previous cycle's branch as a refusal, and says that a repository already on a feature branch
  stays on it.
- `docs/meta-repositories.md`: the repository set, the push guard, and the new spec-commit point.
  Ralph cuts the branch only in repositories not already on a feature branch.

## 5. Testing

### `plan`

- A plan run that edits a spec leaves it uncommitted and every `HEAD` unmoved.
- `plan` runs with a dirty `specs/` and on a detached `HEAD`.
- The guard after each plan pass still fails a pass that commits or deletes a spec.

### `build` and `fix`

- The first `build` commits dirty `specs/` with the 017 message, before `.ralph/cycle-base`
  exists, and bumps the gitlink of a nested submodule.
- `build` with no dirty `specs/` commits nothing.
- `build` and `fix` refuse a detached repository with a dirty `specs/`, and run when the detached
  repository has a clean `specs/`.
- `--dry-run` prints the would-commit line and commits nothing.

### `auto`

- `--dry-run` lists eight phases, with `branch` as phase 4.
- The base check before plan refuses a workspace behind `origin/main`, writes the state file at
  phase 3, and passes when the workspace is on a feature branch.
- The base check before plan passes a nested repository still on the branch the archived
  `feature-branch` names, and the `branch` phase leaves it there.
- With `enabled: false` or `--no-branch`, phase 4 reports `skipped — disabled`, and build commits
  the specs on the current branch.
- A single repository on `main`: the phase cuts the model's name from `origin/main`, writes
  `.ralph/feature-branch`, and the spec changes reach the branch.
- A meta repository whose plan names files in two services: the workspace and both services get
  the same branch; a third service the plan does not name stays on its branch.
- All repositories on the same feature branch: no model call, `skipped — already on <name>`.
- All repositories on different feature branches: no model call, `skipped — already on <name>`
  with the workspace's branch, and every repository stays on its branch.
- A mix of `main` and one feature branch: no model call, the `main` repositories get that name,
  `branch_source: "existing"`, the feature-branch repositories are not checked out, and the phase
  writes `.ralph/feature-branch`.
- A mix of `main` and two different feature branches: one model call, the `main` repositories get
  its name, and the feature-branch repositories stay on theirs.
- A repository on `develop` beside `main`: one model call, and `develop` stays where it is.
- With `.ralph/feature-branch` set, a repository on another feature branch stays on it.
- A model reply that fails validation, and a failed backend call, both give the fallback name and
  `branch_source: "fallback"`.
- A name that exists locally, and one that exists on `origin`, gets `-2`.
- A resume after a checkout failure cuts the remaining repositories without a model call.
- The push guard fails a build pass that committed in a repository still on its default branch.
- `auto.json` holds `feature_branch`, `branch_source` and `branched_repos`.

### Config

- `branch` accepts the "all" keys and `enabled`, and rejects `iterations` and `skip_push`.
- `enabled` in `defaults` or in `build` is rejected.
- The `branch` run card that `auto --dry-run` prints is the same with the template as the central
  copy and with no config file.

The tests mock the backend with the helpers in `test/test_helper.bash`, and use a bare repository
as `origin`.

## 6. Accepted risks

- **The plan misses a repository.** A build pass may commit in a repository that no `Files:` path
  names. The push guard stops it from reaching the default branch, but the operator must move the
  commit by hand.
- **Operator spec edits join the plan's commit.** With `require_clean_specs` gone, an operator's
  uncommitted spec edit is committed under `docs(specs): record plan decisions` by the first
  build. The operator commits their own edits before a run when they want them apart.
- A spec commit made by `fix` falls inside the cycle range, and review audits it.
- **Pinned submodules refuse.** A sync script that leaves a clone detached at a pinned commit
  behind `origin/<default>` makes the base check refuse. The operator updates the pin or checks
  out a feature branch first.
- **Feature branches stay apart.** A repository on a feature branch other than the cycle branch
  keeps it, so one cycle can push to branches with different names. The report names only the
  cycle branch.
- **Continuing the previous cycle's branch.** A repository still on it keeps it, and the base
  check skips it. When that branch has merged, the operator checks out the default branch before
  the run.
- **A reused name that exists elsewhere.** When step 4 takes the name from a checked-out feature
  branch and a repository still to cut already holds that branch, locally or on `origin`, the
  phase refuses before it cuts anything. The operator checks the branch out there and resumes.
- **Old state files.** The state file gains a `phases=8` line. `--resume` refuses a state file
  without it: `Error: .ralph/auto-state predates the branch phase; re-run 'ralph auto -g <goal>'
  without --resume.`
- **A plan with no open items** leaves the spec changes uncommitted, because no build runs. The
  report shows `skipped — no open items` for phases 4, 5 and 7.
- **The model sees the spec.** The spec text goes to the `branch` backend. It goes to whatever
  backend the `branch` section resolves, which may differ from the other phases.

## 7. Out of scope

- Fetching or fast-forwarding a repository before `plan`. The base check refuses; it does not
  update.
- Opening a pull request for the cycle branch.
- A configurable naming pattern, ticket prefixes, or other branch conventions.
- Deleting the cycle branch after a merge.
- Cutting a branch from `plan`, `build` or `fix` run on their own.
