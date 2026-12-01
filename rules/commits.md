# Commit rules

For every commit to this repository.

## RULE-001: Conventional Commits

Write `<type>(<scope>): <subject>`. Types are `feat`, `fix`, `docs`, `style`, `refactor`, `perf`,
`test`, `build`, `ci`, `chore`. Mark a breaking change with `!` after the type or scope. Write the
subject in the imperative mood, lowercase, at most 50 characters, with no trailing period. Keep
the body optional and at most 3 bulleted lines.
*Why:* `git log --oneline` reads as the changelog.

## RULE-002: One concern per commit

Split separable concerns into separate commits, in dependency order.
*Why:* a revert or a bisect must not take an unrelated change with it.

## RULE-003: Explicit staging

Stage explicit paths. Never `git add -A` or `git add .`.
*Why:* a blanket add stages loop artifacts and, in a meta repository, nested repositories as
gitlinks.

## RULE-004: No loop artifacts

Never commit `IMPLEMENTATION_PLAN.md`, `PROGRESS.md`, `PROMPT_*.md`, `ralph.yaml` or anything
under `.ralph/`.
*Why:* they are local to one cycle; `.gitignore` lists them, but `git add -f` gets past it.
