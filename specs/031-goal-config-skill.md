---
id: "031"
created: 2026-12-15
area: [config, backend]
extends: ["007", "019", "020"]
related: ["025", "029", "030"]
---

# Goal Config Skill

Ralph reads per-phase settings from `ralph.yaml`, but choosing them for the next goal is manual.
This spec adds a `ralph-config` skill, distributed by the installer and seeded into projects by
plain `ralph init`. The operator invokes it before a run. It assesses the goal, proposes model
and effort choices for every phase, and writes the local config only after approval.

This extends the pi integration of `007-pi-backend.md` with project skill distribution, and the
config and installation behaviour of `019-phase-config.md` and `020-config-template-location.md`
with goal-specific preparation. Config resolution, CLI precedence and built-in phase defaults do
not change. The skill does not become a Ralph pipeline phase.

## 1. Problem

One set of phase defaults cannot fit every goal. A small, well-tested change can use less effort
than a cross-cutting change with ambiguous requirements. Using the strongest model everywhere
spends on repetitive implementation; using the cheapest everywhere risks a weak plan, missed
findings and an unreliable final fix.

Today an operator must assess that trade-off, find suitable models, account for backend-specific
effort levels, and edit the file by hand. Repeating the advice in a conversation does not make it
available in the next project. Rewriting the YAML can also lose comments and unrelated tuning.

## 2. Rule

- **Explicit preparation.** The operator invokes the skill with an upcoming goal. Neither
  `ralph init` nor a loop command invokes it automatically.
- **Propose before writing.** The skill presents its assessment and proposed settings, then waits
  for explicit approval. Invocation alone does not authorize a config edit.
- **Confidence first, cost-aware.** The aim is a reliable cycle without unnecessary expense, not
  the lowest per-call price. Model choice accounts for the possibility of repeated build passes.
- **Left-shift effort.** By default, invest in stronger planning and review, use a cheaper model
  for build, and strengthen fix relative to build because it is the final implementation phase.
  Keep retro economical. Exceptions need a goal-specific reason in the proposal.
- **Judgment, not presets.** Low, medium and high complexity guide recommendations; they do not
  select a fixed table of model names or effort values.
- **Local changes only.** The skill changes only `model` and `effort` under `plan`, `build`,
  `review`, `fix` and `retro` in the workspace's `ralph.yaml`. It may create that file after
  approval. It never changes the central config, comments or unrelated settings.
- **Supported tuning backends.** The first version supports Claude Code (`claude`) and pi
  (`pi`), including Anthropic and GPT models available through pi. It does not silently change a
  phase's backend or provider.

## 3. Behaviour

### Shipped skill and installation

- The repository holds `skills/ralph-config/SKILL.md`. Its frontmatter names `ralph-config`,
  describes goal-based phase configuration, and sets `disable-model-invocation: true` so the
  skill is explicitly invoked rather than selected automatically by the model.
- The skill is agent instructions, not an executable tuner or a new Ralph command. Its approval
  and clarification steps work through the hosting agent's conversation with the operator.
- `install.sh` copies the skill to `$CONFIG_DIR/skills/ralph-config/SKILL.md`, respecting the same
  config-directory override as the other installed artifacts. Every install refreshes this
  central copy, not project copies.

### `ralph init`

Plain `ralph init` seeds the installed skill. No `--skills` flag is added. Target selection uses
existing directories at the workspace root, not the backend in the config or the invoking agent:

| Existing directories | Skill destinations |
|----------------------|--------------------|
| `.claude/` only | `.claude/skills/ralph-config/SKILL.md` |
| `.pi/` only | `.pi/skills/ralph-config/SKILL.md` |
| Both | Both native destinations |
| Neither | `.agents/skills/ralph-config/SKILL.md` |

- Init creates missing parents below the selected destinations. It does not create `.claude/`
  or `.pi/` merely to distribute the skill.
- Each destination receives the same shipped content. Existing skill files are preserved
  independently, including local edits. Init reports which files it creates or skips.
