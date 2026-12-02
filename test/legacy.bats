#!/usr/bin/env bats

load test_helper

# The legacy install warning of specs/031-install-layout.md §3.6. `archive` with
# no artifacts is the probe command: it exits 0 and prints one known stdout line.

WARNING_LINE="Warning: ralph no longer reads ~/.config/ralph or RALPH_CONFIG_DIR, which an older install set up."

# Helper: print how many warning lines $stderr holds.
warning_count() {
    grep -c -F "$WARNING_LINE" <<< "$stderr" || true
}

# Helper: assert that the probe run printed the warning once and changed nothing else.
assert_one_warning() {
    [[ "$status" -eq 0 ]]
    [[ "$output" == "Nothing to archive." ]]
    [[ "$(warning_count)" -eq 1 ]]
    [[ "$stderr" == "$WARNING_LINE"$'\n'"Remove them; ./install.sh from a Ralph checkout removes what it once wrote. To keep custom settings, copy config.yaml to ./ralph.yaml where none exists. See the README." ]]
}

@test "a ~/.config/ralph/prompts directory prints one warning" {
    mkdir -p "$HOME/.config/ralph/prompts"
    run --separate-stderr "$RALPH" archive
    assert_one_warning
}

@test "a ~/.config/ralph/container directory prints one warning" {
    mkdir -p "$HOME/.config/ralph/container"
    run --separate-stderr "$RALPH" archive
    assert_one_warning
}

@test "a ~/.config/ralph/config.yaml file prints one warning" {
    mkdir -p "$HOME/.config/ralph"
    echo "defaults: {}" > "$HOME/.config/ralph/config.yaml"
    run --separate-stderr "$RALPH" archive
    assert_one_warning
}

@test "a set RALPH_CONFIG_DIR prints one warning" {
    RALPH_CONFIG_DIR="$TEST_DIR/elsewhere" run --separate-stderr "$RALPH" archive
    assert_one_warning
}

@test "every legacy path together still prints one warning" {
    mkdir -p "$HOME/.config/ralph/prompts" "$HOME/.config/ralph/container"
    echo "defaults: {}" > "$HOME/.config/ralph/config.yaml"
    RALPH_CONFIG_DIR="$TEST_DIR/elsewhere" run --separate-stderr "$RALPH" archive
    assert_one_warning
}

@test "no legacy path and an empty RALPH_CONFIG_DIR print no warning" {
    mkdir -p "$HOME/.config/ralph"
    echo "unrelated" > "$HOME/.config/ralph/notes.txt"
    RALPH_CONFIG_DIR="" run --separate-stderr "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ "$output" == "Nothing to archive." ]]
    [[ -z "$stderr" ]]
}

@test "the warning leaves every legacy file as it was" {
    mkdir -p "$HOME/.config/ralph/prompts" "$HOME/.config/ralph/container"
    echo "defaults: {}" > "$HOME/.config/ralph/config.yaml"
    echo "old prompt" > "$HOME/.config/ralph/prompts/plan.md"
    run --separate-stderr "$RALPH" archive
    [[ "$(warning_count)" -eq 1 ]]
    [[ "$(cat "$HOME/.config/ralph/config.yaml")" == "defaults: {}" ]]
    [[ "$(cat "$HOME/.config/ralph/prompts/plan.md")" == "old prompt" ]]
    [[ -d "$HOME/.config/ralph/container" ]]
}

@test "version, --help, -h and no argument print no warning" {
    mkdir -p "$HOME/.config/ralph/prompts"
    local arg
    for arg in version --help -h; do
        run --separate-stderr "$RALPH" "$arg"
        [[ "$status" -eq 0 ]]
        [[ "$stderr" != *"ralph no longer reads"* ]]
    done
    run --separate-stderr "$RALPH"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"ralph no longer reads"* ]]
}

@test "a run with RALPH_AUTO_CHILD set prints no warning" {
    mkdir -p "$HOME/.config/ralph/prompts"
    RALPH_AUTO_CHILD=1 run --separate-stderr "$RALPH" archive
    [[ "$status" -eq 0 ]]
    [[ -z "$stderr" ]]
}

@test "an auto run prints the warning once, children included" {
    create_committing_backend
    mkdir -p "$HOME/.config/ralph/prompts"
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run --separate-stderr "$RALPH" auto -g "the goal" --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"4 build     ran"* ]]
    [[ "$(warning_count)" -eq 1 ]]
}
