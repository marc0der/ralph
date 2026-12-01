# Coupling rules

Files that must change together, in the same commit. No test catches a change that updates one
side of these pairs and forgets the other.

## RULE-001: Plan contract

Keep `prompts/plan.md`, `prompts/build.md`, `prompts/review.md` and
`templates/IMPLEMENTATION_PLAN.md` in agreement on the plan contract. The prompts win on any
disagreement.
*Why:* each pass sees only its own prompt; a rule one pass enforces and another breaks loops.

## RULE-002: Review catalogue

Keep the review catalogue in `prompts/build.md` word for word the same as in `prompts/review.md`.
*Why:* a builder that does not know a rule replenishes findings as fast as review files them.

## RULE-003: Gates and `auto` guards

Make each hard stop (`require_*`) and its `auto` phase guard call the same `have_*` predicate.
Where `cmd_auto` repeats a check inline — artifact presence, the review cycle-base check, and the
phase 3 stale-base message — change both copies.
*Why:* `auto` must never start a child that a gate then stops.

## RULE-004: Shipped files

Add each new prompt or template to `install.sh`. Add a new prompt mode's `PROMPT_<mode>.md` to
`ARTIFACTS`, the `init` ignore entries, `.gitignore`, and the artifact list in `prompts/build.md`.
*Why:* a file `install.sh` does not copy is missing for every user; an artifact missing from
these lists gets committed, or survives `clean` and `archive`.

## RULE-005: Main dispatch marker

Keep the `# Main dispatch` comment line in `ralph`, with every function above it.
*Why:* `ralph_fn` in `test/test_helper.bash` sources everything above that line.

## RULE-006: Commit rules

Keep the commit message rules in `prompts/build.md` in agreement with `rules/commits.md`.
*Why:* Ralph's own build agent follows the prompt, not this file, when it commits here.

## RULE-007: AGENTS.md is a runbook

Keep `AGENTS.md` to commands, a map of the repository, and pointers. Never describe how the code
works there; behaviour belongs in `specs/`, `README.md` and `docs/`, and rules in `rules/`.
*Why:* every agent session loads it whole; narration goes stale and costs tokens on every pass.
