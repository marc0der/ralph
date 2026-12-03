#!/usr/bin/env bats

load test_helper

@test "sandbox fails when devcontainer CLI is not found" {
    local filtered_path
    filtered_path=$(path_hiding devcontainer)
    PATH="${filtered_path%:}" run "$RALPH" sandbox
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'devcontainer' CLI not found"* ]]
}

@test "sandbox clean fails when docker is not found" {
    local filtered_path
    filtered_path=$(path_hiding docker)
    PATH="${filtered_path%:}" run "$RALPH" sandbox clean
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'docker' not found"* ]]
}

@test "sandbox --rebuild fails when devcontainer CLI is not found" {
    local filtered_path
    filtered_path=$(path_hiding devcontainer)
    PATH="${filtered_path%:}" run "$RALPH" sandbox --rebuild
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'devcontainer' CLI not found"* ]]
}

@test "sandbox fails outside a git repo" {
    command -v devcontainer >/dev/null 2>&1 || skip "devcontainer CLI not installed"
    cd "$BATS_TEST_TMPDIR" || return 1
    run "$RALPH" sandbox
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"not inside a git repository"* ]]
}

@test "sandbox fails when workspace is a git submodule worktree" {
    command -v devcontainer >/dev/null 2>&1 || skip "devcontainer CLI not installed"
    # Simulate a submodule worktree: relocate the gitdir and replace .git
    # with a file containing a relative pointer (as `git submodule add` does).
    # The target must resolve so `git rev-parse --is-inside-work-tree` still
    # succeeds — that's the realistic scenario we want to reject. Keep the
    # relocated gitdir inside the temp workspace so teardown cleans it up;
    # writing outside TEST_DIR leaks state and makes the test flaky.
    mv .git submodule-gitdir
    echo "gitdir: submodule-gitdir" > .git
    run "$RALPH" sandbox
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"workspace is a git submodule"* ]]
}

@test "sandbox fails when config is missing" {
    setup_sandbox_mock
    # shellcheck disable=SC2031
    rm "$RALPH_SHARE_DIR/container/devcontainer.json"
    run "$RALPH" sandbox
    [[ "$status" -eq 1 ]]
    # shellcheck disable=SC2031
    [[ "$output" == *"Error: ralph cannot find $RALPH_SHARE_DIR/container/devcontainer.json; set RALPH_SHARE_DIR"* ]]
    [[ "$output" != *"install.sh"* ]]
    [[ ! -e "$DEVCONTAINER_CALL_LOG" ]]
}

@test "sandbox rejects unknown option" {
    run "$RALPH" sandbox --bogus
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"unknown sandbox option"* ]]
}

@test "usage includes sandbox command" {
    run "$RALPH" --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"sandbox"* ]]
}

@test "usage includes sandbox clean" {
    run "$RALPH" --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"sandbox clean"* ]]
}

@test "usage includes sandbox --rebuild" {
    run "$RALPH" --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"--rebuild"* ]]
}

@test "sandbox hashes workspace path with available md5 binary" {
    command -v md5sum >/dev/null 2>&1 || command -v md5 >/dev/null 2>&1 || skip "no md5sum or md5 available"
    command -v devcontainer >/dev/null 2>&1 || skip "devcontainer CLI not installed"
    # shellcheck disable=SC2031
    mkdir -p "$RALPH_SHARE_DIR/container"
    # shellcheck disable=SC2031
    echo '{}' > "$RALPH_SHARE_DIR/container/devcontainer.json"
    run "$RALPH" sandbox
    [[ "$output" != *"no md5sum or md5 command found"* ]]
}

# ─── env-var propagation tests ──────────────────────────────────────────────
# Creates a mock devcontainer that records its args and the two mount sources
# of devcontainer.json to a log file and exits 0.
setup_sandbox_mock() {
    local mock_bin="$TEST_DIR/mock-bin"
    mkdir -p "$mock_bin"
    export DEVCONTAINER_CALL_LOG="$TEST_DIR/devcontainer.log"
    cat > "$mock_bin/devcontainer" << 'MOCKEOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$DEVCONTAINER_CALL_LOG"
printf 'RALPH_MOUNT_BIN=%s\nRALPH_MOUNT_SHARE=%s\n' "${RALPH_MOUNT_BIN-}" "${RALPH_MOUNT_SHARE-}" >> "$DEVCONTAINER_CALL_LOG"
printf -- '---\n' >> "$DEVCONTAINER_CALL_LOG"
# Validate --mount values like the real CLI: only type/source/target (and an
# optional external) keys are accepted. Catches unsupported keys (e.g. readonly)
# that the real devcontainer up would reject.
prev=""
for arg in "$@"; do
    if [[ "$prev" == "--mount" ]]; then
        IFS=',' read -ra parts <<< "$arg"
        for part in "${parts[@]}"; do
            case "${part%%=*}" in
                type|source|target|external) ;;
                *) echo "mock devcontainer: unsupported mount key in '$arg'" >&2; exit 2 ;;
            esac
        done
    fi
    prev="$arg"
