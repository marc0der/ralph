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
