bats_require_minimum_version 1.5.0

export RALPH="$BATS_TEST_DIRNAME/../ralph"

# Tests assert ralph's host-side behaviour (e.g. the outside-container warning).
# When tests run inside the devcontainer DEVCONTAINER=true leaks in and silently
# flips that branch — unset it so every test sees the same host-side defaults.
unset DEVCONTAINER
# A RALPH_RUN_DIR leaked from an auto run would send every loop into one folder.
unset RALPH_RUN_DIR

# Source ralph's functions without its main dispatch, as resolve_prompt.bats does.
ralph_fn() {
    (
        export RALPH_CONFIG_DIR
        eval "$(sed '/^# Main dispatch/,$d' "$RALPH")"
        "$@"
    )
}

setup() {
    # bats leaves stdin attached: ralph's `[[ -t 0 ]]` guard would prompt and block.
    exec </dev/null

    TEST_DIR="$(mktemp -d)"
    cd "$TEST_DIR" || return 1
    git init --quiet
    git config user.email "test@test.com"
    git config user.name "Test"
    git commit --allow-empty -m "initial" --quiet

    export RALPH_CONFIG_DIR="$TEST_DIR/.ralph-config"
    mkdir -p "$RALPH_CONFIG_DIR/templates" "$RALPH_CONFIG_DIR/prompts"
    echo "# Progress" > "$RALPH_CONFIG_DIR/templates/PROGRESS.md"
    # Use the real plan template, not a stub: it carries the '## Items' heading
    # and a column-zero exemplar entry, and item counting depends on both.
    cp "$BATS_TEST_DIRNAME/../templates/IMPLEMENTATION_PLAN.md" \
        "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md"
    echo "# Plan prompt" > "$RALPH_CONFIG_DIR/prompts/plan.md"
    echo "# Build prompt" > "$RALPH_CONFIG_DIR/prompts/build.md"
    echo "# Review prompt" > "$RALPH_CONFIG_DIR/prompts/review.md"
    echo "# Retro prompt" > "$RALPH_CONFIG_DIR/prompts/retro.md"
    mkdir -p "$RALPH_CONFIG_DIR/skills/ralph-config"
    echo "# Config skill stub" > "$RALPH_CONFIG_DIR/skills/ralph-config/SKILL.md"

    # A backend reached without a test mock is a test bug, not a real API call.
    # Built once per run, not per test: the per-test cost is measurable.
    GUARD_BIN="${BATS_RUN_TMPDIR:-$TEST_DIR}/guard-bin"
    if [[ ! -x "$GUARD_BIN/claude" ]]; then
        mkdir -p "$GUARD_BIN"
        # Written first: the claude guard marks the directory complete.
        # `tick-open-item [marker]` resolves the first open item of the plan, as a build pass does.
        cat > "$GUARD_BIN/tick-open-item.$$" <<'TICK'
#!/usr/bin/env bash
plan=IMPLEMENTATION_PLAN.md
grep -q '^- \[ \]' "$plan" 2>/dev/null || exit 0
on=1
grep -qE '^## Items[[:space:]]*$' "$plan" && on=0
awk -v on="$on" -v marker="${1:-x}" '
    /^## Items[[:space:]]*$/ { on = 1 }
    on && !done && /^- \[ \]/ { sub(/^- \[ \]/, "- [" marker "]"); done = 1 }
    { print }' "$plan" > "$plan.tmp" && mv "$plan.tmp" "$plan"
TICK
        chmod +x "$GUARD_BIN/tick-open-item.$$"
        mv "$GUARD_BIN/tick-open-item.$$" "$GUARD_BIN/tick-open-item"
        local cli
        for cli in claude codex copilot pi; do
            printf '#!/usr/bin/env bash\necho "TEST BUG: %s reached an unmocked backend" >&2\nexit 99\n' "$cli" \
                > "$GUARD_BIN/$cli.$$"
            chmod +x "$GUARD_BIN/$cli.$$"
            mv "$GUARD_BIN/$cli.$$" "$GUARD_BIN/$cli"
        done
    fi
    export PATH="$GUARD_BIN:$PATH"
}

teardown() {
    rm -rf "$TEST_DIR"
}

create_gitignore() {
    printf "%s" "${1:-}" > .gitignore
}

