---
name: ralph-config
description: Assess an upcoming goal and propose goal-based model and effort settings for each Ralph phase, then write them to ./ralph.yaml after approval.
disable-model-invocation: true
---

# Ralph Config

Prepare the per-phase `model` and `effort` settings in `./ralph.yaml` for the next Ralph goal.

## Rules

- The operator invokes this skill explicitly. Never start it on your own.
- Invocation alone does not authorize an edit. Show a proposal and wait for explicit approval before any edit.
- Never run a Ralph pass or `ralph auto`. The one exception is the `--dry-run` check of a proposed file.
- Edit only `model` and `effort` under `plan`, `build`, `review`, `fix` and `retro` in `./ralph.yaml`.
- Never change the central config, a comment, or any unrelated setting.

## 1. Establish the goal

- Accept goal text, one or more spec paths, or one clear goal already established in the conversation.
- Treat `IMPLEMENTATION_PLAN.md` as optional context. It never overrides the requested goal.
- Read the referenced specs, the project instructions, the relevant code and tests, and the effective config. Answer repository questions by inspection.
- Ask one focused question when goals compete, or when a missing or conflicting requirement changes the allocation. Never choose silently between plausible goals.

## 2. Resolve the current settings

- Resolve each of the five phases to an effective backend, `model` and `effort` before you recommend anything.
- Read `./ralph.yaml` first, then `${RALPH_CONFIG_DIR:-$HOME/.config/ralph}/config.yaml`, then use the built-in settings.
- Read the winning file whole. A phase inherits each missing key from `defaults`, key by key.
- A phase with a different backend than `defaults` inherits no `model` or `effort`.
- When `defaults` sets no `backend`, the `defaults` backend is `claude`.
- A `model` or `effort` that the phase neither sets nor inherits takes the built-in value of that phase for its backend.
- This built-in fallback applies also when a config file wins.
- The built-in `model` is the `BACKEND_PHASE_DEFAULTS` entry of the phase, else `BACKEND_DEFAULT_MODEL`.
- The built-in `effort` is the `BACKEND_PHASE_DEFAULTS` entry of the phase, else none: Ralph passes no effort and the backend CLI uses its own default.
- Read the built-in values from `BACKEND_PHASE_DEFAULTS` and `BACKEND_DEFAULT_MODEL` in the installed `ralph`.
- The host agent does not decide the Ralph backend. Running inside pi does not make the Ralph backend pi.
- When a phase resolves to `codex` or `copilot`, stop without a write. Explain that this skill tunes only `claude` and `pi`.

## 3. Assess complexity

- Inspect the goal, the specs, the project instructions, the code and the tests. Ask nothing they answer.
- Assign overall complexity `low`, `medium` or `high`. Cite evidence from the goal and the repository.
- Weigh requirement ambiguity and open design decisions.
- Weigh the breadth of the change, coupling between components, and external integrations.
- Weigh failure impact, including security, data loss and compatibility risks.
- Weigh available tests, ease of verification, and unfamiliar implementation areas.
- Length alone sets no band. A short spec is not low complexity by itself. A long spec is not high complexity by itself.
- Separate implementation difficulty, planning uncertainty and review risk. Each can differ from the overall band.

## 4. Allocate models and effort

- Give `plan` and `review` the stronger settings. Stronger planning reduces downstream uncertainty. Review protects the quality gate.
- Give `build` a cheaper setting that exploits the plan.
- Give `fix` settings above `build`. Fix must close the findings reliably.
- Give `retro` an economical setting.
- Plan and review need not share the same effort.
- State a goal-specific reason for every exception. A risky build can justify a stronger model. A trivial goal can justify one model for all phases.
- Count repeated build passes in the cost of a build setting.
- Never use a preset table, a cost figure, a numerical token saving or a total run cost without evidence.
- Never treat effort labels as a portable measure of intelligence or cost across models and providers.
- Never promise that higher effort guarantees a better outcome.

## 5. Choose models and effort levels

- Keep the resolved backend of every phase. Never change a backend.
- For `claude`, use `opus`, `sonnet` or another supported Claude model ID. Accepted efforts vary by model.
- For `pi`, list the local models with `pi --list-models`. Write each model as a `provider/model` ID.
- For `pi`, allow the efforts `off`, `minimal`, `low`, `medium`, `high` and `xhigh`. Never write `max`. Check the `thinking` column for the model.
- The `thinking` column shows only `yes` or `no`. It does not prove support for a level such as `xhigh`. Exit 0 from the `--dry-run` check proves only that Ralph accepts the level name. An unconfirmed level is a doubt the operator resolves or accepts.
- Keep the provider of each `pi` phase. Ask the operator when a provider or the stronger and cheaper tiers are unclear.
- Never invent a model ID. Never write a known-incompatible model and effort pair.
- Never run a `pi auth` command, read a credential, or make a paid probe call.
- A model catalog proves no account access and no runtime support. Ask the operator to resolve the doubt or accept it.

## 6. Propose and wait for approval

- Show the goal, the complexity band, the supporting evidence, and the material uncertainties.
- Show the config source and whether the write creates `./ralph.yaml`.
- Show a before and after table of backend, `model` and `effort` for `plan`, `build`, `review`, `fix` and `retro`.
- The before values are the effective values, including inherited and built-in values, not only the keys in the file.
- Give a short reason for every phase and for every exception to the left-shift pattern.
- Show every accepted availability or compatibility uncertainty.
- Warn that `-m` or `-e` on `ralph auto` replaces every per-phase value and defeats the allocation.
- Ask for explicit approval of the proposal. Rejection, silence or no change writes nothing. A revised proposal needs new approval.

## 7. Edit ralph.yaml

- Base the edit on `./ralph.yaml`. Without it, base the edit on the central config, then on the built-in settings.
- Write explicit `model` and `effort` in all five phase sections. Add each missing section and key.
- Never change `defaults`. Keep `fix` independent of `build`.
- Edit the file lines as text. Never run `yq -i`, and never re-serialise the file.
- Keep every comment byte for byte, including inline comments. Never uncomment a commented example.
- Refuse a flow-style phase section, an anchor, an alias, a tag or multiple documents. Explain the refusal and stop.

## 8. Validate the proposed file

- Build a `mktemp -d` git repository that holds the proposed `ralph.yaml` and an `IMPLEMENTATION_PLAN.md`.
- Require exit 0 from `ralph plan --dry-run -y -g ralph-config-check` in that repository.
- Read each phase `model` and `effort` from the proposed file with `yq`. Require a match with the approved proposal.
- Stop without a write when `ralph` or mikefarah `yq` v4 is missing.
- Require a `diff` from the base that touches only `model`, `effort` and new phase lines.
- A failed check stops without a write or a repair.

## 9. Write the file

- Record the `cksum` of the source config with the proposal. Compare it before the write. Refresh the proposal when the source has changed, and never overwrite newer edits.
- When the proposal creates `./ralph.yaml`, require `./ralph.yaml` to be still absent before the `mv`. When `./ralph.yaml` now exists, refresh the proposal and write nothing.
- Write the validated content to a temporary file beside `./ralph.yaml`.
- Move the temporary file over `./ralph.yaml` with `mv`.
- On any failure, remove the temporary file and leave `./ralph.yaml` unchanged.
- Summarise the changed phase settings and the path written.