done
exit 0
MOCKEOF
    chmod +x "$mock_bin/devcontainer"
    # gh stub: intercept only `gh auth token` so keyring-derivation tests are
    # independent of the test host's real gh login. MOCK_GH_AUTH_TOKEN drives
    # logged-in (set) vs logged-out (unset). Inert for any other invocation.
    cat > "$mock_bin/gh" << 'MOCKEOF'
#!/usr/bin/env bash
[[ "$1 $2" == "auth token" ]] || exit 0
if [[ -n "${MOCK_GH_AUTH_TOKEN:-}" ]]; then
    printf '%s\n' "$MOCK_GH_AUTH_TOKEN"
    exit 0
fi
echo "not logged into any GitHub hosts" >&2
exit 1
MOCKEOF
    chmod +x "$mock_bin/gh"
    # RALPH_SHARE_DIR is exported in setup() (test_helper.bash); BATS runs
    # setup and the test body in the same subshell so the var is visible here.
    # shellcheck disable=SC2031
    mkdir -p "$RALPH_SHARE_DIR/container"
    # shellcheck disable=SC2031
    echo '{}' > "$RALPH_SHARE_DIR/container/devcontainer.json"
    export PATH="$mock_bin:$PATH"
    unset SSH_AUTH_SOCK
}

# OPENAI_API_KEY is the first provider key cmd_sandbox forwards, but its tests
# were left out when the propagation pattern was introduced. This
# pair backfills the gap so every `[[ -n "${VAR:-}" ]]` forwarding branch in
# ralph has matching positive + negative coverage. Slotted before OPENROUTER to
# keep test order in lock-step with the source order.
@test "sandbox propagates OPENAI_API_KEY when set" {
    setup_sandbox_mock
    unset OPENAI_API_KEY
    export OPENAI_API_KEY="oai-key-123"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^OPENAI_API_KEY=oai-key-123$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate OPENAI_API_KEY when unset" {
    setup_sandbox_mock
    unset OPENAI_API_KEY
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^OPENAI_API_KEY=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates OPENROUTER_API_KEY when set" {
    setup_sandbox_mock
    unset OPENROUTER_API_KEY
    export OPENROUTER_API_KEY="or-key-123"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^OPENROUTER_API_KEY=or-key-123$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate OPENROUTER_API_KEY when unset" {
    setup_sandbox_mock
    unset OPENROUTER_API_KEY
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^OPENROUTER_API_KEY=" "$DEVCONTAINER_CALL_LOG"
}

# GEMINI_API_KEY is forwarded primarily for pi, whose default provider is google
# — it is the most commonly missing key from the pre-pi forwarding set. The pair
# mirrors the OPENROUTER_API_KEY tests above; any future provider key should
# follow the same set/unset shape so absence stays a positive assertion.
@test "sandbox propagates GEMINI_API_KEY when set" {
    setup_sandbox_mock
    unset GEMINI_API_KEY
    export GEMINI_API_KEY="gemini-key-xyz"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GEMINI_API_KEY=gemini-key-xyz$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate GEMINI_API_KEY when unset" {
    setup_sandbox_mock
    unset GEMINI_API_KEY
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^GEMINI_API_KEY=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates ANTHROPIC_BASE_URL when set" {
    setup_sandbox_mock
    unset ANTHROPIC_BASE_URL
    export ANTHROPIC_BASE_URL="https://proxy.example.com"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^ANTHROPIC_BASE_URL=https://proxy.example.com$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate ANTHROPIC_BASE_URL when unset" {
    setup_sandbox_mock
    unset ANTHROPIC_BASE_URL
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^ANTHROPIC_BASE_URL=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates ANTHROPIC_AUTH_TOKEN when set" {
    setup_sandbox_mock
    unset ANTHROPIC_AUTH_TOKEN
    export ANTHROPIC_AUTH_TOKEN="bearer-token-abc"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^ANTHROPIC_AUTH_TOKEN=bearer-token-abc$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate ANTHROPIC_AUTH_TOKEN when unset" {
    setup_sandbox_mock
    unset ANTHROPIC_AUTH_TOKEN
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^ANTHROPIC_AUTH_TOKEN=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates ANTHROPIC_API_KEY when set" {
    setup_sandbox_mock
    unset ANTHROPIC_API_KEY
    # Per-test export is intentional — BATS isolates each test in a subshell.
    # shellcheck disable=SC2030
    export ANTHROPIC_API_KEY="sk-ant-key-123"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^ANTHROPIC_API_KEY=sk-ant-key-123$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates ANTHROPIC_API_KEY even when set to empty string" {
    setup_sandbox_mock
    unset ANTHROPIC_API_KEY
    # shellcheck disable=SC2031
    export ANTHROPIC_API_KEY=""
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^ANTHROPIC_API_KEY=$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate ANTHROPIC_API_KEY when unset" {
    setup_sandbox_mock
    unset ANTHROPIC_API_KEY
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^ANTHROPIC_API_KEY=" "$DEVCONTAINER_CALL_LOG"
}

