# Coupling rules

Files that must change together, in the same commit. For most of these pairs no test catches a
change that updates one side and forgets the other; for the rest, a red suite costs an iteration.

## RULE-001: Plan contract

Keep `share/ralph/prompts/plan.md`, `share/ralph/prompts/build.md`,
`share/ralph/prompts/review.md` and `share/ralph/templates/IMPLEMENTATION_PLAN.md` in agreement on
the plan contract. The prompts win on any disagreement.
*Why:* each pass sees only its own prompt; a rule one pass enforces and another breaks loops.

## RULE-002: Review catalogue

Keep the review catalogue in `share/ralph/prompts/build.md` word for word the same as in
`share/ralph/prompts/review.md`.
*Why:* a builder that does not know a rule replenishes findings as fast as review files them.

## RULE-003: Gates and `auto` guards

Make each hard stop (`require_*`) and its `auto` phase guard call the same `have_*` predicate.
Where `cmd_auto` repeats a check inline — artifact presence, the review cycle-base check, and the
phase 3 stale-base message — change both copies.
*Why:* `auto` must never start a child that a gate then stops.

## RULE-004: Shipped files

Put each new prompt or template under `share/ralph/`. Add a new prompt mode's `PROMPT_<mode>.md`
to `ARTIFACTS`, the `init` ignore entries, `.gitignore`, and the artifact list in
`share/ralph/prompts/build.md`.
*Why:* an install copies only `bin/` and `share/`, so a file elsewhere is missing for every user;
an artifact missing from these lists gets committed, or survives `clean` and `archive`.

## RULE-005: Main dispatch marker

Keep the `# Main dispatch` comment line in `bin/ralph`, with every function above it.
*Why:* `ralph_fn` in `test/test_helper.bash` sources everything above that line.

## RULE-006: Commit rules

Keep the commit message rules in `share/ralph/prompts/build.md` in agreement with
`rules/commits.md`.
*Why:* Ralph's own build agent follows the prompt, not this file, when it commits here.

## RULE-007: AGENTS.md is a runbook

Keep `AGENTS.md` to commands, a map of the repository, and pointers. Never describe how the code
works there; behaviour belongs in `specs/`, `README.md` and `docs/`, and rules in `rules/`.
*Why:* every agent session loads it whole; narration goes stale and costs tokens on every pass.

## RULE-008: Config template and built-in defaults

Keep `share/ralph/templates/config.yaml` equal to the built-in defaults in `bin/ralph`, in every
phase.
*Why:* `test/config.bats` compares the run cards of the two; a default changed on one side fails
it.

## RULE-009: Prompt sentences and their tests

When you change a sentence in `share/ralph/prompts/*.md`, update every test that pins it, and copy
the new sentence exactly, with its final period.
*Why:* prompt tests match whole sentences with `grep -qF`; a reworded sentence fails them.

## RULE-010: The retro exemplar block

Keep the learnings exemplar as the first fenced block in `share/ralph/prompts/retro.md`.
*Why:* the exemplar test reads the first fenced block and runs it through the format check.