# Helper: mock claude that streams JSONL events with controllable timing and
# exit code. The delays and the sentinel are what make live rendering
# observable: with MOCK_DELAY set the mock does not finish until well after its
# first event, and it announces its own finish by creating $MOCK_SENTINEL, so a
# test can prove a rendered line arrived before the backend exited.
# Knobs (all read at run time, so one mock serves every test):
#   MOCK_DELAY    seconds to sleep between events (default 0)
#   MOCK_SENTINEL path to touch just before exiting (default: none)
#   MOCK_EXIT     exit code (default 0)
# Every call ticks one open item, so a build over N open items resolves its queue in N calls.
create_streaming_backend() {
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
tick-open-item
# Snapshot $TMPDIR from inside the iteration: the per-run stream file only
# exists while the backend runs, so a test cannot see it after the EXIT trap.
[[ -n "${MOCK_TMP_LISTING:-}" ]] && ls -A "${TMPDIR:-/tmp}" > "$MOCK_TMP_LISTING"
echo '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"ls -la"}}]}}'
sleep "${MOCK_DELAY:-0}"
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"done here"}]}}'
sleep "${MOCK_DELAY:-0}"
# `result` carries the text too: the claude summary filter reads `.result`, so
# a result event without it renders a bare empty line on the --quiet path.
echo '{"type":"result","subtype":"success","duration_ms":1234,"duration_api_ms":1000,"num_turns":3,"result":"done here","session_id":"s1","total_cost_usd":0.02,"usage":{"input_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":50}}'
[[ -n "${MOCK_SENTINEL:-}" ]] && : > "$MOCK_SENTINEL"
exit "${exit_code:-${MOCK_EXIT:-0}}"
MOCK
    chmod +x "$TEST_DIR/bin/claude"
}

