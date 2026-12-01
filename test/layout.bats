#!/usr/bin/env bats

load test_helper

# The share directory lookup of specs/030-install-layout.md §3.2. setup exports
# RALPH_SHARE_DIR so every other test skips the lookup; these tests unset it.

setup_file() {
    CHECKOUT="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
    export CHECKOUT
}

# Helper: print a link target that reaches $1 from directory $2 through relative
# components only. It climbs to the root, then descends.
relative_target() {
    local target="$1" climb="" rest
    rest="$(cd -P "$2" && pwd)"
    rest="${rest#/}"
    while [[ -n "$rest" ]]; do
        climb+="../"
        if [[ "$rest" == */* ]]; then
            rest="${rest#*/}"
        else
            rest=""
        fi
    done
    printf '%s%s\n' "$climb" "${target#/}"
}

@test "with RALPH_SHARE_DIR unset, bin/ralph finds share/ralph/prompts in the checkout" {
    unset RALPH_SHARE_DIR
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
    cmp PROMPT_retro.md "$CHECKOUT/share/ralph/prompts/retro.md"
}

@test "an absolute symlink to bin/ralph finds the share directory of the checkout" {
    unset RALPH_SHARE_DIR
    mkdir "$TEST_DIR/links"
    ln -s "$CHECKOUT/bin/ralph" "$TEST_DIR/links/ralph"
    run "$TEST_DIR/links/ralph" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
}

@test "a relative symlink to bin/ralph finds the share directory of the checkout" {
    unset RALPH_SHARE_DIR
    mkdir "$TEST_DIR/links"
    local target
    target="$(relative_target "$CHECKOUT/bin/ralph" "$TEST_DIR/links")"
    [[ "$target" == ../* ]]
    ln -s "$target" "$TEST_DIR/links/ralph"
    # A working directory deeper than the link's makes a target resolved against it miss the root.
    mkdir -p "$TEST_DIR/work/a/b"
    cd "$TEST_DIR/work/a/b"
    run "$TEST_DIR/links/ralph" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
}

@test "a chain of two symlinks to bin/ralph finds the share directory of the checkout" {
    unset RALPH_SHARE_DIR
    mkdir "$TEST_DIR/links"
    ln -s "$CHECKOUT/bin/ralph" "$TEST_DIR/links/inner"
    ln -s inner "$TEST_DIR/links/outer"
    [[ -L "$TEST_DIR/links/outer" && -L "$TEST_DIR/links/inner" ]]
    run "$TEST_DIR/links/outer" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
}

@test "a non-empty RALPH_SHARE_DIR beats the lookup" {
    [[ -n "$RALPH_SHARE_DIR" ]]
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    [[ "$(cat PROMPT_plan.md)" == "# Plan prompt" ]]
}

@test "an empty RALPH_SHARE_DIR falls back to the lookup" {
    # shellcheck disable=SC2030  # each test runs in its own subshell
    export RALPH_SHARE_DIR=
    run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
}

@test "RALPH_CONFIG_DIR alone does not redirect the share directory lookup" {
    unset RALPH_SHARE_DIR
    mkdir -p "$TEST_DIR/legacy/prompts"
    echo "# legacy marker" > "$TEST_DIR/legacy/prompts/plan.md"
    RALPH_CONFIG_DIR="$TEST_DIR/legacy" run "$RALPH" init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
    run ! cmp -s PROMPT_plan.md "$TEST_DIR/legacy/prompts/plan.md"
}

@test "a copy of bin and share under a prefix runs init --prompts --config" {
    unset RALPH_SHARE_DIR
    mkdir "$TEST_DIR/prefix"
    cp -R "$CHECKOUT/bin" "$CHECKOUT/share" "$TEST_DIR/prefix/"
    # The marker proves the files came from the prefix, not from the checkout.
    echo "# prefix marker" >> "$TEST_DIR/prefix/share/ralph/prompts/plan.md"
    run "$TEST_DIR/prefix/bin/ralph" init --prompts --config
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$TEST_DIR/prefix/share/ralph/prompts/plan.md"
    cmp ralph.yaml "$TEST_DIR/prefix/share/ralph/templates/config.yaml"
    run ! cmp -s PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
}

@test "a prefix copy run by relative path with CDPATH=. finds its share directory" {
    unset RALPH_SHARE_DIR
    mkdir "$TEST_DIR/prefix"
    cp -R "$CHECKOUT/bin" "$CHECKOUT/share" "$TEST_DIR/prefix/"
    echo "# prefix marker" >> "$TEST_DIR/prefix/share/ralph/prompts/plan.md"
    CDPATH=. run prefix/bin/ralph init --prompts
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$TEST_DIR/prefix/share/ralph/prompts/plan.md"
}

@test "version and --help exit 0 when RALPH_SHARE_DIR names a missing directory" {
    # shellcheck disable=SC2031  # each test runs in its own subshell
    export RALPH_SHARE_DIR="$TEST_DIR/missing"
    [[ ! -e "$RALPH_SHARE_DIR" ]]
    run "$RALPH" version
    [[ "$status" -eq 0 ]]
    [[ "$output" == "ralph "* ]]
    run "$RALPH" --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Usage:"* ]]
}