- A selected destination that cannot be created fails with a non-zero exit and an `Error:` on
  stderr naming the path. A missing installed source, when a copy is needed, also names that
  source and tells the operator to rerun the installer. Init does not claim the skill was seeded.
- Init adds narrow ignore entries for `.claude/skills/ralph-config/`,
  `.pi/skills/ralph-config/` and `.agents/skills/ralph-config/`. It does not ignore the whole agent
  directories, other skills, or agent settings. Repeated init does not duplicate ignore entries.
- If a fallback `.agents/skills/ralph-config/SKILL.md` exists and native destinations are now
  selected, init seeds or preserves the native copies as above and warns that the fallback
  remains and may cause duplicate discovery. It does not move, delete or rewrite any old copy.
- Init still does not create `ralph.yaml` without `--config`, invoke a model, assess a goal, or
  tune settings. `ralph init --config` retains its existing copy-and-preserve behaviour.
- `auto`'s normal init step gets the same skill seeding without invoking the skill or adding a
  tuning phase. Resume behaviour does not change.

### Invocation and goal

- The skill accepts goal text, one or more spec paths, or an unambiguous goal already established
  in the conversation. A current implementation plan can inform the assessment but is not
  required and does not override the requested goal.
- It reads the referenced specs, project instructions, relevant implementation and tests, and
  the effective config before recommending settings. It answers repository questions by
  inspection rather than asking the operator to supply facts the repository already holds.
- Missing or conflicting requirements that materially affect the allocation prompt a focused
  clarification. The skill does not silently choose among multiple plausible goals.
- It recommends settings for all five phases, even when one needs no change. The operator runs
  Ralph separately; the skill does not launch plan, build, review, fix, retro or `auto`.

### Complexity and allocation

The assessment assigns low, medium or high overall complexity and cites evidence from the goal
and repository. It considers:

- Requirement ambiguity and design decisions still open.
- Breadth of the change, coupling between components, and external integrations.
- Failure impact, including security, data loss and compatibility risks.
- Available tests, ease of verification, and unfamiliar implementation areas.

A short spec is not by itself low complexity; a long spec is not by itself high complexity. The
skill distinguishes implementation difficulty from planning uncertainty and review risk.

For each phase it explains why the chosen model and effort fit that phase's work. Stronger
planning should reduce downstream uncertainty; review should protect the quality gate; build
can exploit the resulting plan; fix should reliably close the findings. It need not allocate the
same effort to plan and review. A risky build can justify a stronger model, and a trivial goal can
justify using the same model across phases, provided the proposal explains the exception.

The skill does not treat effort labels as a portable measure of intelligence or cost across
models and providers. It does not claim numerical token savings, prices or total run costs
without evidence, and does not promise that higher effort guarantees a better outcome.

### Backend and model selection

- Resolve each phase's current backend and settings using Ralph's local/central/built-in
  precedence and inheritance rules. Being invoked inside pi does not make the Ralph backend pi.
- Preserve the resolved backend for every phase. For pi, preserve an established provider choice;
  if a choice is missing or ambiguous, ask rather than silently choosing one. A deliberate
  backend or provider migration is separate from this skill's tuning operation.
- For Claude Code, use supported Claude model identifiers, including the established `opus` and
  `sonnet` aliases where appropriate. Do not assume that every model accepts every Claude effort.
- For pi, inspect locally available model information rather than relying on a bundled table of
  release-specific IDs. Recommendations use provider-qualified model IDs. Infer stronger and
  cheaper candidates only when the available evidence supports the distinction; otherwise ask
  the operator to identify the intended tiers.
- Check effort names against the selected backend's accepted levels and available information
  about the selected model. In particular, Claude's `max` is not a pi effort level. The skill
  does not infer model support merely from Ralph accepting a backend-level effort name.