# ─── GPG agent forwarding tests ─────────────────────────────────────────────
# Installs a mock `gpgconf` into the sandbox mock-bin. With socket=yes it
# reports a real Unix socket (created via python3) and a homedir containing a
# pubring.kbx, exercising the forwarding path; with socket=no it reports a
# bogus (non-socket) path so the `-S` guard rejects forwarding.
setup_gpg_mock() {
    local want_socket="$1"
    local mock_bin="$TEST_DIR/mock-bin"
    local gpg_home="$TEST_DIR/gnupg"
    mkdir -p "$gpg_home"
    if [[ "$want_socket" == "yes" ]]; then
        command -v python3 >/dev/null 2>&1 || skip "python3 needed to create a test socket"
        python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' \
            "$gpg_home/S.gpg-agent" || skip "could not create test socket"
        [[ -S "$gpg_home/S.gpg-agent" ]] || skip "test socket was not created"
        echo "fake-keyring" > "$gpg_home/pubring.kbx"
    fi
    cat > "$mock_bin/gpgconf" << MOCKEOF
#!/usr/bin/env bash
# Only --list-dirs <name> is used by ralph.
case "\$2" in
    agent-extra-socket) echo "$gpg_home/nonexistent-extra" ;;
    agent-socket)       [[ "$want_socket" == "yes" ]] && echo "$gpg_home/S.gpg-agent" || echo "$gpg_home/missing" ;;
    homedir)            echo "$gpg_home" ;;
esac
MOCKEOF
    chmod +x "$mock_bin/gpgconf"
}

@test "sandbox forwards gpg agent socket and public keyring when available" {
    setup_sandbox_mock
    setup_gpg_mock yes
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "target=/home/node/.gnupg/S.gpg-agent$" "$DEVCONTAINER_CALL_LOG"
    grep -q "target=/home/node/.gnupg/pubring.kbx$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox falls back from extra socket to standard agent socket" {
    setup_sandbox_mock
    setup_gpg_mock yes
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    # The extra socket path is bogus, so forwarding must use the standard one.
    run ! grep -q "nonexistent-extra" "$DEVCONTAINER_CALL_LOG"
    grep -q "target=/home/node/.gnupg/S.gpg-agent$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not forward gpg when no agent socket exists" {
    setup_sandbox_mock
    setup_gpg_mock no
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "/home/node/.gnupg/" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates GH_TOKEN when set" {
    setup_sandbox_mock
    unset GH_TOKEN
    export GH_TOKEN="gh-token-123"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GH_TOKEN=gh-token-123$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate GH_TOKEN when unset" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN MOCK_GH_AUTH_TOKEN
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    # gh stub acts logged-out (MOCK_GH_AUTH_TOKEN unset) → no token forwarded and
    # the loud warning fires. Asserting both keeps this a true negative regardless
    # of the test host's real gh login state. Check $output before the next `run`,
    # which would otherwise overwrite it.
    [[ "$output" == *"gh is installed but no GitHub token is available"* ]]
    run ! grep -q "^GH_TOKEN=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox derives GH_TOKEN from gh auth token when env vars unset" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN
    # Inline env prefix (rather than `export`) keeps the assignment out of the
    # @test subshell so shellcheck's SC2030/SC2031 stay quiet; ralph still sees it.
    MOCK_GH_AUTH_TOKEN="derived-xyz" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GH_TOKEN=derived-xyz$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox explicit GH_TOKEN wins over derivation" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN
    GH_TOKEN="explicit-123" MOCK_GH_AUTH_TOKEN="derived-xyz" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GH_TOKEN=explicit-123$" "$DEVCONTAINER_CALL_LOG"
    run ! grep -q "^GH_TOKEN=derived-xyz$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox GITHUB_TOKEN suppresses derivation" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN
    GITHUB_TOKEN="gh-abc" MOCK_GH_AUTH_TOKEN="derived-xyz" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GITHUB_TOKEN=gh-abc$" "$DEVCONTAINER_CALL_LOG"
    run ! grep -q "^GH_TOKEN=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox warns when gh present but logged out" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN MOCK_GH_AUTH_TOKEN
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"gh is installed but no GitHub token is available"* ]]
    run ! grep -q "^GH_TOKEN=" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox propagates GITHUB_TOKEN when set" {
    setup_sandbox_mock
    unset GITHUB_TOKEN
    export GITHUB_TOKEN="github-token-abc"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GITHUB_TOKEN=github-token-abc$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox does not propagate GITHUB_TOKEN when unset" {
    setup_sandbox_mock
    unset GITHUB_TOKEN
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "^GITHUB_TOKEN=" "$DEVCONTAINER_CALL_LOG"
}

