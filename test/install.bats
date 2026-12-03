#!/usr/bin/env bats

load test_helper

# The installer of specs/032-prefix-installer.md.

setup_file() {
    CHECKOUT="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
    INSTALL="$CHECKOUT/install.sh"
    export CHECKOUT INSTALL
}

IGNORE_WARNING="Warning: install.sh ignores RALPH_BIN_DIR and RALPH_CONFIG_DIR; PREFIX replaces RALPH_BIN_DIR."
USAGE=$'Usage: ./install.sh [PREFIX]\n       ./install.sh --help'

# Helper: run install.sh with a stub docker first on PATH, so no test reaches the host's docker.
run_install() {
    local run_flag=""
    if [[ "${1:-}" == "--separate-stderr" ]]; then
        run_flag="$1"
        shift
    fi
    mkdir -p "$TEST_DIR/docker-bin"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/docker-bin/docker"
    chmod +x "$TEST_DIR/docker-bin/docker"
    PATH="$TEST_DIR/docker-bin:$PATH" run ${run_flag:+"$run_flag"} "$BASH" "$INSTALL" "$@"
}

# Helper: assert that text $2 holds both success lines of an install under prefix $1.
assert_success_lines() {
    local prefix="$1" text="$2" version
    version="$("$prefix/bin/ralph" version)"
    [[ "$version" == "ralph "?* ]]
    grep -qxF "Installed ralph ${version#ralph } to $prefix/bin/ralph" <<< "$text"
    grep -qxF "Shipped files: $prefix/share/ralph" <<< "$text"
}

@test "a fresh install creates an executable bin/ralph that runs init --prompts --config" {
    unset RALPH_SHARE_DIR
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
    run "$TEST_DIR/prefix/bin/ralph" init --prompts --config
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
    cmp ralph.yaml "$CHECKOUT/share/ralph/templates/config.yaml"
}

@test "with no argument install.sh installs to HOME/.local" {
    run_install
    [[ "$status" -eq 0 ]]
    [[ -x "$HOME/.local/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$HOME/.local/share/ralph"
}

@test "a reinstall deletes an extra share file and replaces a bin/ralph symlink, not its target" {
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "stale" > "$prefix/share/ralph/prompts/stale.md"
    echo "link target" > "$TEST_DIR/target"
    ln -sf "$TEST_DIR/target" "$prefix/bin/ralph"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$prefix/share/ralph/prompts/stale.md" ]]
    [[ ! -L "$prefix/bin/ralph" ]]
    cmp "$prefix/bin/ralph" "$CHECKOUT/bin/ralph"
    [[ "$(cat "$TEST_DIR/target")" == "link target" ]]
}

@test "install.sh run from another directory installs the tree beside itself" {
    mkdir -p "$TEST_DIR/other/bin" "$TEST_DIR/other/share/ralph"
    echo "decoy" > "$TEST_DIR/other/bin/ralph"
    echo "decoy" > "$TEST_DIR/other/share/ralph/decoy"
    cd "$TEST_DIR/other"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    cmp "$TEST_DIR/prefix/bin/ralph" "$CHECKOUT/bin/ralph"
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
}

@test "the success lines name the installed ralph version and both paths" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    assert_success_lines "$TEST_DIR/prefix" "$output"
}

@test "an install writes only bin/ralph and share/ralph under the prefix" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    local listing
    listing="$(cd "$TEST_DIR/prefix" && find . -mindepth 1 -maxdepth 2 | LC_ALL=C sort)"
    [[ "$listing" == "$(printf '%s\n' ./bin ./bin/ralph ./share ./share/ralph)" ]]
}

@test "an unknown option exits 1 with an Error line and the usage on stderr" {
    run_install --separate-stderr --bogus
    [[ "$status" -eq 1 ]]
    [[ -z "$output" ]]
    [[ "$stderr" == "Error: unknown option: --bogus"$'\n'"$USAGE" ]]
    [[ ! -e "$TEST_DIR/--bogus" ]]
}

@test "option parsing rejects a second argument with an Error line and installs nothing" {
    run_install --separate-stderr "$TEST_DIR/first" "$TEST_DIR/second"
    [[ "$status" -eq 1 ]]
    [[ -z "$output" ]]
    [[ "$stderr" == "Error: unexpected argument: $TEST_DIR/second"$'\n'"$USAGE" ]]
    [[ ! -e "$TEST_DIR/first" ]]
    [[ ! -e "$TEST_DIR/second" ]]
}

@test "option --help prints the usage and exits 0" {
    run_install --separate-stderr --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == "$USAGE" ]]
    [[ -z "$stderr" ]]
}

@test "option PREFIX as a relative path installs under the working directory" {
    mkdir "$TEST_DIR/work"
    cd "$TEST_DIR/work"
    run_install relative/prefix
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/work/relative/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/work/relative/prefix/share/ralph"
    grep -qxF "Shipped files: $PWD/relative/prefix/share/ralph" <<< "$output"
}

@test "option variable RALPH_BIN_DIR is ignored with a warning" {
    unset RALPH_CONFIG_DIR
    RALPH_BIN_DIR="$TEST_DIR/old-bin" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$IGNORE_WARNING" <<< "$stderr"
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    [[ ! -e "$TEST_DIR/old-bin" ]]
}

@test "option variable RALPH_CONFIG_DIR is ignored with a warning" {
    unset RALPH_BIN_DIR
    RALPH_CONFIG_DIR="$TEST_DIR/old-config" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$IGNORE_WARNING" <<< "$stderr"
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    [[ ! -e "$TEST_DIR/old-config" ]]
}

@test "option variables that are empty give no ignore warning" {
    RALPH_BIN_DIR="" RALPH_CONFIG_DIR="" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"$IGNORE_WARNING"* ]]
}

@test "option PREFIX omitted with HOME unset or empty exits 1 and asks for it" {
    unset HOME
    run_install --separate-stderr
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == "Error: "*"pass a PREFIX"* ]]
    HOME="" run_install --separate-stderr
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == "Error: "*"pass a PREFIX"* ]]
}

@test "option PREFIX given with HOME unset installs" {
    unset HOME
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
}

@test "a failed install keeps the old install" {
    [[ "$(id -u)" -ne 0 ]] || skip "root writes into a read-only directory"
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "# marker" >> "$prefix/bin/ralph"
    cp -R "$prefix" "$TEST_DIR/snapshot"
    chmod a-w "$prefix/share"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -q '^Error: ' <<< "$stderr"
    diff -r "$TEST_DIR/snapshot" "$prefix"
    unset RALPH_SHARE_DIR
    run "$prefix/bin/ralph" version
    [[ "$status" -eq 0 ]]
    run "$prefix/bin/ralph" init --prompts
    [[ "$status" -eq 0 ]]
}
