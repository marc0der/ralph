#!/usr/bin/env bats

load test_helper

SKILL="$BATS_TEST_DIRNAME/../skills/ralph-config/SKILL.md"

@test "skill frontmatter names the skill and disables model invocation" {
    [[ "$(sed -n 1p "$SKILL")" == "---" ]]
    grep -qxF 'name: ralph-config' "$SKILL"
    [[ "$(grep -cx 'disable-model-invocation: true' "$SKILL")" -eq 1 ]]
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

@test "install.sh copies the skill to the central config directory only" {
    mkdir -p "$TEST_DIR/home"
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skills:     $RALPH_CONFIG_DIR/skills/"* ]]
    cmp "$SKILL" "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e "$TEST_DIR/home/.config/ralph" ]]
}

@test "install.sh refreshes a stale installed skill" {
    mkdir -p "$TEST_DIR/home" "$RALPH_CONFIG_DIR/skills/ralph-config"
    echo "stale" > "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    cmp "$SKILL" "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
}

@test "install.sh leaves a project skill copy unchanged" {
    mkdir -p "$TEST_DIR/home" .claude/skills/ralph-config
    echo "local edit" > .claude/skills/ralph-config/SKILL.md
    HOME="$TEST_DIR/home" RALPH_BIN_DIR="$TEST_DIR/install-bin" run "$BATS_TEST_DIRNAME/../install.sh"
    [[ "$status" -eq 0 ]]
    [[ "$(cat .claude/skills/ralph-config/SKILL.md)" == "local edit" ]]
}

@test "skill settings section names the resolution order and inheritance" {
    grep -qF '## 2. Resolve the current settings' "$SKILL"
    grep -qF "Resolve each of the five phases to an effective backend, \`model\` and \`effort\` before you recommend anything." "$SKILL"
    grep -qF "Read \`./ralph.yaml\` first, then \`\${RALPH_CONFIG_DIR:-\$HOME/.config/ralph}/config.yaml\`, then use the built-in settings." "$SKILL"
    grep -qF "Read the winning file whole. A phase inherits each missing key from \`defaults\`, key by key." "$SKILL"
    grep -qF "A phase with a different backend than \`defaults\` inherits no \`model\` or \`effort\`." "$SKILL"
}

@test "skill settings section reads built-ins and leaves the backend to Ralph" {
    grep -qF "Read the built-in values from \`BACKEND_PHASE_DEFAULTS\` and \`BACKEND_DEFAULT_MODEL\` in the installed \`ralph\`." "$SKILL"
    grep -qF 'The host agent does not decide the Ralph backend. Running inside pi does not make the Ralph backend pi.' "$SKILL"
}

@test "skill settings section stops on codex and copilot phases" {
    grep -qF "When a phase resolves to \`codex\` or \`copilot\`, stop without a write. Explain that this skill tunes only \`claude\` and \`pi\`." "$SKILL"
}
