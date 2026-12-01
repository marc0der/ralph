#!/usr/bin/env bats

load test_helper

# The preflight checks of specs/031-install-layout.md §3.5.

@test "bash older than 4.4 stops ralph with the bash error" {
    [[ -x /bin/bash ]] || skip "/bin/bash is missing"
    local major minor version
    read -r major minor <<< "$(/bin/bash -c 'echo "${BASH_VERSINFO[0]} ${BASH_VERSINFO[1]}"')"
    if [[ "$major" -gt 4 ]] || { [[ "$major" -eq 4 ]] && [[ "$minor" -ge 4 ]]; }; then
        skip "/bin/bash is $major.$minor, which is 4.4 or later"
    fi
    version="$(/bin/bash -c 'echo "$BASH_VERSION"')"

    run /bin/bash "$RALPH" version
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph needs bash 4.4 or later; this is bash $version."* ]]
    [[ "$output" == *"On macOS: brew install bash, then put Homebrew's bin first on PATH."* ]]
}

# BASH_VERSINFO is read-only, so the check block runs with renamed version variables.
@test "the bash version check stops 4.3 and passes 4.4" {
    local check
    # shellcheck disable=SC2016  # the sed pattern matches a literal ${BASH_VERSINFO[0]}
    check=$(sed -n '/^if \[ "\${BASH_VERSINFO\[0\]}"/,/^fi$/p' "$RALPH" \
        | sed -e 's/BASH_VERSINFO/FAKE_VERSINFO/g' -e 's/BASH_VERSION/FAKE_VERSION/g')
    [[ "$check" == *FAKE_VERSINFO* ]]

    run bash -c "FAKE_VERSINFO=(4 3 48); FAKE_VERSION=4.3.48; $check"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph needs bash 4.4 or later; this is bash 4.3.48."* ]]

    run bash -c "FAKE_VERSINFO=(4 4 0); FAKE_VERSION=4.4.0; $check"
    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
}

# Helper: put a getopt on PATH whose -T exits 0, as BSD getopt does.
create_bsd_getopt() {
    mkdir -p "$TEST_DIR/bin"
    printf '#!/usr/bin/env bash\nexit 0\n' > "$TEST_DIR/bin/getopt"
    chmod +x "$TEST_DIR/bin/getopt"
}

@test "a getopt whose -T exits 0 stops build with the getopt error" {
    create_bsd_getopt
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --dry-run
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph needs GNU getopt (util-linux); $TEST_DIR/bin/getopt is not."* ]]
    [[ "$output" == *"On macOS: brew install gnu-getopt, then put \"\$(brew --prefix gnu-getopt)/bin\" first on PATH."* ]]
}

@test "a getopt whose -T exits 0 stops auto with the getopt error" {
    create_bsd_getopt
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" auto -g "a goal" --dry-run
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph needs GNU getopt (util-linux); $TEST_DIR/bin/getopt is not."* ]]
}

@test "no getopt on PATH names none in the getopt error" {
    local no_getopt_path
    no_getopt_path=$(path_hiding getopt)
    PATH="${no_getopt_path%:}" run "$RALPH" build --dry-run
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph needs GNU getopt (util-linux); none is not."* ]]
}

@test "version and --help run with a getopt that is not GNU getopt" {
    create_bsd_getopt
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" version
    [[ "$status" -eq 0 ]]
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" --help
    [[ "$status" -eq 0 ]]
}
