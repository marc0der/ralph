#!/usr/bin/env bats

load test_helper

@test "init creates PROGRESS.md" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ -f "PROGRESS.md" ]]
}

@test "init creates IMPLEMENTATION_PLAN.md" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ -f "IMPLEMENTATION_PLAN.md" ]]
}

@test "init creates specs/ directory" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ -d "specs" ]]
}

@test "init creates .gitignore when it does not exist" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ -f ".gitignore" ]]
    grep -qxF "IMPLEMENTATION_PLAN.md" .gitignore
    grep -qxF "PROGRESS.md" .gitignore
    grep -qxF ".ralph/" .gitignore
    grep -qxF "PROMPT_plan.md" .gitignore
    grep -qxF "PROMPT_build.md" .gitignore
    grep -qxF "PROMPT_review.md" .gitignore
    grep -qxF "PROMPT_retro.md" .gitignore
}

@test "init adds entries to existing .gitignore" {
    create_gitignore "node_modules"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    grep -qxF "IMPLEMENTATION_PLAN.md" .gitignore
    grep -qxF "PROGRESS.md" .gitignore
    grep -qxF ".ralph/" .gitignore
    grep -qxF "PROMPT_plan.md" .gitignore
    grep -qxF "PROMPT_build.md" .gitignore
}

@test "init does not duplicate .gitignore entries on second run" {
    create_gitignore "node_modules"
    "$RALPH" init
    "$RALPH" init
    local count
    count=$(grep -cxF "IMPLEMENTATION_PLAN.md" .gitignore)
    [[ "$count" -eq 1 ]]
}

@test "init handles .gitignore without trailing newline" {
    printf "node_modules" > .gitignore
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    # First gitignore entry should be on its own line, not concatenated
    run ! grep -q "node_modulesIMPLEMENTATION_PLAN.md" .gitignore
    grep -qxF "node_modules" .gitignore
    grep -qxF "IMPLEMENTATION_PLAN.md" .gitignore
}

@test "init is idempotent — second run skips existing artifacts" {
    "$RALPH" init
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: PROGRESS.md already exists"* ]]
    [[ "$output" == *"Skipped: IMPLEMENTATION_PLAN.md already exists"* ]]
    [[ "$output" == *"Skipped: specs/ already exists"* ]]
}

@test "init --prompts copies prompt templates" {
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    [[ -f "PROMPT_plan.md" ]]
    [[ -f "PROMPT_build.md" ]]
    [[ -f "PROMPT_review.md" ]]
    [[ -f "PROMPT_retro.md" ]]
    cmp "PROMPT_retro.md" "$RALPH_CONFIG_DIR/prompts/retro.md"
}

@test "init without --prompts does not create prompt files" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ ! -f "PROMPT_plan.md" ]]
    [[ ! -f "PROMPT_build.md" ]]
}

@test "init adds ralph.yaml to .gitignore" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    grep -qxF "ralph.yaml" .gitignore
}

@test "init without --config does not create ralph.yaml" {
    echo "defaults: {}" > "$RALPH_CONFIG_DIR/config.yaml"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ ! -f "ralph.yaml" ]]
}

@test "init --config copies the central config.yaml to ralph.yaml" {
    echo "build: {backend: codex}" > "$RALPH_CONFIG_DIR/config.yaml"
    run "$RALPH" init --config
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Created: ralph.yaml"* ]]
    cmp "$RALPH_CONFIG_DIR/config.yaml" ralph.yaml
}

@test "init --config skips an existing ralph.yaml" {
    echo "build: {backend: codex}" > "$RALPH_CONFIG_DIR/config.yaml"
    echo "plan: {backend: pi}" > ralph.yaml
    run "$RALPH" init --config
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: ralph.yaml already exists"* ]]
    [[ "$(cat ralph.yaml)" == "plan: {backend: pi}" ]]
}

@test "init --config fails when the central config.yaml is missing" {
    run "$RALPH" init --config
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph config not found at $RALPH_CONFIG_DIR/config.yaml"* ]]
    [[ "$output" == *"Run the installer first: ./install.sh"* ]]
    [[ ! -f "ralph.yaml" ]]
}

@test "init --config --prompts creates ralph.yaml and the prompts in one run" {
    echo "defaults: {}" > "$RALPH_CONFIG_DIR/config.yaml"
    run "$RALPH" init --config --prompts
    [[ "$status" -eq 0 ]]
    [[ -f "ralph.yaml" ]]
    [[ -f "PROMPT_plan.md" ]]
    [[ -f "PROMPT_build.md" ]]
    [[ -f "PROMPT_review.md" ]]
}

@test "the repository .gitignore holds every entry init adds" {
    cp "$BATS_TEST_DIRNAME/../.gitignore" .gitignore
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Added to .gitignore:"* ]]
    cmp .gitignore "$BATS_TEST_DIRNAME/../.gitignore"
}

@test "init ignores the three ralph-config skill copies" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    grep -qxF ".claude/skills/ralph-config/" .gitignore
    grep -qxF ".pi/skills/ralph-config/" .gitignore
    grep -qxF ".agents/skills/ralph-config/" .gitignore
}

@test "init does not ignore whole agent directories" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$(grep -cxF '.claude/' .gitignore)" -eq 0 ]]
    [[ "$(grep -cxF '.pi/' .gitignore)" -eq 0 ]]
    [[ "$(grep -cxF '.agents/' .gitignore)" -eq 0 ]]
    local path
    for path in .claude/settings.json .pi/settings.json \
        .claude/skills/other/SKILL.md .pi/skills/other/SKILL.md .agents/skills/other/SKILL.md; do
        run git check-ignore -q "$path"
        [[ "$status" -eq 1 ]]
    done
}