# ─── optional ~/.copilot mount tests ────────────────────────────────────────
# HOME is overridden to an isolated tmp dir so cmd_sandbox's `mkdir -p` runs
# against a path under our control and we can observe the conditional mount
# branch deterministically — without polluting the test runner's real $HOME.

@test "sandbox mounts ~/.copilot when host directory exists" {
    setup_sandbox_mock
    local fake_home="$TEST_DIR/fake-home"
    mkdir -p "$fake_home"
    HOME="$fake_home" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -qF "type=bind,source=$fake_home/.copilot,target=/home/node/.copilot" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox skips ~/.copilot mount when host directory does not exist" {
    setup_sandbox_mock
    local fake_home="$TEST_DIR/fake-home"
    mkdir -p "$fake_home"
    # cmd_sandbox's unconditional `mkdir -p ~/.copilot` otherwise satisfies the
    # `[[ -d ~/.copilot ]]` check tautologically. Shadow mkdir in mock-bin to
    # filter out the .copilot arg so the conditional observes an absent dir;
    # remaining args are forwarded to the real mkdir found later in PATH.
    cat > "$TEST_DIR/mock-bin/mkdir" << 'MKDIREOF'
#!/usr/bin/env bash
args=()
for a in "$@"; do
    [[ "$a" == */.copilot ]] && continue
    args+=("$a")
done
[[ ${#args[@]} -eq 0 ]] && exit 0
PATH="${PATH#*:}" exec mkdir "${args[@]}"
MKDIREOF
    chmod +x "$TEST_DIR/mock-bin/mkdir"
    HOME="$fake_home" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "target=/home/node/.copilot" "$DEVCONTAINER_CALL_LOG"
}

# ─── optional ~/.pi mount tests ─────────────────────────────────────────────
# Mirrors the ~/.copilot mount tests above. The host directory pre-created by
# cmd_sandbox is `~/.pi/agent` (pi stores credentials in the `agent` subdir);
# the mount source is the parent `~/.pi` so a `/login` inside the container
# persists `auth.json` back to the host.

@test "sandbox mounts ~/.pi when host directory exists" {
    setup_sandbox_mock
    local fake_home="$TEST_DIR/fake-home"
    mkdir -p "$fake_home"
    HOME="$fake_home" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -qF "type=bind,source=$fake_home/.pi,target=/home/node/.pi" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox skips ~/.pi mount when host directory does not exist" {
    setup_sandbox_mock
    local fake_home="$TEST_DIR/fake-home"
    mkdir -p "$fake_home"
    # cmd_sandbox's unconditional `mkdir -p ~/.pi/agent` otherwise satisfies the
    # `[[ -d ~/.pi ]]` check tautologically (mkdir -p creates the parent too).
    # Shadow mkdir in mock-bin to drop the .pi/agent arg so neither .pi nor its
    # agent subdir get created; remaining args forward to the real mkdir.
    cat > "$TEST_DIR/mock-bin/mkdir" << 'MKDIREOF'
#!/usr/bin/env bash
args=()
for a in "$@"; do
    [[ "$a" == */.pi/agent ]] && continue
    args+=("$a")
done
[[ ${#args[@]} -eq 0 ]] && exit 0
PATH="${PATH#*:}" exec mkdir "${args[@]}"
MKDIREOF
    chmod +x "$TEST_DIR/mock-bin/mkdir"
    HOME="$fake_home" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "target=/home/node/.pi" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox hash detection fails when no hashing command exists" {
    # Test the detection logic directly in a subshell with an empty PATH;
    # command is a bash builtin so it works even without PATH entries.
    run bash -c '
        PATH="/nonexistent"
        if command -v md5sum &>/dev/null; then
            echo "found md5sum"
        elif command -v md5 &>/dev/null; then
            echo "found md5"
        else
            echo "Error: no md5sum or md5 command found — install coreutils" >&2
            exit 1
        fi
    '
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"no md5sum or md5 command found"* ]]
}

# ─── safe.directory trust boundary ──────────────────────────────────────────

@test "devcontainer trusts every repository under the workspace" {
    local config="$BATS_TEST_DIRNAME/../share/ralph/container/devcontainer.json"
    local post_start
    post_start=$(jq -r '.postStartCommand' "$config")
    [[ "$post_start" == *"safe.directory '*'"* ]]
    run ! grep -q "safe.directory /workspace" "$config"
}

# The mounted host ~/.gitconfig can name a credential helper by a host-only path
# (macOS Homebrew: /opt/homebrew/bin/gh). With a GitHub token forwarded, git is
# pointed at the container's own gh instead.
@test "sandbox points git at the container's gh when GH_TOKEN is set" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN
    GH_TOKEN="gh-token-123" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GIT_CONFIG_COUNT=2$" "$DEVCONTAINER_CALL_LOG"
    grep -q "^GIT_CONFIG_KEY_0=credential.helper$" "$DEVCONTAINER_CALL_LOG"
    grep -q "^GIT_CONFIG_VALUE_0=$" "$DEVCONTAINER_CALL_LOG"
    grep -q "^GIT_CONFIG_KEY_1=credential.helper$" "$DEVCONTAINER_CALL_LOG"
    grep -q "^GIT_CONFIG_VALUE_1=!gh auth git-credential$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox points git at the container's gh when GITHUB_TOKEN is set" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN
    GITHUB_TOKEN="github-token-123" run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    grep -q "^GIT_CONFIG_VALUE_1=!gh auth git-credential$" "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox leaves git config alone when no GitHub token is available" {
    setup_sandbox_mock
    unset GH_TOKEN GITHUB_TOKEN MOCK_GH_AUTH_TOKEN
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run ! grep -q "GIT_CONFIG_COUNT" "$DEVCONTAINER_CALL_LOG"
}

# ─── container identity label ───────────────────────────────────────────────
# A container is found by --id-label, not by the path of the share directory,
# so up, exec and clean must agree on ralph.workspace=<workspace path>.

@test "sandbox labels the container in devcontainer up and exec" {
    setup_sandbox_mock
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    local label="ralph.workspace=$PWD"
    local up_call exec_call
    up_call=$(sed -n '1,/^---$/p' "$DEVCONTAINER_CALL_LOG")
    exec_call=$(sed -n '/^---$/,$p' "$DEVCONTAINER_CALL_LOG")
    [[ "$up_call" == *$'\n--id-label\n'"$label"$'\n'* ]]
    [[ "$up_call" != *$'\nzsh\n'* ]]
    [[ "$exec_call" == *$'\n--id-label\n'"$label"$'\n'* ]]
    [[ "$exec_call" == *$'\nzsh\n'* ]]
    run grep -cxF "$label" "$DEVCONTAINER_CALL_LOG"
    [[ "$output" == "2" ]]
}

@test "sandbox clean filters on the workspace label and removes every match" {
    local mock_bin="$TEST_DIR/mock-bin"
    mkdir -p "$mock_bin"
    export DOCKER_CALL_LOG="$TEST_DIR/docker.log"
    cat > "$mock_bin/docker" << 'MOCKEOF'
#!/usr/bin/env bash
case "$1" in
    ps) printf '%s\n' "$*" >> "$DOCKER_CALL_LOG"; printf 'abc123\ndef456\n' ;;
    rm) printf '%s\n' "$*" >> "$DOCKER_CALL_LOG" ;;
esac
MOCKEOF
    chmod +x "$mock_bin/docker"
    PATH="$mock_bin:$PATH" run "$RALPH" sandbox clean
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Removed sandbox container for $PWD"* ]]
    grep -qxF "ps -a --filter label=ralph.workspace=$PWD --format {{.ID}}" "$DOCKER_CALL_LOG"
    grep -qxF "rm -f abc123 def456" "$DOCKER_CALL_LOG"
}

@test "sandbox clean removes nothing when no container has the workspace label" {
    local mock_bin="$TEST_DIR/mock-bin" docker_log="$TEST_DIR/docker.log"
    mkdir -p "$mock_bin"
    cat > "$mock_bin/docker" << 'MOCKEOF'
#!/usr/bin/env bash
case "$1" in
    ps) printf '%s\n' "$*" >> "$DOCKER_CALL_LOG" ;;
    rm) printf '%s\n' "$*" >> "$DOCKER_CALL_LOG" ;;
esac
MOCKEOF
    chmod +x "$mock_bin/docker"
    DOCKER_CALL_LOG="$docker_log" PATH="$mock_bin:$PATH" run "$RALPH" sandbox clean
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"No sandbox container found for $PWD"* ]]
    grep -qxF "ps -a --filter label=ralph.workspace=$PWD --format {{.ID}}" "$docker_log"
    run ! grep -q '^rm' "$docker_log"
}

