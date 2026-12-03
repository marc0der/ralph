#!/usr/bin/env bats

load test_helper

# The installer of specs/032-prefix-installer.md.

setup_file() {
    CHECKOUT="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
    INSTALL="$CHECKOUT/install.sh"
    export CHECKOUT INSTALL
}

# Helper: run install.sh with a stub docker first on PATH, so no test reaches the host's docker.
run_install() {
    mkdir -p "$TEST_DIR/docker-bin"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/docker-bin/docker"
    chmod +x "$TEST_DIR/docker-bin/docker"
    PATH="$TEST_DIR/docker-bin:$PATH" run "$BASH" "$INSTALL" "$@"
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
    local prefix="$TEST_DIR/prefix" install_output version
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    install_output="$output"
    run "$prefix/bin/ralph" version
    [[ "$status" -eq 0 ]]
    [[ "$output" == "ralph "?* ]]
    version="${output#ralph }"
    grep -qxF "Installed ralph $version to $prefix/bin/ralph" <<< "$install_output"
    grep -qxF "Shipped files: $prefix/share/ralph" <<< "$install_output"
}

@test "an install writes only bin/ralph and share/ralph under the prefix" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    local listing
    listing="$(cd "$TEST_DIR/prefix" && find . -mindepth 1 -maxdepth 2 | LC_ALL=C sort)"
    [[ "$listing" == "$(printf '%s\n' ./bin ./bin/ralph ./share ./share/ralph)" ]]
}