@test "init twice leaves one entry per ralph-config skill ignore" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$(grep -cxF '.claude/skills/ralph-config/' .gitignore)" -eq 1 ]]
    [[ "$(grep -cxF '.pi/skills/ralph-config/' .gitignore)" -eq 1 ]]
    [[ "$(grep -cxF '.agents/skills/ralph-config/' .gitignore)" -eq 1 ]]
}

@test "init seeds the skill into .claude when only .claude exists" {
    mkdir .claude
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Created: .claude/skills/ralph-config/SKILL.md"* ]]
    cmp .claude/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e .pi ]]
    [[ ! -e .agents ]]
}

@test "init seeds the skill into .pi when only .pi exists" {
    mkdir .pi
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    cmp .pi/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e .claude ]]
    [[ ! -e .agents ]]
}

@test "init seeds both native destinations with the same bytes" {
    mkdir .claude .pi
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    cmp .claude/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    cmp .pi/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e .agents ]]
}

@test "init seeds .agents and creates no native directory when neither exists" {
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    cmp .agents/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ ! -e .claude ]]
    [[ ! -e .pi ]]
}

@test "init keeps an edited skill copy and reports it skipped" {
    mkdir .claude
    mkdir -p .claude/skills/ralph-config
    echo "local edit" > .claude/skills/ralph-config/SKILL.md
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: .claude/skills/ralph-config/SKILL.md already exists"* ]]
    [[ "$(cat .claude/skills/ralph-config/SKILL.md)" == "local edit" ]]
}

@test "init keeps an edited skill copy older than the installed skill" {
    mkdir -p .claude/skills/ralph-config
    echo "local edit" > .claude/skills/ralph-config/SKILL.md
    touch -t 200001010000 .claude/skills/ralph-config/SKILL.md
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: .claude/skills/ralph-config/SKILL.md already exists"* ]]
    [[ "$(cat .claude/skills/ralph-config/SKILL.md)" == "local edit" ]]
}

@test "init seeds a missing peer beside an edited copy" {
    mkdir .claude .pi
    mkdir -p .claude/skills/ralph-config
    echo "local edit" > .claude/skills/ralph-config/SKILL.md
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$(cat .claude/skills/ralph-config/SKILL.md)" == "local edit" ]]
    cmp .pi/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
}

@test "init fails naming the source when the installed skill is missing" {
    rm "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == *"Error: ralph-config skill not found at $RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"* ]]
    [[ "$stderr" == *"Rerun the installer: ./install.sh"* ]]
    [[ "$output" != *"Created: .agents/skills/ralph-config/SKILL.md"* ]]
}

@test "init skips an existing skill copy when the installed skill is missing" {
    mkdir -p .claude/skills/ralph-config
    echo "local edit" > .claude/skills/ralph-config/SKILL.md
    rm "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: .claude/skills/ralph-config/SKILL.md already exists"* ]]
}

@test "init fails naming the destination when it cannot be created" {
    mkdir .claude
    echo "not a directory" > .claude/skills
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == *"Error: cannot create .claude/skills/ralph-config/SKILL.md"* ]]
    [[ "$output" != *"Created: .claude/skills/ralph-config/SKILL.md"* ]]
}

@test "init fails when the skill destination is a directory" {
    mkdir -p .claude/skills/ralph-config/SKILL.md
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == *"Error: cannot create .claude/skills/ralph-config/SKILL.md"* ]]
    [[ "$output" != *"Created: .claude/skills/ralph-config/SKILL.md"* ]]
    [[ ! -e .claude/skills/ralph-config/SKILL.md/SKILL.md ]]
}

@test "init fails when the skill directory is not writable" {
    [[ "$(id -u)" -ne 0 ]] || skip "root writes into a directory at mode 555"
    mkdir -p .claude/skills/ralph-config
    chmod 555 .claude/skills/ralph-config
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == *"Error: cannot create .claude/skills/ralph-config/SKILL.md"* ]]
    [[ "$output" != *"Created: .claude/skills/ralph-config/SKILL.md"* ]]
}

@test "init fails when a scaffold target is a directory" {
    mkdir PROGRESS.md
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == *"Error: cannot create PROGRESS.md"* ]]
    [[ "$output" != *"Created: PROGRESS.md"* ]]
    [[ ! -e PROGRESS.md/PROGRESS.md ]]
}

@test "init warns about a kept fallback copy when a native directory is selected" {
    mkdir .claude
    mkdir -p .agents/skills/ralph-config
    echo "local edit" > .agents/skills/ralph-config/SKILL.md
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 0 ]]
    cmp .claude/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ "$stderr" == *"Warning: .agents/skills/ralph-config/SKILL.md remains; an agent may discover ralph-config twice."* ]]
    [[ "$(cat .agents/skills/ralph-config/SKILL.md)" == "local edit" ]]
}

@test "init warns about a kept fallback copy when .pi is selected" {
    mkdir .pi
    mkdir -p .agents/skills/ralph-config
    echo "local edit" > .agents/skills/ralph-config/SKILL.md
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 0 ]]
    cmp .pi/skills/ralph-config/SKILL.md "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"
    [[ "$stderr" == *"Warning: .agents/skills/ralph-config/SKILL.md remains; an agent may discover ralph-config twice."* ]]
    [[ "$(cat .agents/skills/ralph-config/SKILL.md)" == "local edit" ]]
}

@test "init prints no fallback warning when only the fallback copy exists" {
    mkdir -p .agents/skills/ralph-config
    echo "local edit" > .agents/skills/ralph-config/SKILL.md
    run --separate-stderr "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"discover ralph-config twice"* ]]
}
