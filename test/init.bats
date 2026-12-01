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
    cmp "PROMPT_retro.md" "$RALPH_SHARE_DIR/prompts/retro.md"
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
    echo "defaults: {}" > "$RALPH_SHARE_DIR/templates/config.yaml"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ ! -f "ralph.yaml" ]]
}

@test "init --config copies the shipped config.yaml template to ralph.yaml" {
    echo "build: {backend: codex}" > "$RALPH_SHARE_DIR/templates/config.yaml"
    run "$RALPH" init --config
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Created: ralph.yaml"* ]]
    cmp "$RALPH_SHARE_DIR/templates/config.yaml" ralph.yaml
}

@test "init --config skips an existing ralph.yaml" {
    echo "build: {backend: codex}" > "$RALPH_SHARE_DIR/templates/config.yaml"
    echo "plan: {backend: pi}" > ralph.yaml
    run "$RALPH" init --config
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: ralph.yaml already exists"* ]]
    [[ "$(cat ralph.yaml)" == "plan: {backend: pi}" ]]
}

@test "init --config fails when the shipped config.yaml template is missing" {
    run "$RALPH" init --config
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/templates/config.yaml; set RALPH_SHARE_DIR"* ]]
    [[ "$output" != *"install.sh"* ]]
    [[ ! -f "ralph.yaml" ]]
}

@test "init --config fails over an existing ralph.yaml when the shipped template is missing" {
    echo "plan: {backend: pi}" > ralph.yaml
    run "$RALPH" init --config
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/templates/config.yaml; set RALPH_SHARE_DIR"* ]]
}

@test "init --prompts fails when the shipped prompts directory is missing" {
    rm -rf "$RALPH_SHARE_DIR/prompts"
    run "$RALPH" init --prompts
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/prompts; set RALPH_SHARE_DIR to the directory that holds prompts/, templates/ and container/."* ]]
    [[ "$output" != *"install.sh"* ]]
    [[ ! -f "PROMPT_plan.md" ]]
}

@test "init --prompts fails when a shipped prompt is missing" {
    rm "$RALPH_SHARE_DIR/prompts/retro.md"
    run "$RALPH" init --prompts
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/prompts/retro.md; set RALPH_SHARE_DIR"* ]]
    [[ ! -f "PROMPT_retro.md" ]]
}

@test "init --prompts keeps a local prompt when its shipped file is missing" {
    rm "$RALPH_SHARE_DIR/prompts/retro.md"
    echo "local retro" > PROMPT_retro.md
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Skipped: PROMPT_retro.md already exists"* ]]
}

@test "init warns and exits 0 when the PROGRESS.md template is missing" {
    rm "$RALPH_SHARE_DIR/templates/PROGRESS.md"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Warning: PROGRESS.md template not found at $RALPH_SHARE_DIR/templates; set RALPH_SHARE_DIR"* ]]
    [[ "$output" != *"install.sh"* ]]
    [[ ! -f "PROGRESS.md" ]]
}

@test "init warns and exits 0 when the IMPLEMENTATION_PLAN.md template is missing" {
    rm "$RALPH_SHARE_DIR/templates/IMPLEMENTATION_PLAN.md"
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Warning: IMPLEMENTATION_PLAN.md template not found at $RALPH_SHARE_DIR/templates; set RALPH_SHARE_DIR"* ]]
    [[ ! -f "IMPLEMENTATION_PLAN.md" ]]
}

@test "init --prompts deletes the prompt file when its shipped file cannot be read" {
    [[ "$(id -u)" -ne 0 ]] || skip "root reads a file at mode 000"
    chmod 000 "$RALPH_SHARE_DIR/prompts/build.md"
    run "$RALPH" init --prompts
    [[ "$status" -eq 1 ]]
    [[ ! -e "PROMPT_build.md" ]]
}

@test "init --config --prompts creates ralph.yaml and the prompts in one run" {
    echo "defaults: {}" > "$RALPH_SHARE_DIR/templates/config.yaml"
    run "$RALPH" init --config --prompts
    [[ "$status" -eq 0 ]]
    [[ -f "ralph.yaml" ]]
    [[ -f "PROMPT_plan.md" ]]
    [[ -f "PROMPT_build.md" ]]
    [[ -f "PROMPT_review.md" ]]
}

@test "init, init --prompts, init --config and plan --dry-run pass over a read-only share directory" {
    local share="$TEST_DIR/readonly-share"
    cp -R "$BATS_TEST_DIRNAME/../share/ralph" "$share"
    chmod -R a-w "$share"
    export RALPH_SHARE_DIR="$share"

    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    run "$RALPH" plan --dry-run -n 1 --yes -g "the goal"
    [[ "$status" -eq 0 ]]
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    # Last, because a ralph.yaml makes every later run need yq.
    run "$RALPH" init --config
    [[ "$status" -eq 0 ]]

    [[ -f PROGRESS.md && -f IMPLEMENTATION_PLAN.md && -f PROMPT_plan.md && -f ralph.yaml ]]
    run find . -path ./.git -prune -o -path ./readonly-share -prune -o -type f ! -perm -200 -print
    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
}

@test "the repository .gitignore holds every entry init adds" {
    cp "$BATS_TEST_DIRNAME/../.gitignore" .gitignore
    run "$RALPH" init
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Added to .gitignore:"* ]]
    cmp .gitignore "$BATS_TEST_DIRNAME/../.gitignore"
}
