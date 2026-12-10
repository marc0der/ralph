#!/usr/bin/env bats

load test_helper

@test "archive moves artifacts to .ralph/<timestamp>/" {
    "$RALPH" init
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ ! -f "IMPLEMENTATION_PLAN.md" ]]
    [[ ! -f "PROGRESS.md" ]]
    [[ -d ".ralph" ]]
    local archive_dir
    archive_dir=$(find .ralph -mindepth 1 -maxdepth 1 -type d | head -1)
    [[ -f "${archive_dir}/IMPLEMENTATION_PLAN.md" ]]
    [[ -f "${archive_dir}/PROGRESS.md" ]]
}

@test "archive creates timestamped directory" {
    "$RALPH" init
    "$RALPH" archive
    local dir_count
    dir_count=$(find .ralph -mindepth 1 -maxdepth 1 -type d | wc -l)
    [[ "$dir_count" -eq 1 ]]
    # Directory name should match YYYYMMDD-HHMMSS pattern
    local dir_name
    dir_name=$(basename "$(find .ralph -mindepth 1 -maxdepth 1 -type d)")
    [[ "$dir_name" =~ ^[0-9]{8}-[0-9]{6}$ ]]
}

@test "archive handles nothing to archive" {
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Nothing to archive."* ]]
}

@test "archive reports moved files" {
    "$RALPH" init
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Archived: IMPLEMENTATION_PLAN.md"* ]]
    [[ "$output" == *"Archived: PROGRESS.md"* ]]
}

@test "archive preserves local prompt templates" {
    "$RALPH" init --prompts
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ -f "PROMPT_plan.md" ]]
    [[ -f "PROMPT_build.md" ]]
}

@test "archive leaves ralph.yaml in place" {
    "$RALPH" init
    echo "defaults: {}" > ralph.yaml
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ "$(cat ralph.yaml)" == "defaults: {}" ]]
    [[ "$output" != *"ralph.yaml"* ]]
    run find .ralph -name ralph.yaml
    [[ -z "$output" ]]
}

@test "archive moves .ralph/feature-branch with the cycle" {
    mkdir -p .ralph
    echo "feat/checkout-flow" > .ralph/feature-branch
    run "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ ! -e ".ralph/feature-branch" ]]
    [[ "$(cat .ralph/[0-9]*-[0-9]*/feature-branch)" == "feat/checkout-flow" ]]
}
