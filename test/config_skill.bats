#!/usr/bin/env bats

load test_helper

SKILL="$BATS_TEST_DIRNAME/../skills/ralph-config/SKILL.md"

@test "skill frontmatter names the skill and disables model invocation" {
    [[ "$(sed -n 1p "$SKILL")" == "---" ]]
    local frontmatter
    frontmatter="$(sed -n '2,/^---$/p' "$SKILL")"
    grep -qxF 'name: ralph-config' <<< "$frontmatter"
    grep -qxF 'disable-model-invocation: true' <<< "$frontmatter"
    grep -q '^description: .*model.*effort' "$SKILL"
}

@test "skill rules require explicit invocation and approval before edits" {
    grep -qF '## Rules' "$SKILL"
    grep -qF 'The operator invokes this skill explicitly. Never start it on your own.' "$SKILL"
    grep -qF 'Invocation alone does not authorize an edit. Show a proposal and wait for explicit approval before any edit.' "$SKILL"
}

@test "skill rules forbid Ralph passes except the dry-run check" {
    grep -qF "Never run a Ralph pass or \`ralph auto\`. The one exception is the \`--dry-run\` check of a proposed file." "$SKILL"
}

@test "skill rules limit edits to phase model and effort in ralph.yaml" {
    grep -qF "Edit only \`model\` and \`effort\` under \`plan\`, \`build\`, \`review\`, \`fix\` and \`retro\` in \`./ralph.yaml\`." "$SKILL"
    grep -qF 'Never change the central config, a comment, or any unrelated setting.' "$SKILL"
}

@test "skill goal section accepts goal text, spec paths or a conversation goal" {
    grep -qF '## 1. Establish the goal' "$SKILL"
    grep -qF 'Accept goal text, one or more spec paths, or one clear goal already established in the conversation.' "$SKILL"
    grep -qF 'Answer repository questions by inspection.' "$SKILL"
}

@test "skill goal section asks one question on competing or missing requirements" {
    grep -qF 'Ask one focused question when goals compete, or when a missing or conflicting requirement changes the allocation.' "$SKILL"
    grep -qF "Treat \`IMPLEMENTATION_PLAN.md\` as optional context. It never overrides the requested goal." "$SKILL"
}

@test "skill goal section reads the evidence and never chooses silently" {
    grep -qF 'Read the referenced specs, the project instructions, the relevant code and tests, and the effective config.' "$SKILL"
    grep -qF 'Never choose silently between plausible goals.' "$SKILL"
}

@test "install.sh copies the skill to the central config directory only" {
    mkdir -p "$TEST_DIR/home"
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skills:     $RALPH_CONFIG_DIR/skills/"* ]]
    cmp "$SKILL" "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e "$TEST_DIR/home/.config/ralph" ]]
    [[ -z "$(find "$TEST_DIR/home" -name SKILL.md)" ]]
}

@test "install.sh refreshes a stale installed skill" {
    mkdir -p "$TEST_DIR/home" "$RALPH_CONFIG_DIR/skills/ralph-config"
    echo "stale" > "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    cmp "$SKILL" "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
}

@test "install.sh leaves a project skill copy unchanged" {
    local dir
    mkdir -p "$TEST_DIR/home"
    for dir in .claude .pi .agents; do
        mkdir -p "$dir/skills/ralph-config"
        echo "local edit in $dir" > "$dir/skills/ralph-config/SKILL.md"
    done
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    for dir in .claude .pi .agents; do
        [[ "$(cat "$dir/skills/ralph-config/SKILL.md")" == "local edit in $dir" ]]
    done
}

@test "skill settings section names the resolution order and inheritance" {
    grep -qF '## 2. Resolve the current settings' "$SKILL"
    grep -qF "Resolve each of the five phases to an effective backend, \`model\` and \`effort\` before you recommend anything." "$SKILL"
    grep -qF "Read \`./ralph.yaml\` first, then \`\${RALPH_CONFIG_DIR:-\$HOME/.config/ralph}/config.yaml\`, then use the built-in settings." "$SKILL"
    grep -qF "Read the winning file whole. A phase inherits each missing key from \`defaults\`, key by key." "$SKILL"
    grep -qF "A phase with a different backend than \`defaults\` inherits no \`model\` or \`effort\`." "$SKILL"
}