# Writes a docker stub to $TEST_DIR/mock-bin that logs each call to $DOCKER_CALL_LOG and
# answers ps with the IDs of the $DOCKER_TABLE rows that carry every --filter label.
create_label_filtering_docker() {
    mkdir -p "$TEST_DIR/mock-bin"
    cat > "$TEST_DIR/mock-bin/docker" << 'MOCKEOF'
#!/usr/bin/env bash
case "$1" in
    ps)
        printf '%s\n' "$*" >> "$DOCKER_CALL_LOG"
        while IFS= read -r container; do
            matched=1 previous=""
            for arg in "$@"; do
                if [[ "$previous" == --filter ]]; then
                    [[ $'\t'"$container"$'\t' == *$'\t'"${arg#label=}"$'\t'* ]] || matched=0
                fi
                previous="$arg"
            done
            if [[ "$matched" -eq 1 ]]; then printf '%s\n' "${container%%$'\t'*}"; fi
        done < "$DOCKER_TABLE"
        ;;
    rm) printf '%s\n' "$*" >> "$DOCKER_CALL_LOG" ;;
esac
MOCKEOF
    chmod +x "$TEST_DIR/mock-bin/docker"
}

@test "sandbox clean removes the old-layout container of this workspace only" {
    local docker_log="$TEST_DIR/docker.log" docker_table="$TEST_DIR/docker.table"
    local old_config="devcontainer.config_file=$HOME/.config/ralph/container/devcontainer.json"
    local own_config="devcontainer.config_file=$PWD/.devcontainer/devcontainer.json"
    {
        printf 'new1\tralph.workspace=%s\n' "$PWD"
        printf 'old1\tdevcontainer.local_folder=%s\t%s\n' "$PWD" "$old_config"
        printf 'old2\tdevcontainer.local_folder=%s\t%s\n' "$TEST_DIR/other" "$old_config"
        printf 'own1\tdevcontainer.local_folder=%s\t%s\n' "$PWD" "$own_config"
    } > "$docker_table"
    create_label_filtering_docker
    DOCKER_CALL_LOG="$docker_log" DOCKER_TABLE="$docker_table" PATH="$TEST_DIR/mock-bin:$PATH" run "$RALPH" sandbox clean
    [[ "$status" -eq 0 ]]
    [[ "$(grep '^rm' "$docker_log")" == "rm -f new1 old1" ]]
    local old_layout_ps
    old_layout_ps=$(grep -F "label=devcontainer.local_folder=$PWD" "$docker_log")
    [[ "$old_layout_ps " == "ps"*" -a "* ]]
}