- Do not invent model IDs, use known-incompatible pairs, inspect or expose credential contents,
  modify authentication, or launch paid probe calls. A local catalog is not proof of account
  access or runtime support. When availability or compatibility remains uncertain, ask the
  operator to resolve or explicitly accept that uncertainty before finalizing the proposal.
- If a phase resolves to an unsupported backend, explain the limitation and stop without
  writing a partial configuration. The skill does not silently switch it to Claude or pi.

### Proposal and approval

Before any edit, show:

- The goal, complexity band, supporting evidence and material uncertainties.
- The config source and whether the operation would create `./ralph.yaml`.
- A before/after table for `plan`, `build`, `review`, `fix` and `retro`, with each phase's backend,
  model and effort. The before values are effective values, including inherited or built-in
  settings, not merely keys physically present in the file.
- A short reason for each phase's allocation and every exception to the left-shift pattern.
- Any accepted availability or compatibility uncertainty, and a reminder that CLI overrides can
  replace the proposed per-phase values. Uniform `-m` or `-e` flags on `auto` can defeat the
  allocation.

Ask for explicit approval of that proposal. Rejection, cancellation or no answer leaves the file
untouched. A changed recommendation needs approval of the revised proposal. A no-change result
is reported without rewriting the file.

### Writing `ralph.yaml`

- With an existing local file, preserve it as the base. Do not replace it with the central copy.
- Without one, base the proposed local file on the effective central config, preserving its
  content except for the approved phase settings. If no central config exists, use Ralph's
  built-in settings as the baseline; do not guess a missing template or alter global files.
- Write explicit `model` and `effort` choices for all five phases, adding missing phase sections
  and keys as needed. Keep `fix` independent of `build`. Do not change `defaults` to achieve a
  phase-specific choice.
- Every existing comment remains byte-for-byte unchanged, including inline comments and
  commented examples. Do not uncomment a commented example to set a value. Preserve unrelated
  values, ordering and formatting; add active keys without rewriting the surrounding document.
- Check that the proposed whole file is valid under Ralph's current config schema and resolves
  to the approved settings without invoking a model or starting a pipeline. A malformed input,
  unsupported YAML structure, missing validation dependency, or edit that cannot preserve the
  other settings and comments blocks writing with an explanation. The skill does not repair
  unrelated config errors or rewrite complex YAML silently.
- Before applying an approved change, check that its source config has not changed since the
  proposal. A changed source requires a refreshed proposal, not overwriting newer edits.
- A failed edit or validation leaves an existing local file unchanged and does not leave a
  partial new file. After success, summarize the changed phase settings and the path written.

### Artifact lifecycle

- Seeded skills are local, gitignored artifacts. They are not cycle output: `ralph clean` and
  `ralph archive` leave all skill copies in place, as they leave local prompt overrides.
- Reinstalling Ralph refreshes the installed source only. To refresh a project copy, remove that
  copy and rerun init; init's directory-selection rule still applies. Local edits are never
  automatically merged or overwritten.
- Duplicate copies can diverge. Init warns about a retained fallback as above; removing an
  obsolete copy is the operator's decision. No global agent skill or settings file changes.

## 4. Documentation

- `README.md`: describe the preparation workflow, goal inputs, supported tuning backends,
  approval gate, allocation principle, comment preservation and local-only writes. Include a
  Claude Code invocation (`/ralph-config`) and a pi invocation (`/skill:ralph-config`) with a
  spec path, followed by a separate Ralph run.
- Document init's destination table, narrow ignores, preserve-and-refresh behaviour, fallback
  warning and the fact that skill discovery depends on the host agent. An agent that does not
  discover `.agents/skills/` must be told to read that skill explicitly.
- The command reference and `ralph --help` state that plain init seeds the skill. The artifact
  reference distinguishes persistent local skill copies from cycle output.
- `AGENTS.md` stays a runbook: add only the shipped skill path to its repository map if needed.
  Behaviour and usage belong in the skill and user docs, not an expanded runbook.
- Earlier specs and the comments and defaults of `templates/config.yaml` remain unchanged.