@test "skill settings section states the implicit claude backend and built-in fallback" {
    grep -qF "When \`defaults\` sets no \`backend\`, the \`defaults\` backend is \`claude\`." "$SKILL"
    grep -qF "A \`model\` or \`effort\` that the phase neither sets nor inherits takes the built-in value of that phase for its backend." "$SKILL"
    grep -qF 'This built-in fallback applies also when a config file wins.' "$SKILL"
    grep -qF "The built-in \`model\` is the \`BACKEND_PHASE_DEFAULTS\` entry of the phase, else \`BACKEND_DEFAULT_MODEL\`." "$SKILL"
    grep -qF "The built-in \`effort\` is the \`BACKEND_PHASE_DEFAULTS\` entry of the phase, else none: Ralph passes no effort and the backend CLI uses its own default." "$SKILL"
}

@test "skill settings section reads built-ins and leaves the backend to Ralph" {
    grep -qF "Read the built-in values from \`BACKEND_PHASE_DEFAULTS\` and \`BACKEND_DEFAULT_MODEL\` in the installed \`ralph\`." "$SKILL"
    grep -qF 'The host agent does not decide the Ralph backend. Running inside pi does not make the Ralph backend pi.' "$SKILL"
}

@test "skill settings section stops on codex and copilot phases" {
    grep -qF "When a phase resolves to \`codex\` or \`copilot\`, stop without a write. Explain that this skill tunes only \`claude\` and \`pi\`." "$SKILL"
}

@test "skill assessment section assigns a band from inspected evidence" {
    grep -qF '## 3. Assess complexity' "$SKILL"
    grep -qF 'Inspect the goal, the specs, the project instructions, the code and the tests. Ask nothing they answer.' "$SKILL"
    grep -qF "Assign overall complexity \`low\`, \`medium\` or \`high\`. Cite evidence from the goal and the repository." "$SKILL"
}

@test "skill assessment section lists the four factor groups" {
    grep -qF 'Weigh requirement ambiguity and open design decisions.' "$SKILL"
    grep -qF 'Weigh the breadth of the change, coupling between components, and external integrations.' "$SKILL"
    grep -qF 'Weigh failure impact, including security, data loss and compatibility risks.' "$SKILL"
    grep -qF 'Weigh available tests, ease of verification, and unfamiliar implementation areas.' "$SKILL"
}

@test "skill assessment section sets no band by length and separates three risks" {
    grep -qF 'Length alone sets no band. A short spec is not low complexity by itself. A long spec is not high complexity by itself.' "$SKILL"
    grep -qF 'Separate implementation difficulty, planning uncertainty and review risk. Each can differ from the overall band.' "$SKILL"
}

@test "skill allocation section orders phases from stronger to economical" {
    grep -qF '## 4. Allocate models and effort' "$SKILL"
    grep -qF "Give \`plan\` and \`review\` the stronger settings. Stronger planning reduces downstream uncertainty. Review protects the quality gate." "$SKILL"
    grep -qF "Give \`build\` a cheaper setting that exploits the plan." "$SKILL"
    grep -qF "Give \`fix\` settings above \`build\`. Fix must close the findings reliably." "$SKILL"
    grep -qF "Give \`retro\` an economical setting." "$SKILL"
    grep -qF 'Plan and review need not share the same effort.' "$SKILL"
}

@test "skill allocation section requires a reason per exception and counts build passes" {
    grep -qF 'State a goal-specific reason for every exception. A risky build can justify a stronger model. A trivial goal can justify one model for all phases.' "$SKILL"
    grep -qF 'Count repeated build passes in the cost of a build setting.' "$SKILL"
}

@test "skill allocation section forbids tables, cost figures and guarantees" {
    grep -qF 'Never use a preset table, a cost figure, a numerical token saving or a total run cost without evidence.' "$SKILL"
    grep -qF 'Never treat effort labels as a portable measure of intelligence or cost across models and providers.' "$SKILL"
    grep -qF 'Never promise that higher effort guarantees a better outcome.' "$SKILL"
}