@test "sandbox clean removes an old-layout only container of this workspace" {
    local docker_log="$TEST_DIR/docker.log" docker_table="$TEST_DIR/docker.table"
    printf 'old1\tdevcontainer.local_folder=%s\tdevcontainer.config_file=%s\n' \
        "$PWD" "$HOME/.config/ralph/container/devcontainer.json" > "$docker_table"
    create_label_filtering_docker
    DOCKER_CALL_LOG="$docker_log" DOCKER_TABLE="$docker_table" PATH="$TEST_DIR/mock-bin:$PATH" run "$RALPH" sandbox clean
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Removed sandbox container for $PWD"* ]]
    [[ "$(grep '^rm' "$docker_log")" == "rm -f old1" ]]
}

# ─── sandbox script copy ────────────────────────────────────────────────────
# The container mounts a copy of the script, so the copy must be the running
# script, never a wrapper that a package puts first on PATH.

@test "sandbox copies the running script, not a ralph wrapper on PATH" {
    setup_sandbox_mock
    mkdir -p "$TEST_DIR/wrapper-bin"
    printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$RALPH" > "$TEST_DIR/wrapper-bin/ralph"
    chmod +x "$TEST_DIR/wrapper-bin/ralph"
    PATH="$TEST_DIR/wrapper-bin:$PATH" run ralph sandbox
    [[ "$status" -eq 0 ]]
    local copy="$HOME/.cache/ralph/sandbox/bin/ralph"
    [[ -x "$copy" ]]
    cmp -s "$RALPH" "$copy"
    run ! cmp -s "$TEST_DIR/wrapper-bin/ralph" "$copy"
}