# Helper: shim `mkdir` to report success for a `*/logs/*` path without creating it.
create_metrics_mkdir_shim() {
    mkdir -p "$TEST_DIR/bin"
    local real_mkdir
    real_mkdir=$(command -v mkdir)
    {
        printf '#!/usr/bin/env bash\nREAL_MKDIR=%q\n' "$real_mkdir"
        cat <<'MOCK'
for arg in "$@"; do
    case "$arg" in */logs/*) exit 0 ;; esac
done
exec "$REAL_MKDIR" "$@"
MOCK
    } > "$TEST_DIR/bin/mkdir"
    chmod +x "$TEST_DIR/bin/mkdir"
}

# Helper: append one real open item to the plan. `ralph init` scaffolds a plan
# whose only column-zero entry is the exemplar under `## Entry Format`, and
# `plan_items_body` strips that, so an initialised workspace holds zero open
# items — and build hard-stops on a plan with no `- [ ]` line. Every build test
# that wants the loop to actually run must seed a real item first.
seed_open_item() {
    echo "- [ ] **Task**" >> IMPLEMENTATION_PLAN.md
}

# Helper: append N open items (default 5) with distinct titles. An item is identified by its
# title, so identical titles would let one tick make every later idle pass look resolved.
seed_items() {
    local i
    for ((i = 1; i <= ${1:-5}; i++)); do
        echo "- [ ] **Task $i**" >> IMPLEMENTATION_PLAN.md
    done
}

# Helper: append one real shipped item to the plan. Review hard-stops unless the
# plan holds at least one `- [x]` item and no `- [ ]` item, so a review or
# lifecycle test that wants phase 5/6 to run must seed a shipped item.
seed_shipped_item() {
    echo "- [x] **Shipped task**" >> IMPLEMENTATION_PLAN.md
    echo "  Spec: specs/mock.md item 1" >> IMPLEMENTATION_PLAN.md
}

# Helper: append one real entry to PROGRESS.md. Retro hard-stops unless the file
# holds a dated entry heading, and the template's exemplar heading never counts.
seed_progress_entry() {
    printf '### [2026-11-14 10:00] — Task\n\n**Summary:** Did a thing.\n' >> PROGRESS.md
}

# Helper: write a cycle base in repo_state format. Review hard-stops without
# .ralph/cycle-base, which build writes, so a review test that skips build seeds it.
seed_cycle_base() {
    mkdir -p .ralph
    printf '. %s\n' "$(git rev-parse -q --verify HEAD || echo -)" > .ralph/cycle-base
}

# Helper: create a repository at $1 with one commit. $1 may sit outside the workspace.
init_repo() {
    local path="$1"
    mkdir -p "$path"
    git -C "$path" init --quiet
    git -C "$path" config user.email "nested@test.com"
    git -C "$path" config user.name "Nested"
    git -C "$path" commit --allow-empty -m "nested initial" --quiet
}

# Helper: create a nested repository at $1 with one commit, and gitignore its top
# directory so the workspace repository never sees it.
nested_repo() {
    local path="$1"
    init_repo "$path"
    echo "${path%%/*}/" >> .gitignore
}

# Helper: add a bare repository as origin and leave HEAD on a fresh branch.
add_bare_origin() {
    git init --bare --quiet "$TEST_DIR/remote.git"
    git remote add origin "$TEST_DIR/remote.git"
    # A host's global pre-push hook can refuse a push of main or master.
    git checkout --quiet -b push-branch
}

# Helper: phase-aware, committing mock backend. Unlike create_streaming_backend,
# which ticks but never commits, it moves HEAD, which a lifecycle test needs:
# build's noop exit watches HEAD and item resolution, and plan/review converge
# on the plan's hash. It reads the prompt
# on stdin — the config dir gives each mode a distinct body (plan.md/build.md/
# review.md above) — and acts by mode:
#   plan   append one item on the first pass only, so the second pass converges
#   build  append a dated PROGRESS.md entry, tick one open item and commit, moving HEAD
#   review append one finding on the first pass only, unless MOCK_REVIEW_NOOP
#   retro  change nothing, so the pass is idle
# Knobs (read at run time):
#   MOCK_EXIT         exit code (default 0) — forces a phase to fail
#   MOCK_REVIEW_NOOP  when set, review files nothing (phase 6 then skips)
#   MOCK_RETRO_EXIT   exit code of the retro pass only, overriding MOCK_EXIT
#   MOCK_NO_COMMIT    build ticks and logs progress but commits nothing
#   MOCK_BUILD_IDLE   build changes nothing
#   MOCK_RM_PROGRESS  mode (plan, build, review or retro) whose pass deletes PROGRESS.md
#   MOCK_DROP_ITEM    build deletes each open item whose title line holds this text, field lines too
#   MOCK_APPEND_ITEM  build appends an open item of this title, unless the plan holds it already
create_committing_backend() {
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
prompt=$(cat)
plan=IMPLEMENTATION_PLAN.md
if echo "$prompt" | grep -qi 'plan prompt'; then
    mode=plan
    grep -q 'mock-planned-item' "$plan" 2>/dev/null || \
        printf -- '- [ ] **mock-planned-item**\n  Spec: specs/mock.md item 1\n' >> "$plan"
elif echo "$prompt" | grep -qi 'build prompt'; then
    mode=build
    if [[ -z "${MOCK_BUILD_IDLE:-}" ]]; then
        # Retro hard-stops without a dated entry, which init's template never holds.
        printf '### [2026-11-14 10:00] — Mock build\n\n**Summary:** Built.\n' >> PROGRESS.md
        if [[ -n "${MOCK_DROP_ITEM:-}" ]]; then
            awk '
                /^## Items[[:space:]]*$/ { on = 1 }
                dropping && /^[[:space:]]/ { next }
                { dropping = 0 }
                on && /^- \[ \]/ && index($0, ENVIRON["MOCK_DROP_ITEM"]) { dropping = 1; next }
                { print }' "$plan" > "$plan.tmp" && mv "$plan.tmp" "$plan"
        fi
        if [[ -n "${MOCK_APPEND_ITEM:-}" ]]; then
            grep -qF "**$MOCK_APPEND_ITEM**" "$plan" 2>/dev/null || \
                printf -- '- [ ] **%s**\n' "$MOCK_APPEND_ITEM" >> "$plan"
        fi
        tick-open-item
        if [[ -z "${MOCK_NO_COMMIT:-}" ]]; then
            echo "build" >> mock-build-output.txt
            git add mock-build-output.txt
            git commit -q -m "mock build commit" >/dev/null 2>&1
        fi
    fi
elif echo "$prompt" | grep -qi 'review prompt'; then
    mode=review
    if [[ -z "${MOCK_REVIEW_NOOP:-}" ]]; then
        grep -q 'mock-review-finding' "$plan" 2>/dev/null || \
            echo '- [ ] **mock-review-finding**' >> "$plan"
    fi
elif echo "$prompt" | grep -qi 'retro prompt'; then
    mode=retro
    exit_code="${MOCK_RETRO_EXIT:-}"
fi
[[ -z "${MOCK_RM_PROGRESS:-}" || "${mode:-}" != "$MOCK_RM_PROGRESS" ]] || rm -f PROGRESS.md
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"done here"}]}}'
echo '{"type":"result","subtype":"success","duration_ms":1,"duration_api_ms":1,"num_turns":1,"result":"done here","session_id":"s1","total_cost_usd":0.0,"usage":{"input_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":1}}'
exit "${exit_code:-${MOCK_EXIT:-0}}"
MOCK
    chmod +x "$TEST_DIR/bin/claude"
}

# Helper: mock backend that sources $TEST_DIR/script/<n> on iteration n, counting calls
# in $TEST_DIR/call_count. Register snippets with on_iteration; an iteration with none does nothing.
create_scripted_backend() {
    mkdir -p "$TEST_DIR/bin" "$TEST_DIR/script"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
cat > /dev/null
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
[[ -f "$TEST_DIR/script/\$count" ]] && . "$TEST_DIR/script/\$count"
echo '{"type":"result","result":"done"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"
}

# Helper: register the snippet for iteration $1.
on_iteration() {
    local n="$1"; shift
    printf '%s\n' "$*" > "$TEST_DIR/script/$n"
}

# Helper: name the config directory by a relative path, so a card row that prints it
# stays within the card width however long TMPDIR is.
use_relative_config_dir() {
    export RALPH_CONFIG_DIR=.ralph-config
}

# Helper: build a PATH that hides a specific command. On NixOS and Ubuntu,
# coreutils share a directory, so hiding one command may hide others.
path_without() {
    local cmd="$1"
    echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/$cmd" ]] || printf "%s:" "$dir"
    done
}

# Helper: skip a test that parses a config file when mikefarah yq v4 is absent
# (specs/019-phase-config.md §13).
require_yq_or_skip() {
    local version_line
    version_line=$(yq --version 2>/dev/null) || skip "yq is not on PATH"
    [[ "$version_line" == *mikefarah* && "$version_line" =~ version\ v?4\. ]] \
        || skip "yq on PATH is not mikefarah yq v4: $version_line"
}

# Helper: put a yq on PATH that prints the given version line.
create_fake_yq() {
    mkdir -p "$TEST_DIR/bin"
    printf '#!/usr/bin/env bash\necho "%s"\n' "$1" > "$TEST_DIR/bin/yq"
    chmod +x "$TEST_DIR/bin/yq"
}

# Helper: print the LABEL row of the run card titled TITLE found in TEXT, spaces squeezed.
card_row() {
    local label="$1" text="$2" title="$3"
    awk -v label="$label" -v title="━━ ralph $title " '
        !inside { if (index($0, title) == 1) inside = 1; next }
        substr($0, 1, 1) == "━" { exit }
        substr($0, 3, length(label) + 1) == label ":" {
            gsub(/ +/, " "); sub(/^ /, ""); print; exit
        }' <<< "$text"
}

# Helper: run a command with stdin, stdout and stderr on a pseudo-terminal, as `run` does.
# Sets $status and $output, with the terminal's carriage returns removed.
run_on_tty() {
    [[ "$(script --version 2>/dev/null)" == *util-linux* ]] \
        || skip "script from util-linux is not on PATH"
    script -qefc true /dev/null > /dev/null 2>&1 \
        || skip "script cannot open a pseudo-terminal"
    local wrapper="$BATS_TEST_TMPDIR/tty-wrapper.sh"
    printf '#!/usr/bin/env bash\ncd %q || exit 1\nexec' "$PWD" > "$wrapper"
    printf ' %q' "$@" >> "$wrapper"
    printf '\n' >> "$wrapper"
    chmod +x "$wrapper"
    run script -qefc "$wrapper" /dev/null
    output=${output//$'\r'/}
}

card_line_widths() {
    local LC_ALL=C line char
    while IFS= read -r line; do
        line=$(printf '%s' "$line" | sed $'s/\e\\[[0-9;]*m//g')
        case $line in
            "━"* | "─"* | "▶"* | "  "*) ;;
            *) continue ;;
        esac
        for char in ─ ━ … ▶ ·; do
            line=${line//"$char"/x}
        done
        echo "${#line}"
    done
}