@test "skill model section keeps the backend and sets claude models" {
    grep -qF '## 5. Choose models and effort levels' "$SKILL"
    grep -qF 'Keep the resolved backend of every phase. Never change a backend.' "$SKILL"
    grep -qF "For \`claude\`, use \`opus\`, \`sonnet\` or another supported Claude model ID. Accepted efforts vary by model." "$SKILL"
}

@test "skill model section discovers pi models locally and bounds pi efforts" {
    grep -qF "For \`pi\`, list the local models with \`pi --list-models\`. Write each model as a \`provider/model\` ID." "$SKILL"
    grep -qF "For \`pi\`, allow the efforts \`off\`, \`minimal\`, \`low\`, \`medium\`, \`high\` and \`xhigh\`. Never write \`max\`. Check the \`thinking\` column for the model." "$SKILL"
}

@test "skill model section states the limits of the pi effort evidence" {
    grep -qF "The \`thinking\` column shows only \`yes\` or \`no\`." "$SKILL"
    grep -qF "It does not prove support for a level such as \`xhigh\`." "$SKILL"
    grep -qF "Exit 0 from the \`--dry-run\` check proves only that Ralph accepts the level name." "$SKILL"
    grep -qF 'An unconfirmed level is a doubt the operator resolves or accepts.' "$SKILL"
}

@test "skill model section keeps the pi provider and asks on unclear tiers" {
    grep -qF "Keep the provider of each \`pi\` phase. Ask the operator when a provider or the stronger and cheaper tiers are unclear." "$SKILL"
}

@test "skill model section forbids invented IDs, auth, credentials and paid probes" {
    grep -qF 'Never invent a model ID. Never write a known-incompatible model and effort pair.' "$SKILL"
    grep -qF "Never run a \`pi auth\` command, read a credential, or make a paid probe call." "$SKILL"
}

@test "skill model section treats a catalog as no proof of access" {
    grep -qF 'A model catalog proves no account access and no runtime support. Ask the operator to resolve the doubt or accept it.' "$SKILL"
}

@test "skill proposal section lists what the proposal shows" {
    grep -qF '## 6. Propose and wait for approval' "$SKILL"
    grep -qF 'Show the goal, the complexity band, the supporting evidence, and the material uncertainties.' "$SKILL"
    grep -qF "Show the config source and whether the write creates \`./ralph.yaml\`." "$SKILL"
}

@test "skill proposal section shows an effective before and after table for five phases" {
    grep -qF "Show a before and after table of backend, \`model\` and \`effort\` for \`plan\`, \`build\`, \`review\`, \`fix\` and \`retro\`." "$SKILL"
    grep -qF 'The before values are the effective values, including inherited and built-in values, not only the keys in the file.' "$SKILL"
}

@test "skill proposal section gives reasons and shows accepted uncertainty" {
    grep -qF 'Give a short reason for every phase and for every exception to the left-shift pattern.' "$SKILL"
    grep -qF 'Show every accepted availability or compatibility uncertainty.' "$SKILL"
}

@test "skill proposal section warns that CLI overrides replace phase values" {
    grep -qF "Warn that \`-m\` or \`-e\` on \`ralph auto\` replaces every per-phase value and defeats the allocation." "$SKILL"
}

@test "skill proposal section writes nothing without approval" {
    grep -qF 'Ask for explicit approval of the proposal. Rejection, silence or no change writes nothing. A revised proposal needs new approval.' "$SKILL"
}

@test "skill edit section picks the base file in order" {
    grep -qF '## 7. Edit ralph.yaml' "$SKILL"
    grep -qF "Base the edit on \`./ralph.yaml\`. Without it, base the edit on the central config, then on the built-in settings." "$SKILL"
}

@test "skill edit section writes all five phases and leaves defaults alone" {
    grep -qF "Write explicit \`model\` and \`effort\` in all five phase sections. Add each missing section and key." "$SKILL"
    grep -qF "Never change \`defaults\`. Keep \`fix\` independent of \`build\`." "$SKILL"
}