# ─── sandbox share copy ─────────────────────────────────────────────────────
# A bind mount holds the inode, so the refresh must write in place, write only
# on a difference, and drop the files a new install no longer ships.

# Builds an install of bin/ and share/ under $1 from the checkout and the test share directory.
make_install() {
    mkdir -p "$1/bin" "$1/share"
    cp "$RALPH" "$1/bin/ralph"
    # shellcheck disable=SC2031
    cp -R "$RALPH_SHARE_DIR" "$1/share/ralph"
}

@test "sandbox refreshes the share copy in place from a second install path" {
    setup_sandbox_mock
    make_install "$TEST_DIR/install1"
    make_install "$TEST_DIR/install2"
    echo "# second install" >> "$TEST_DIR/install2/bin/ralph"
    echo "# Plan prompt, second install" > "$TEST_DIR/install2/share/ralph/prompts/plan.md"
    mkdir -p "$TEST_DIR/install2/share/ralph/extra"
    echo "added" > "$TEST_DIR/install2/share/ralph/extra/new.txt"
    rm "$TEST_DIR/install2/share/ralph/prompts/retro.md"

    run env -u RALPH_SHARE_DIR "$TEST_DIR/install1/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    local cache="$HOME/.cache/ralph/sandbox"
    diff -r "$TEST_DIR/install1/share/ralph" "$cache/share/ralph"
    [[ -f "$cache/share/ralph/prompts/retro.md" ]]
    local script_inode changed_inode unchanged_inode
    script_inode=$(ls -i "$cache/bin/ralph")
    changed_inode=$(ls -i "$cache/share/ralph/prompts/plan.md")
    unchanged_inode=$(ls -i "$cache/share/ralph/prompts/build.md")

    run env -u RALPH_SHARE_DIR "$TEST_DIR/install2/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    cmp -s "$TEST_DIR/install2/bin/ralph" "$cache/bin/ralph"
    diff -r "$TEST_DIR/install2/share/ralph" "$cache/share/ralph"
    [[ ! -e "$cache/share/ralph/prompts/retro.md" ]]
    [[ "$(ls -i "$cache/bin/ralph")" == "$script_inode" ]]
    [[ "$(ls -i "$cache/share/ralph/prompts/plan.md")" == "$changed_inode" ]]
    [[ "$(ls -i "$cache/share/ralph/prompts/build.md")" == "$unchanged_inode" ]]
}

@test "sandbox refreshes the share copy when a file becomes a directory" {
    setup_sandbox_mock
    make_install "$TEST_DIR/install1"
    make_install "$TEST_DIR/install2"
    echo "file" > "$TEST_DIR/install1/share/ralph/extra"
    mkdir -p "$TEST_DIR/install2/share/ralph/extra"
    echo "added" > "$TEST_DIR/install2/share/ralph/extra/new.txt"

    run env -u RALPH_SHARE_DIR "$TEST_DIR/install1/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    run env -u RALPH_SHARE_DIR "$TEST_DIR/install2/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/install2/share/ralph" "$HOME/.cache/ralph/sandbox/share/ralph"
}

@test "sandbox refreshes the share copy when a directory becomes a file" {
    setup_sandbox_mock
    make_install "$TEST_DIR/install1"
    make_install "$TEST_DIR/install2"
    mkdir -p "$TEST_DIR/install1/share/ralph/extra"
    echo "added" > "$TEST_DIR/install1/share/ralph/extra/new.txt"
    echo "file" > "$TEST_DIR/install2/share/ralph/extra"

    run env -u RALPH_SHARE_DIR "$TEST_DIR/install1/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    run env -u RALPH_SHARE_DIR "$TEST_DIR/install2/bin/ralph" sandbox
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/install2/share/ralph" "$HOME/.cache/ralph/sandbox/share/ralph"
}

