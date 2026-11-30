#!/usr/bin/env bats

load test_helper

# The preflight checks of specs/030-install-layout.md §3.5.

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
