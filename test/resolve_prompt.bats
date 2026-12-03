#!/usr/bin/env bats

load test_helper

# resolve_prompt is not directly callable, so we source ralph and call it
# We need to prevent ralph from executing its main dispatch
resolve() {
    (
        export RALPH_SHARE_DIR
        # Source only the functions by stopping before main dispatch
        eval "$(sed '/^# Main dispatch/,$d' "$RALPH")"
        resolve_prompt "$1"
    )
}

@test "resolve_prompt prefers local PROMPT_<mode>.md" {
    echo "local plan" > PROMPT_plan.md
    run resolve plan
    [[ "$status" -eq 0 ]]
    [[ "$output" == "PROMPT_plan.md" ]]
}

@test "resolve_prompt falls back to installed default" {
    run resolve plan
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"prompts/plan.md" ]]
}

@test "resolve_prompt errors when no prompt found" {
    rm -rf "$RALPH_SHARE_DIR/prompts"
    run resolve plan
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/prompts/plan.md; set RALPH_SHARE_DIR"* ]]
    [[ "$output" != *"install.sh"* ]]
}

@test "plan over a missing prompts directory prints the share error to stderr" {
    "$RALPH" init
    rm -rf "$RALPH_SHARE_DIR/prompts"
    run --separate-stderr "$RALPH" plan --dry-run -n 1 -g goal
    [[ "$status" -eq 1 ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: ralph cannot find $RALPH_SHARE_DIR/prompts/plan.md"* ]]
}

@test "resolve_prompt works for build mode" {
    run resolve build
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"prompts/build.md" ]]
}

@test "resolve_prompt local file takes priority over default" {
    echo "local build" > PROMPT_build.md
    run resolve build
    [[ "$status" -eq 0 ]]
    [[ "$output" == "PROMPT_build.md" ]]
}

@test "resolve_prompt works for review mode" {
    run resolve review
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"prompts/review.md" ]]
}

@test "resolve_prompt local file takes priority over default for review" {
    echo "local review" > PROMPT_review.md
    run resolve review
    [[ "$status" -eq 0 ]]
    [[ "$output" == "PROMPT_review.md" ]]
}

@test "resolve_prompt errors when no review prompt found" {
    rm -rf "$RALPH_SHARE_DIR/prompts"
    run resolve review
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/prompts/review.md; set RALPH_SHARE_DIR"* ]]
}