@test "sandbox copies the target of a symlinked share file" {
    setup_sandbox_mock
    echo "# Linked plan prompt" > "$TEST_DIR/linked-plan.md"
    # shellcheck disable=SC2031
    ln -sf "$TEST_DIR/linked-plan.md" "$RALPH_SHARE_DIR/prompts/plan.md"

    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    local copy="$HOME/.cache/ralph/sandbox/share/ralph/prompts/plan.md"
    [[ -f "$copy" && ! -L "$copy" ]]
    cmp -s "$TEST_DIR/linked-plan.md" "$copy"
}

@test "sandbox refreshes the copy when a share symlink changes target" {
    setup_sandbox_mock
    echo "# First linked plan prompt" > "$TEST_DIR/first-plan.md"
    echo "# Second linked plan prompt" > "$TEST_DIR/second-plan.md"
    # shellcheck disable=SC2031
    ln -sf "$TEST_DIR/first-plan.md" "$RALPH_SHARE_DIR/prompts/plan.md"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    local copy="$HOME/.cache/ralph/sandbox/share/ralph/prompts/plan.md"
    cmp -s "$TEST_DIR/first-plan.md" "$copy"

    # shellcheck disable=SC2031
    ln -sf "$TEST_DIR/second-plan.md" "$RALPH_SHARE_DIR/prompts/plan.md"
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    cmp -s "$TEST_DIR/second-plan.md" "$copy"
}

@test "sandbox writes no file in the copy when the install is unchanged" {
    setup_sandbox_mock
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    local cache="$HOME/.cache/ralph/sandbox"
    run find "$cache" -type f
    [[ -n "$output" ]]
    find "$cache" -type f -exec touch -t 200001010000 {} +
    touch -t 200101010000 "$TEST_DIR/aged-marker"

    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    run find "$cache" -type f -newer "$TEST_DIR/aged-marker"
    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
}

@test "sandbox copies a share directory that RALPH_SHARE_DIR gives as a relative path" {
    setup_sandbox_mock
    cp -R "$RALPH_SHARE_DIR" "$TEST_DIR/relative-share"
    RALPH_SHARE_DIR=relative-share run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/relative-share" "$HOME/.cache/ralph/sandbox/share/ralph"
}

@test "sandbox copies a relative RALPH_SHARE_DIR when CDPATH=. is set" {
    setup_sandbox_mock
    cp -R "$RALPH_SHARE_DIR" "$TEST_DIR/relative-share"
    CDPATH=. RALPH_SHARE_DIR=relative-share run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/relative-share" "$HOME/.cache/ralph/sandbox/share/ralph"
}

# ─── sandbox copy mounts ────────────────────────────────────────────────────
# devcontainer up --mount accepts no readonly key, so devcontainer.json holds
# the two read-only mounts and reads their sources from the environment.

@test "devcontainer.json mounts the script and share copies read-only" {
    local config="$BATS_TEST_DIRNAME/../share/ralph/container/devcontainer.json"
    local bin_mount share_mount
    bin_mount=$(jq -r '.mounts[] | select(contains("target=/usr/local/bin/ralph"))' "$config")
    share_mount=$(jq -r '.mounts[] | select(contains("target=/usr/local/share/ralph"))' "$config")
    [[ "$bin_mount" == "source=\${localEnv:RALPH_MOUNT_BIN},target=/usr/local/bin/ralph,type=bind,readonly" ]]
    [[ "$share_mount" == "source=\${localEnv:RALPH_MOUNT_SHARE},target=/usr/local/share/ralph,type=bind,readonly" ]]
}

@test "sandbox passes the copy paths to devcontainer up and mounts nothing else of ralph" {
    setup_sandbox_mock
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
    local up_call
    up_call=$(sed -n '1,/^---$/p' "$DEVCONTAINER_CALL_LOG")
    [[ "$up_call" == *$'\nRALPH_MOUNT_BIN='"$HOME/.cache/ralph/sandbox/bin/ralph"$'\n'* ]]
    [[ "$up_call" == *$'\nRALPH_MOUNT_SHARE='"$HOME/.cache/ralph/sandbox/share/ralph"$'\n---' ]]
    run ! grep -qE 'target=.*\.config/ralph|target=/usr/local' "$DEVCONTAINER_CALL_LOG"
}

@test "sandbox writes both copies before the first devcontainer call" {
    setup_sandbox_mock
    cat > "$TEST_DIR/mock-bin/devcontainer" << 'MOCKEOF'
#!/usr/bin/env bash
[[ -f "${RALPH_MOUNT_BIN-}" && -d "${RALPH_MOUNT_SHARE-}" ]] || exit 1
MOCKEOF
    [[ ! -e "$HOME/.cache/ralph/sandbox" ]]
    run "$RALPH" sandbox
    [[ "$status" -eq 0 ]]
}
