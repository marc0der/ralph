# Meta repositories

A meta repository holds no service code of its own. It has a manifest and a sync script that clone each service into a gitignored directory such as `source/`. Ralph works in one of these just as it does in an ordinary repository.

## What changes

- **Commits anywhere count as progress.** Ralph watches every git repository beneath the workspace, not just the workspace's own. A pass that only commits inside `source/svc` is progress, not a no-op. The scan follows symlinks and goes 6 levels deep.
- **Ralph pushes the workspace and every nested repository the cycle moved.** If the workspace has no `origin`, or no commits yet, ralph skips the push and carries on. A push that git rejects is still a failure.
- **The agent commits where each file lives.** The build prompt finds the repository that owns each changed file and runs its git commands there.
- **Spec changes are committed before the first build pass.** `plan` leaves them uncommitted. `build` and `fix` then commit them in each repository that has them, and bump the gitlink of a submodule in the workspace. They refuse to start if one of those repositories is on a detached `HEAD`. The workspace commit is pushed after the pass, and a nested spec commit ships with the first build commit there.
- **`auto` uses one branch name across repositories.** Its `branch` phase covers the workspace, each repository that owns a path in the `Files:` field of an open plan item, and each repository with uncommitted changes in `specs/`. A path that does not exist yet belongs to the repository of its deepest existing parent. Ralph cuts the same feature branch only in the repositories not already on a feature branch, and leaves every other repository where it is. [The cycle's branch](../README.md#the-cycles-branch) says when it refuses instead.
- **Cycle commits on a default branch are not pushed.** While `.ralph/feature-branch` holds the cycle's branch, a `build` or `fix` pass fails, and pushes nothing, if the workspace or a nested repository the cycle moved is on its default branch and has an `origin`. The workspace is checked even when it has not moved. The usual cause is a commit in a service that no `Files:` path named. Move the commits to the cycle's branch in that repository, then run `ralph auto --resume`. A standalone `build` or `fix` pass names `ralph build` or `ralph fix` in that hint instead. `--skip-push` skips this check along with the push.
- **The plan and progress log stay at the root.** `IMPLEMENTATION_PLAN.md` and `PROGRESS.md` always live where you ran ralph, whatever the goal points at. The goal can name a spec anywhere below the root: inside a service's clone for a single-service feature, or in the workspace's own `specs/` for a feature that spans services.

## Set up your guardrails

In the workspace's `CLAUDE.md` or `AGENTS.md`:

- Name each service's own conventions file, so the agent reads it before committing there.
- If the sync script leaves clones on a detached `HEAD`, name the branch the agent should commit on.

Metrics count git activity in every repository beneath the workspace, with a per-repository breakdown. A pass that commits only in a nested repository records those commits and is not marked as a no-op.

## Troubleshooting

**`build` stops after two passes while the agent is committing.** Check that no clone sits more than 6 levels below the workspace, since the scan can't see it. And don't pass `--skip-push` out of habit: ralph already skips the push when there is no `origin`, and the flag would leave real commits unpushed.

**`plan` converged after one pass, but the plan is empty.** The agent wrote the plan somewhere else, usually because a stale project-local `PROMPT_plan.md` doesn't pin the plan to the workspace root. Re-run `install.sh`, then delete or refresh any `PROMPT_*.md` in the project.