@test "skill edit section edits text and forbids re-serialising" {
    grep -qF "Edit the file lines as text. Never run \`yq -i\`, and never re-serialise the file." "$SKILL"
}

@test "skill edit section keeps comments byte for byte" {
    grep -qF 'Keep every comment byte for byte, including inline comments. Never uncomment a commented example.' "$SKILL"
}

@test "skill edit section refuses unsafe YAML structures" {
    grep -qF 'Refuse a flow-style phase section, an anchor, an alias, a tag or multiple documents. Explain the refusal and stop.' "$SKILL"
}

@test "skill validation section checks the proposed file in a temporary repository" {
    grep -qF '## 8. Validate the proposed file' "$SKILL"
    grep -qF "Build a \`mktemp -d\` git repository that holds the proposed \`ralph.yaml\` and an \`IMPLEMENTATION_PLAN.md\`." "$SKILL"
    grep -qF "Require exit 0 from \`ralph plan --dry-run -y -g ralph-config-check\` in that repository." "$SKILL"
}

@test "skill validation section matches phase settings to the approval" {
    grep -qF "Read each phase \`model\` and \`effort\` from the proposed file with \`yq\`. Require a match with the approved proposal." "$SKILL"
}

@test "skill validation section stops when a tool is missing" {
    grep -qF "Stop without a write when \`ralph\` or mikefarah \`yq\` v4 is missing." "$SKILL"
}

@test "skill validation section limits the diff and forbids repair" {
    grep -qF "Require a \`diff\` from the base that touches only \`model\`, \`effort\` and new phase lines." "$SKILL"
    grep -qF 'A failed check stops without a write or a repair.' "$SKILL"
}

@test "skill write section checks the source cksum before writing" {
    grep -qF '## 9. Write the file' "$SKILL"
    grep -qF "Record the \`cksum\` of the source config with the proposal. Compare it before the write. Refresh the proposal when the source has changed, and never overwrite newer edits." "$SKILL"
}

@test "skill write section refuses to create a ralph.yaml that appeared" {
    grep -qF "When the proposal creates \`./ralph.yaml\`, require \`./ralph.yaml\` to be still absent before the \`mv\`." "$SKILL"
    grep -qF "When \`./ralph.yaml\` now exists, refresh the proposal and write nothing." "$SKILL"
}

@test "skill write section moves a temporary file into place" {
    grep -qF "Write the validated content to a temporary file beside \`./ralph.yaml\`." "$SKILL"
    grep -qF "Move the temporary file over \`./ralph.yaml\` with \`mv\`." "$SKILL"
}

@test "skill write section cleans up on failure and summarises on success" {
    grep -qF "On any failure, remove the temporary file and leave \`./ralph.yaml\` unchanged." "$SKILL"
    grep -qF 'Summarise the changed phase settings and the path written.' "$SKILL"
}

@test "fixture configs that ralph accepts load without error" {
    require_yq_or_skip
    local fixture
    for fixture in existing mixed unsupported unsafe; do
        run ralph_fn require_valid_config "$BATS_TEST_DIRNAME/fixtures/ralph-config/$fixture.yaml"
        [[ "$status" -eq 0 ]] || { echo "$fixture: $output"; return 1; }
    done
}

@test "fixture configs with bad YAML or an unknown key are rejected" {
    require_yq_or_skip
    run ralph_fn require_valid_config "$BATS_TEST_DIRNAME/fixtures/ralph-config/invalid.yaml"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"is not valid YAML"* ]]
    run ralph_fn require_valid_config "$BATS_TEST_DIRNAME/fixtures/ralph-config/schema-error.yaml"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"build.max_tokens is not a known key."* ]]
}

@test "scenario guide has an entry for each evaluation scenario" {
    local guide="$BATS_TEST_DIRNAME/fixtures/ralph-config/SCENARIOS.md"
    [[ "$(grep -c '^## ' "$guide")" -eq 6 ]]
    local fixture
    for fixture in existing mixed unsupported unsafe invalid schema-error; do
        grep -qF "$fixture.yaml" "$guide"
    done
}