## 5. Testing

### Installation and init

- Installation copies the shipped skill exactly, respects the config-directory override, and
  refreshes the installed copy on reinstall without modifying a project copy.
- Init fixtures cover all four rows of the destination table. Both native targets receive the
  same bytes when both agent directories exist. The fallback case creates no native directory.
- Existing skill files are preserved independently; a missing peer is still seeded. Repeated
  init creates no duplicate ignore entries and changes no existing copy.
- Init adds only the three skill-specific ignores, not ignores for whole agent directories or
  other skills. The repository's artifact-ignore coverage includes these entries.
- A retained fallback plus newly present native directories produces native copies and a warning
  without deleting or altering the fallback. Test a locally edited fallback.
- Missing installed source and obstructed destination fixtures fail with a path-naming stderr
  error when creation is needed; no success message claims a missing copy was created.
- Plain init seeds the skill without creating config or launching a model. Existing `--config`,
  `--prompts` and `auto` init tests continue to pass with the skill source installed in fixtures.
- Clean and archive preserve all three skill locations and their local edits.

### Skill contract

Deterministic tests check the shipped frontmatter and instructions: explicit invocation, the
approval gate, all five phases, complexity evidence, left-shift defaults with justified
exceptions, Claude/pi scope, local pi model discovery, uncertainty clarification, no paid
probes, comment preservation and local-only edits. They do not claim to prove model judgment.

### Agent evaluation scenarios

Exercise the skill separately from shell tests, without paid backend probes:

- A small, well-tested goal and a risky cross-cutting goal produce evidence-based assessments,
  phase-specific reasons and no mandatory preset lookup. A justified strong build is permitted.
- Ambiguous goals, unclear pi model tiers and uncertain model support trigger clarification
  rather than invented facts. A pi model is provider-qualified; pi never receives `max` effort.
- Rejection leaves all files untouched. Approval changes only phase model/effort settings. A
  revised proposal or concurrently changed source requires renewed approval.
- An existing config fixture includes inherited settings, inline comments, commented examples
  and unrelated tuning. Approved edits preserve them; inherited before values are reported
  correctly. Include a mixed Claude/pi configuration and an unsupported-backend case.
- A missing local config uses the central baseline; when both are missing it uses built-ins.
  Only the approved local file is created; no global file changes.
- Invalid YAML, an unrelated schema error, an unsafe-to-edit structure or failed validation
  leaves no partial write. A no-change recommendation does not rewrite the file.

## 6. Accepted risks

- **Recommendations are judgments.** The rubric cannot guarantee quality or lower total cost.
  Tests can check the skill contract, not every recommendation. Operator approval remains the
  decision point.
- **Local discovery is incomplete.** Catalogs and effort metadata can be stale or insufficient,
  and account access can fail at runtime. The skill asks about unresolved uncertainty; it does
  not buy certainty with probe calls.
- **Discovery varies by agent.** The `.agents/` fallback is portable storage, not a guarantee that
  every Claude Code version discovers it. Explicit loading remains available.
- **Copies age and diverge.** Project copies do not track reinstallations, and a later directory
  change can leave a duplicate fallback. Preservation wins over automatic migration.
- **Comment preservation limits edits.** A complex YAML file may need manual preparation before
  the skill can tune it safely. Refusal is preferable to silently rewriting it.

## 7. Out of scope

- Automatic tuning, a new pipeline phase, runtime adaptation, or automatic escalation on failure.
- Tuning Codex or Copilot, or changing a phase's backend or an established pi provider.
- Fixed model-release rankings, fixed complexity presets, paid availability probes, hard budget
  enforcement, or guaranteed savings.
- Changing iterations, loop sizing, push policy, metrics, verbosity, `extra_args`, config schema,
  CLI precedence, built-in defaults or the central config template.
- Agent settings management, global skill installation, symlink-based sharing, or automatic
  migration, merging or deletion of existing project skill copies.
