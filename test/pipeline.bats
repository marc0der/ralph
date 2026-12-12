#!/usr/bin/env bats

load test_helper

# Create a nested repository at $1 with one commit, gitignore its top directory,
# give it a bare origin under $TEST_DIR/remotes, and check out nested-branch.
nested_push_repo() {
    local path="$1"
    nested_repo "$path"
    git init --bare --quiet "$TEST_DIR/remotes/$path.git"
    git -C "$path" remote add origin "$TEST_DIR/remotes/$path.git"
    git -C "$path" checkout --quiet -b nested-branch
}

# Mock backend that commits in each space-separated path in $MOCK_NESTED_REPOS
# and touches nothing in the workspace.
create_nested_push_backend() {
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
for repo in $MOCK_NESTED_REPOS; do
    git -C "$repo" commit --allow-empty -m "nested work" --quiet
done
echo '{"type":"result","result":"done"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"
}

# --- Verbose output content ---

@test "dry-run output includes the backend command line by default" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -n 1
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run: claude -p"* ]]
}

# --- Quiet flag ---

@test "plan accepts -q under --dry-run" {
    "$RALPH" init
    run "$RALPH" plan --dry-run -n 1 -g "the goal" -q
    [[ "$status" -eq 0 ]]
}

@test "plan accepts --quiet under --dry-run" {
    "$RALPH" init
    run "$RALPH" plan --dry-run -n 1 -g "the goal" --quiet
    [[ "$status" -eq 0 ]]
}

@test "build accepts -q under --dry-run" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -n 1 -q
    [[ "$status" -eq 0 ]]
}

@test "build accepts --quiet under --dry-run" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -n 1 --quiet
    [[ "$status" -eq 0 ]]
}

@test "review accepts -q under --dry-run" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" review --dry-run -q
    [[ "$status" -eq 0 ]]
}

@test "review accepts --quiet under --dry-run" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" review --dry-run --quiet
    [[ "$status" -eq 0 ]]
}

@test "build accepts --verbose under --dry-run" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run --verbose
    [[ "$status" -eq 0 ]]
}

@test "build rejects -q with --verbose in either order" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -q --verbose
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --verbose cannot be combined with --quiet."* ]]
    run "$RALPH" build --dry-run --verbose --quiet
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --quiet cannot be combined with --verbose."* ]]
}

@test "build rejects --no-metrics with --metrics in either order" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run --no-metrics --metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --metrics cannot be combined with --no-metrics."* ]]
    run "$RALPH" build --dry-run --metrics --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --no-metrics cannot be combined with --metrics."* ]]
}

@test "build rejects --skip-push with --push in either order" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run --skip-push --push
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --push cannot be combined with --skip-push."* ]]
    run "$RALPH" build --dry-run --push --skip-push
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --skip-push cannot be combined with --push."* ]]
}

@test "build accepts a repeated flag of one pair" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -q --quiet --push --push --metrics --metrics
    [[ "$status" -eq 0 ]]
}

@test "build rejects an effort outside the backend's levels" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -e bogus
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: effort 'bogus' is not a claude level; use one of: low medium high xhigh max."* ]]
}

@test "build checks --effort against the resolved backend" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -b pi --effort max
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: effort 'max' is not a pi level; use one of: off minimal low medium high xhigh."* ]]
}

@test "build passes the effort to the backend command" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -e high
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"--effort high"* ]]
}

@test "build adds no effort flag for codex when -e is absent" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -b codex
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"model_reasoning_effort"* ]]
}

@test "build rejects -v" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build -v
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"ralph: invalid option -- 'v'"* || "$output" == *"ralph: invalid option -- v"* ]]
}

# --- Pipeline failure: backend exits non-zero ---

@test "pipeline failure (backend exits non-zero) produces error with iteration and exit code" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
exit 42
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 42 ]]
    [[ "$output" == *"backend command failed"* ]]
    [[ "$output" == *"iteration 1"* ]]
    [[ "$output" == *"exit code 42"* ]]
}

# --no-metrics is what makes this the no-retained-stream case: the iteration
# streams to the per-run temp file, which the EXIT trap deletes, so there is
# nothing to name and another run is the only way to see the output.
@test "pipeline failure error message suggests dropping --quiet and --dry-run" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --no-metrics --quiet
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"or re-run without --quiet for full diagnostics"* ]]
    [[ "$output" == *"--dry-run"* ]]
}

@test "a backend failure by default under --no-metrics prints no --quiet hint" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --no-metrics
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"Hint: re-run with --dry-run to inspect the prompt"* ]]
    [[ "$output" != *"re-run without --quiet"* ]]
}

# --- Pipeline failure: jq parse failure ---

@test "jq failure is reported distinctly from a backend failure" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo "this is not valid json"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"jq parse failure"* ]]
    [[ "$output" != *"backend command failed"* ]]
}

@test "a jq failure under --quiet --no-metrics hints to re-run without --quiet" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo "this is not valid json"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --quiet --no-metrics
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"jq parse failure"* ]]
    [[ "$output" == *"Hint: re-run without --quiet to see raw backend output before jq processing"* ]]
}

@test "a jq failure by default under --no-metrics prints no --quiet hint" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo "this is not valid json"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --no-metrics
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"jq parse failure"* ]]
    [[ "$output" != *"re-run without --quiet"* ]]
}

# --- Backend stderr visibility ---

@test "backend stderr remains visible under --quiet" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo "stderr message from backend" >&2
echo '{"type":"result","result":"done"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --quiet
    [[ "$output" == *"stderr message from backend"* ]]
    [[ "$output" != *"=== Backend stderr ==="* ]]
}

# --- Quiet, non-failure: no extra output ---

@test "--quiet non-failure run produces no extra verbose output" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"hello world"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push --quiet
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Backend command:"* ]]
    [[ "$output" != *"Exit codes"* ]]
    [[ "$output" != *"Raw stream"* ]]
    [[ "$output" == *"hello world"* ]]
}

# --- Codex jq filter tests ---

@test "codex jq filter extracts agent_message text from realistic JSONL" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"I fixed the bug in main.py"}}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"I fixed the bug in main.py"* ]]
}

@test "codex jq filter takes last agent_message when multiple exist" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"Starting work on the fix"}}'
echo '{"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"All done, tests pass"}}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"All done, tests pass"* ]]
    [[ "$output" != *"Starting work on the fix"* ]]
}

@test "codex jq filter falls back to command transcript when no agent_message" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"item.completed","item":{"id":"item_0","type":"command_execution","status":"completed","command":"rg -n TODO","aggregated_output":"README.md:1:TODO"}}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *'$ rg -n TODO'* ]]
    [[ "$output" == *"README.md:1:TODO"* ]]
}

@test "codex jq filter includes multiple completed commands in transcript" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"item.completed","item":{"id":"item_0","type":"command_execution","status":"completed","command":"rg -n TODO","aggregated_output":"README.md:1:TODO"}}'
echo '{"type":"item.completed","item":{"id":"item_1","type":"command_execution","status":"completed","command":"ls","aggregated_output":"README.md\\nralph"}}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *'$ rg -n TODO'* ]]
    [[ "$output" == *"README.md:1:TODO"* ]]
    [[ "$output" == *'$ ls'* ]]
    [[ "$output" == *"README.md"* ]]
    [[ "$output" == *"ralph"* ]]
}

@test "codex jq filter prefers agent_message over command transcript" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"item.completed","item":{"id":"item_0","type":"command_execution","status":"completed","command":"rg -n TODO","aggregated_output":"README.md:1:TODO"}}'
echo '{"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"Summary complete"}}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Summary complete"* ]]
    [[ "$output" != *'$ rg -n TODO'* ]]
}

@test "codex jq filter returns empty output when no items exist" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"thread.started","thread_id":"thread_abc123"}'
echo '{"type":"turn.started"}'
echo '{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":50,"output_tokens":200}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    if echo "$output" | grep -q '^\$ '; then return 1; fi
    [[ "$output" != *"Summary complete"* ]]
}

# --- Copilot jq filter tests ---

@test "copilot jq filter extracts assistant.message content from realistic JSONL" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/copilot" <<'MOCK'
#!/usr/bin/env bash
echo '{"id":"e1","timestamp":"2026-01-01T00:00:00Z","parentId":null,"ephemeral":false,"type":"assistant.turn_start","data":{}}'
echo '{"id":"e2","timestamp":"2026-01-01T00:00:01Z","parentId":null,"ephemeral":true,"type":"assistant.message_delta","data":{"delta":"Fixed "}}'
echo '{"id":"e3","timestamp":"2026-01-01T00:00:02Z","parentId":null,"ephemeral":false,"type":"assistant.message","data":{"messageId":"m1","content":"Fixed the bug in main.py","toolRequests":[],"outputTokens":42,"phase":"response"}}'
echo '{"id":"e4","timestamp":"2026-01-01T00:00:03Z","parentId":null,"ephemeral":false,"type":"assistant.usage","data":{}}'
echo '{"id":"e5","timestamp":"2026-01-01T00:00:04Z","parentId":null,"ephemeral":false,"type":"assistant.turn_end","data":{}}'
MOCK
    chmod +x "$TEST_DIR/bin/copilot"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b copilot --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Fixed the bug in main.py"* ]]
}

@test "copilot jq filter falls back to tool.execution_complete transcript when no assistant.message" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/copilot" <<'MOCK'
#!/usr/bin/env bash
echo '{"id":"e1","timestamp":"2026-01-01T00:00:00Z","parentId":null,"ephemeral":false,"type":"assistant.turn_start","data":{}}'
echo '{"id":"e2","timestamp":"2026-01-01T00:00:01Z","parentId":null,"ephemeral":false,"type":"tool.execution_start","data":{"toolName":"shell"}}'
echo '{"id":"e3","timestamp":"2026-01-01T00:00:02Z","parentId":null,"ephemeral":false,"type":"tool.execution_complete","data":{"success":true,"result":{"content":"README.md:1:TODO"}}}'
echo '{"id":"e4","timestamp":"2026-01-01T00:00:03Z","parentId":null,"ephemeral":false,"type":"tool.execution_complete","data":{"success":true,"result":{"content":"main.py:42:FIXME"}}}'
echo '{"id":"e5","timestamp":"2026-01-01T00:00:04Z","parentId":null,"ephemeral":false,"type":"session.idle","data":{}}'
MOCK
    chmod +x "$TEST_DIR/bin/copilot"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b copilot --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"README.md:1:TODO"* ]]
    [[ "$output" == *"main.py:42:FIXME"* ]]
}

@test "copilot jq filter prefers assistant.message over tool transcript" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/copilot" <<'MOCK'
#!/usr/bin/env bash
echo '{"id":"e1","timestamp":"2026-01-01T00:00:00Z","parentId":null,"ephemeral":false,"type":"tool.execution_complete","data":{"success":true,"result":{"content":"README.md:1:TODO"}}}'
echo '{"id":"e2","timestamp":"2026-01-01T00:00:01Z","parentId":null,"ephemeral":false,"type":"assistant.message","data":{"messageId":"m1","content":"Summary complete","toolRequests":[],"outputTokens":12,"phase":"response"}}'
MOCK
    chmod +x "$TEST_DIR/bin/copilot"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b copilot --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Summary complete"* ]]
    [[ "$output" != *"README.md:1:TODO"* ]]
}

# --- Pi jq filter tests ---

@test "pi jq filter extracts assistant text from agent_end" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/pi" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"session","version":3,"id":"abc","timestamp":"2026-01-01T00:00:00Z","cwd":"/tmp"}'
echo '{"type":"agent_end","messages":[{"role":"user","content":[{"type":"text","text":"hi"}]},{"role":"assistant","content":[{"type":"text","text":"hello from pi"}]}],"willRetry":false}'
MOCK
    chmod +x "$TEST_DIR/bin/pi"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b pi --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"hello from pi"* ]]
}

@test "pi jq filter takes the last agent_end when auto-retry emits two" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/pi" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"session","version":3,"id":"abc","timestamp":"2026-01-01T00:00:00Z","cwd":"/tmp"}'
echo '{"type":"agent_end","messages":[{"role":"assistant","content":[{"type":"text","text":"interim"}]}],"willRetry":true}'
echo '{"type":"agent_end","messages":[{"role":"assistant","content":[{"type":"text","text":"final answer"}]}],"willRetry":false}'
MOCK
    chmod +x "$TEST_DIR/bin/pi"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b pi --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"final answer"* ]]
    [[ "$output" != *"interim"* ]]
}

@test "pi jq filter falls back to bash tool transcript when no assistant text" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/pi" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"session","version":3,"id":"abc","timestamp":"2026-01-01T00:00:00Z","cwd":"/tmp"}'
echo '{"type":"agent_end","messages":[{"role":"assistant","content":[{"type":"toolCall","id":"call1","name":"bash","arguments":{"command":"ls"}}]},{"role":"toolResult","toolCallId":"call1","toolName":"bash","content":[{"type":"text","text":"README.md ralph"}],"isError":false}],"willRetry":false}'
MOCK
    chmod +x "$TEST_DIR/bin/pi"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b pi --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *'$ ls'* ]]
    [[ "$output" == *"README.md ralph"* ]]
}

@test "pi jq filter emits empty when no assistant text and no successful tool results" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/pi" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"session","version":3,"id":"abc","timestamp":"2026-01-01T00:00:00Z","cwd":"/tmp"}'
echo '{"type":"agent_end","messages":[{"role":"assistant","content":[{"type":"toolCall","id":"call1","name":"bash","arguments":{"command":"false"}}]},{"role":"toolResult","toolCallId":"call1","toolName":"bash","content":[{"type":"text","text":"command failed"}],"isError":true}],"willRetry":false}'
MOCK
    chmod +x "$TEST_DIR/bin/pi"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b pi --skip-push
    [[ "$status" -eq 0 ]]
    if echo "$output" | grep -q '^\$ '; then return 1; fi
    [[ "$output" != *"command failed"* ]]
}

# --- Stdin prompt: codex passes prompt as CLI arg, claude pipes via stdin ---

@test "codex dry-run shows prompt as a positional argument in the command line" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -n 1 -b codex
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run: codex exec"*"<prompt>"* ]]
}

@test "claude dry-run does NOT show prompt as a positional argument" {
    "$RALPH" init
    seed_open_item
    run "$RALPH" build --dry-run -n 1
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run: claude -p"* ]]
    local dryrun_line
    dryrun_line=$(echo "$output" | grep '\[dry-run\] Would run:')
    [[ "$dryrun_line" != *"<prompt>"* ]]
}

@test "codex mock backend receives the prompt as a CLI argument (not on stdin)" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    local argfile="$TEST_DIR/received_arg.txt"
    cat > "$TEST_DIR/bin/codex" <<MOCK
#!/usr/bin/env bash
echo "\${@: -1}" > "$argfile"
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"done"}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ -f "$argfile" ]]
    local received_arg
    received_arg=$(<"$argfile")
    [[ -n "$received_arg" ]]
    [[ "$received_arg" == *"Build"* ]] || [[ "$received_arg" == *"build"* ]] || [[ ${#received_arg} -gt 10 ]]
}

@test "claude mock backend receives the prompt on stdin (not as a CLI argument)" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    local stdinfile="$TEST_DIR/received_stdin.txt"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
cat > "$stdinfile"
echo '{"type":"result","result":"done"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ -f "$stdinfile" ]]
    local received_stdin
    received_stdin=$(<"$stdinfile")
    [[ -n "$received_stdin" ]]
}

# --- Verbose mode: exit codes shown ---

@test "output includes exit codes after each iteration by default" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"ok"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Exit codes"* ]]
    [[ "$output" == *"backend: 0"* ]]
    [[ "$output" == *"jq: 0"* ]]
}

# --- Verbose mode: backend command shown ---

@test "output includes backend command before execution by default" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"ok"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Backend command: claude"* ]]
}

# --- Verbose mode: live stream rendering ---

# Live rendering is the whole point of the tee pipeline: without it a long
# iteration looks idle until the backend exits. Rendered lines go to stderr so
# stdout keeps carrying only the per-iteration summary, which is why every test
# in this section needs --separate-stderr to tell the two apart.

@test "tool calls render live on stderr by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"→ Bash ls -la"* ]]
}

@test "assistant text renders live on stderr by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"done here"* ]]
}

# The default path must stay quiet. The mock's result event repeats the text as
# `.result`, because that is the field the claude summary filter reads — so this
# also proves the summary survives the live-render branch being skipped.
@test "--quiet run renders no live lines but still prints the summary" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push --quiet
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"→ Bash ls -la"* ]]
    [[ "$stderr" != *"→ Bash ls -la"* ]]
    [[ "$stderr" != *"Raw stream: "* ]]
    [[ "$output" == *"done here"* ]]
}

# jq's `//` substitutes null and false only, so it never guards against a field
# arriving with the wrong type. A raise inside the content iteration discards
# every *remaining* item of that event, so one odd tool input used to swallow
# the assistant text that followed it. Both halves are asserted here.
@test "a tool call whose input has the wrong type renders by default" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"before it"},{"type":"tool_use","id":"t1","name":"Bash","input":{"command":["ls","-la"]}},{"type":"text","text":"after it"}]}}'
echo '{"type":"result","subtype":"success","duration_ms":1234,"result":"done here"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *'→ Bash ["ls","-la"]'* ]]
    [[ "$stderr" == *"after it"* ]]
}

# Every other live-rendering test drives the claude filter, so a broken pi
# filter would stay invisible until someone ran the pi backend for real. pi
# takes its prompt on stdin, so the mock drains it before emitting — an
# undrained pipe leaves ralph writing into a closed reader. The events are
# pi-shaped: tool_execution_start carries toolName/args flat on itself, unlike
# the nested toolCall items the summary filter reads from agent_end.
@test "pi tool calls render live on stderr by default" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/pi" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo '{"type":"turn_start","turn":1}'
echo '{"type":"tool_execution_start","toolCallId":"call1","toolName":"bash","args":{"command":"ls -la"}}'
echo '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"listed the files"}]}}'
echo '{"type":"agent_end","messages":[{"role":"assistant","content":[{"type":"text","text":"listed the files"}]}],"willRetry":false}'
MOCK
    chmod +x "$TEST_DIR/bin/pi"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 -b pi --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"→ bash ls -la"* ]]
    [[ "$output" == *"listed the files"* ]]
}

# --- Verbose mode: raw stream pointer vs raw dump ---

# Section 7 of the spec gives the default output two mutually exclusive forms per
# iteration. A stream the run retains and has already rendered live prints as a
# one-line path, because re-printing it would bury the live output. Everything
# else keeps the raw dump. These tests pin which form each case gets, so a
# change to one condition cannot silently collapse both into the same output.

@test "the raw stream path prints by default, not the raw JSON body" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"Raw stream:"* ]]
    [[ "$stderr" == *"iter-001.stream.jsonl"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    # The rendered lines carry no JSON punctuation, so a raw event on fd 2 can
    # only have come from a dump the pointer was meant to replace.
    [[ "$stderr" != *'"type":"assistant"'* ]]
}

# codex ships no BACKEND_JQ_LIVE, so nothing renders live, yet a dump of every
# pass would bury the summary. The mock must not read stdin: codex sets
# BACKEND_STDIN_PROMPT=false, so nothing feeds the pipe and a `cat` would block.
@test "a backend without a live filter prints the raw stream path" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"codex done"}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"codex done"* ]]
    [[ "$stderr" == *"Raw stream: "*"iter-001.stream.jsonl"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"item.completed"'* ]]
}

# With metrics off codex's stream lives in the per-run temp file, so the
# pointer has no file to name.
@test "a backend without a live filter names no stream under --no-metrics" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"codex done"}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 -b codex --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"Raw stream not retained"* ]]
    [[ "$stderr" != *"Raw stream:"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"item.completed"'* ]]
}

# An exported BACKEND_JQ_LIVE used to reach a backend that ships none, because
# both read sites spelled it ${BACKEND_JQ_LIVE:-} and resolve_backend never
# cleared it. An ambient export — a stale shell variable, a CI env block, a
# devcontainer remoteEnv entry — therefore chose codex's code path and its
# diagnostics. backend_codex now assigns "", which wins over the environment.
@test "an exported BACKEND_JQ_LIVE does not reach a backend without one" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"codex done"}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    BACKEND_JQ_LIVE='if .item.type == "agent_message" then "  LEAKED " + .item.text else empty end' \
        PATH="$TEST_DIR/bin:$PATH" \
        run --separate-stderr "$RALPH" build -n 1 -b codex --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"codex done"* ]]
    # The leaked filter never runs, so nothing renders and no failed render
    # falls back to the raw dump.
    [[ "$stderr" != *"LEAKED"* ]]
    [[ "$stderr" == *"Raw stream:"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"item.completed"'* ]]
}

# With metrics off the stream lives in the per-run temp file, which the EXIT
# trap deletes — so a pointer to it would name a file the user cannot open.
# Rendering is unaffected by that, though: --no-metrics only removes the path.
# Keying the dump on retention made this run render every event live and then
# print the whole stream again, burying the live output it had just produced.
@test "--no-metrics renders live and names no stream by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend
    mkdir -p "$TEST_DIR/tmp"

    MOCK_TMP_LISTING="$TEST_DIR/tmpdir-listing" TMPDIR="$TEST_DIR/tmp" \
        PATH="$TEST_DIR/bin:$PATH" \
        run --separate-stderr "$RALPH" build -n 1 --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"→ Bash ls -la"* ]]
    [[ "$stderr" == *"Raw stream not retained"* ]]
    # One form per iteration: the rendered lines are the output, so neither the
    # dump header nor any raw event body may follow them.
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"result"'* ]]
    [[ "$stderr" != *"Raw stream:"* ]]
    # The mock listed $TMPDIR mid-iteration, so the stream file has to be there:
    # an explicit mktemp template is what makes the temp path exist at all, and
    # without it every --no-metrics run silently falls to variable capture.
    grep -q '^ralph\.' "$TEST_DIR/tmpdir-listing"
    # ralph names the stream ralph.XXXXXXXXXX and is the only mktemp caller, so
    # anything left under this private TMPDIR is a leaked stream file.
    [[ -z "$(find "$TEST_DIR/tmp" -maxdepth 1 -name 'ralph.*' -print -quit)" ]]
}

# An unwritable metrics directory degrades the run to the same per-run temp
# file --no-metrics uses, while metrics stay nominally requested. The pointer
# has to follow the file, not the flag: a path under a directory the run never
# created, or one the EXIT trap deletes, is a path the user cannot open.
@test "unwritable metrics renders live and names no stream" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    # A file squatting on the path denies the mkdir even when tests run as
    # root, where chmod-based denial does not bite (same idiom as
    # test/metrics.bats "metrics failure does not fail the loop").
    mkdir -p .ralph
    touch .ralph/logs

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    rm -f .ralph/logs

    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"metrics disabled for this run"* ]]
    [[ "$stderr" != *"Raw stream:"* ]]
    [[ "$stderr" == *"Raw stream not retained"* ]]
    [[ "$stderr" == *"→ Bash ls -la"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"result"'* ]]
}

# The case above never reaches the degrade path: a failed `mkdir -p` disables
# metrics outright, so the pointer was already off. This one holds metrics
# enabled while the stream file underneath is unwritable — a `mkdir` shim
# reports success for the metrics directory without creating it, which denies
# the write even when tests run as root. Only here does the pointer condition
# have to look at where `raw_file` sits rather than at the metrics flag.
@test "a metrics run degraded to the temp file names no stream" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    create_metrics_mkdir_shim

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    # Metrics stayed enabled: the run still announced its metrics file and only
    # failed when it tried to write into the directory that was never created.
    [[ "$(card_row metrics "$stderr" build)" == "metrics: on .ralph/logs/"* ]]
    [[ "$stderr" == *"metrics capture failed for iteration 1"* ]]
    # The stream fell back to the per-run temp file, which the EXIT trap
    # deletes, so its path must not be offered as something to inspect. The
    # renderer still ran, so the live lines stay the iteration's only form.
    [[ "$stderr" != *"Raw stream:"* ]]
    [[ "$stderr" == *"Raw stream not retained"* ]]
    [[ "$stderr" == *"→ Bash ls -la"* ]]
    [[ "$stderr" != *"Raw backend output:"* ]]
    [[ "$stderr" != *'"type":"result"'* ]]
    # The degrade is a decision, not a fault, so it must be silent apart from
    # ralph's own metrics warning. Bash applies redirections left to right, so
    # the writability probe used to open the file before 2>/dev/null could
    # cover it, and leaked `.../iter-001.stream.jsonl: No such file or
    # directory` on to stderr — a shell error naming a file ralph deliberately
    # stopped using, with no ralph prefix to tell the user it was handled.
    [[ "$stderr" != *"No such file or directory"* ]]
}

# The renderer swallows jq's diagnostics with 2>/dev/null and drains the pipe
# with `|| cat`, so a filter that never compiled looks exactly like one that
# rendered every event: exit 0, no output. Combined with the pointer, that made
# a default run print *less* than it did before live rendering existed — a single
# `Raw stream:` line and nothing else. The drain now ends in `false`
# so ${st[2]} carries the renderer's verdict, and a dead renderer gives the
# dump back. A jq shim that fails only for the -rR call stands in for the real
# causes: a typo in a future BACKEND_JQ_LIVE, or a jq built without Oniguruma,
# where the filters' `gsub` is absent.
@test "a broken live filter falls back to the raw dump" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    local real_jq
    real_jq=$(command -v jq)
    {
        printf '#!/usr/bin/env bash\nREAL_JQ=%q\n' "$real_jq"
        cat <<'MOCK'
for arg in "$@"; do
    case "$arg" in -rR) exit 3 ;; esac
done
exec "$REAL_JQ" "$@"
MOCK
    } > "$TEST_DIR/bin/jq"
    chmod +x "$TEST_DIR/bin/jq"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    # The renderer is not the backend: its failure must not end the iteration.
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"live rendering failed on iteration 1"* ]]
    [[ "$stderr" != *"Raw stream:"* ]]
    [[ "$stderr" == *"Raw backend output:"* ]]
    [[ "$stderr" == *'"type":"result"'* ]]
    # Nothing rendered, so the dump is the only copy the user gets.
    [[ "$stderr" != *"→ Bash ls -la"* ]]
    # The summary filter runs through the real jq, so the iteration still
    # reports its result.
    [[ "$output" == *"done here"* ]]
}

# `ralph init` gitignores .ralph, so an agent that tidies with `git clean -xfd`
# — or that removes .ralph itself — takes the stream file with it while the
# iteration is still running. The write survives (the fd outlives the unlink),
# but every later read by path fails. Under `set -euo pipefail` the unguarded
# `cat` in the default dump killed the run outright, with cat's own message as
# the only diagnostic and no further iterations. Both reads of the path are now
# guarded, so a local file fault degrades one iteration instead of the run.
@test "a removed stream file does not stop the loop by default" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo '{"type":"result","result":"done"}'
rm -rf .ralph/logs
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    # A failing live filter takes the raw-dump branch, the one that reads the
    # file back.
    local real_jq
    real_jq=$(command -v jq)
    {
        printf '#!/usr/bin/env bash\nREAL_JQ=%q\n' "$real_jq"
        cat <<'MOCK'
for arg in "$@"; do
    case "$arg" in -rR) exit 3 ;; esac
done
exec "$REAL_JQ" "$@"
MOCK
    } > "$TEST_DIR/bin/jq"
    chmod +x "$TEST_DIR/bin/jq"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 2 --skip-push
    [[ "$status" -eq 0 ]]
    # Reaching iteration 2 is the whole point: before the guards the run ended
    # inside iteration 1.
    [[ "$output" == *"── 2/2 ── "* ]]
    [[ "$stderr" == *"Raw stream unavailable:"* ]]
    [[ "$stderr" == *"iter-001.stream.jsonl"* ]]
    # cat's own complaint is the diagnostic the guard replaces; the loop's
    # warning names the file instead.
    [[ "$stderr" == *"is missing or empty after iteration 1"* ]]
    run ! grep -q 'cat:.*No such file or directory' <<<"$stderr"
}

# --- Verbose mode: exit codes and stderr isolation ---

# The tee pipeline puts two more processes between the backend and the shell,
# so a plain `$?` would report the renderer's status instead of the backend's.
# These two tests pin the contracts that arrangement puts at risk: the backend
# exit code must still reach the caller through PIPESTATUS (spec section 5),
# and backend stderr must stay out of the raw stream file that the summary
# filter and the metrics reader both parse (spec section 1). The --quiet
# counterpart of the first test is "pipeline failure (backend exits non-zero)"
# above, which never enters the tee branch.

@test "backend exit code survives the tee pipeline by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    MOCK_EXIT=42 PATH="$TEST_DIR/bin:$PATH" \
        run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 42 ]]
    # The rendered line proves the run went through the tee branch, so the
    # status below is PIPESTATUS[0] and not a plain command's exit code.
    [[ "$stderr" == *"→ Bash ls -la"* ]]
    [[ "$stderr" == *"backend command failed"* ]]
    [[ "$stderr" == *"iteration 1"* ]]
    [[ "$stderr" == *"exit code 42"* ]]
    # The failing iteration is the one whose stream the user most needs, and it
    # is the only iteration that never reaches the summary, so the verbose
    # stream output has to come before the exit rather than after it. Splitting
    # on the error line proves the ordering, not just the presence of both.
    [[ "$stderr" == *"iter-001.stream.jsonl"* ]]
    before_error="${stderr%%Error: backend command failed*}"
    [[ "$before_error" == *"Raw stream:"* ]]
}

# Wrap the helper's mock so the backend writes to stderr as well as emitting
# events on stdout. Both descriptors feed the same tee pipeline, so a
# stderr_handler line sent to fd 1 would land in the stream file that the
# summary filter and the metrics reader parse.
#
# The mock writes two kinds of noise, because they fail differently. Prose
# leaks loudly: it aborts the summary filter, which cannot parse it. A
# well-formed event leaks silently, and is the real hazard — it would be
# adopted as the iteration result, so only reading the stream file catches it.
@test "backend stderr stays out of the raw stream by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/streaming-events"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo 'backend warning: refreshing credentials' >&2
"$(dirname "$0")/streaming-events"
status=$?
echo '{"type":"result","subtype":"success","result":"stderr leaked"}' >&2
exit "$status"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    # The noise still reached the user, so this is about routing rather than
    # about stderr being swallowed.
    [[ "$stderr" == *"refreshing credentials"* ]]
    # The summary comes from the backend's own result event, not the stderr one.
    [[ "$output" == *"done here"* ]]
    [[ "$output" != *"stderr leaked"* ]]

    local stream
    stream=$(find .ralph/logs -name 'iter-001.stream.jsonl' -print -quit)
    [[ -n "$stream" ]]
    # `run !` and not a bare `!`: in bats a bare `!` cannot fail a test, so
    # both of these would be inert (SC2314).
    run ! grep -q 'refreshing credentials' "$stream"
    run ! grep -q 'stderr leaked' "$stream"
    # Count the lines too: dropping an event would satisfy every assertion
    # above, and only three events were ever written to stdout.
    [[ $(wc -l < "$stream") -eq 3 ]]

    local line
    while IFS= read -r line; do
        jq -e . >/dev/null <<<"$line" \
            || { echo "unparseable stream line: $line" >&2; return 1; }
    done < "$stream"
}

# --- Verbose mode: stream integrity ---

# Spec section 4: a bad line must cost one rendered line and nothing else. With
# jq bare in the pipeline, its abort on the first non-JSON line sent SIGPIPE
# back through tee to the backend, so the stream file kept one line and the
# agent's remaining work was lost. The hardened form (-rR with `fromjson? //
# empty`, and a drain on failure) skips the line and keeps going.
#
# The run still exits non-zero, because the claude summary filter is
# non-slurping and hits the same bad line afterwards — that is the loop
# reporting an unparseable stream, not the renderer killing the backend. The
# nine lines that follow the garbage are what tell the two apart.
@test "a non-JSON stdout line does not truncate the raw stream" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo 'GARBAGE NOT JSON'
for i in 1 2 3 4 5 6 7 8; do
    # A gap per event so a renderer that dies on the bad line takes tee with it
    # on tee's *next* write, while there is still a stream left to lose. Emitted
    # back to back, all ten lines are already in tee's buffer before jq aborts
    # and the file looks complete even in the broken arrangement.
    sleep 0.05
    echo '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t'"$i"'","name":"Bash","input":{"command":"event '"$i"'"}}]}}'
done
echo '{"type":"result","subtype":"success","duration_ms":1234,"result":"done here"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    # Non-zero from the summary filter, not from the backend: the mock exits 0.
    [[ "$status" -ne 0 ]]
    [[ "$stderr" == *"jq parse failure on iteration 1"* ]]
    [[ "$stderr" != *"backend command failed"* ]]

    local stream
    stream=$(find .ralph/logs -name 'iter-001.stream.jsonl' -print -quit)
    [[ -n "$stream" ]]
    # All ten emitted lines, in order, with the bad one still first: tee copies
    # the stream verbatim and the renderer filters only its own output.
    [[ $(wc -l < "$stream") -eq 10 ]]
    [[ "$(head -n 1 "$stream")" == "GARBAGE NOT JSON" ]]
    [[ "$(tail -n 1 "$stream")" == *'"type":"result"'* ]]
    local i
    for i in 1 2 3 4 5 6 7 8; do
        grep -q "event $i" "$stream"
    done

    # The last event before the result rendered, so the renderer survived the
    # bad line rather than merely being restarted by it.
    [[ "$stderr" == *"→ Bash event 8"* ]]
}

# The markers claim the lines between them came from the backend. The live
# renderer writes to fd 2 as well, so a marker printed before any stderr
# arrived framed every rendered line as backend stderr — and a silent backend,
# which is the common case, produced an empty pair around nothing at all.
@test "a silent backend prints no stderr markers by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"=== Backend stderr ==="* ]]
    [[ "$stderr" != *"=== End backend stderr ==="* ]]
    # The markers went away, not the output they used to frame.
    [[ "$stderr" == *"→ Bash ls -la"* ]]
}

# The other half of the contract: gating the markers must not lose them when
# the backend really does write to stderr.
@test "a noisy backend still frames its stderr by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/streaming-events"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo 'backend warning: refreshing credentials' >&2
exec "$(dirname "$0")/streaming-events"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"=== Backend stderr ==="* ]]
    [[ "$stderr" == *"refreshing credentials"* ]]
    [[ "$stderr" == *"=== End backend stderr ==="* ]]
}

# --- Stream write failures ---

# A disk that fills mid-run, a quota, or an .ralph directory the agent under
# test removes all fail the same way: the write to the stream file fails while
# the backend is still producing. With the backend's own stdout redirected at
# the file the backend is the failing writer, so it dies of SIGXFSZ and the
# loop reports `backend command failed (exit code 153)` — a local disk fault
# dressed up as a backend fault, and the run is over. Routing through tee moves
# the failure off the backend: tee absorbs it, keeps draining so the backend
# reaches its own end, and reports it in ${st[1]}.
#
# `ulimit -f 8` stands in for the full disk (8 blocks of 1024 = 8192 bytes).
# The mock emits fifty padded events, well past that, so tee's copy stops
# mid-line while the backend still exits 0.
@test "a stream write failure leaves the loop running" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
# ~260 bytes per line, so fifty of them overrun an 8192-byte limit around
# event 31 and leave a partial line as the last thing tee wrote.
pad=$(printf 'x%.0s' $(seq 1 200))
for i in $(seq 1 50); do
    printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$pad"
done
echo '{"type":"result","subtype":"success","result":"done here"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    # A full disk fails the write with an error and sends no signal. Ignoring
    # SIGXFSZ makes `ulimit -f` do the same: macOS otherwise kills tee with it,
    # and a backend still writing then dies of SIGPIPE, depending on timing.
    # shellcheck disable=SC2016  # $0 is the inner shell's argv[0], set below
    run --separate-stderr env "PATH=$TEST_DIR/bin:$PATH" \
        bash -c 'trap "" XFSZ; ulimit -f 8; exec "$0" build -n 1 --skip-push --no-metrics --quiet' "$RALPH"

    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"raw backend stream write failed on iteration 1"* ]]
    # The backend reached its own end, so nothing may be blamed on it.
    [[ "$stderr" != *"backend command failed"* ]]
    # The truncated tail costs the summary, and that must degrade too: the
    # non-slurping claude filter aborts on the partial last line, and before
    # this change that parse error exited the run with jq's own status.
    [[ "$stderr" == *"summary parse failed on iteration 1"* ]]
    [[ "$stderr" != *"jq parse failure"* ]]
    [[ "$output" == *"── 1/1 ── "* ]]
}

# --- Verbose mode: live immediacy ---

# The only test that can tell live rendering from a whole-stream capture
# rendered at the end. Every other verbose test passes either way, because the
# rendered lines are all present on stderr by the time `run` returns. Here the
# mock sleeps between events and touches $MOCK_SENTINEL just before it exits,
# so a rendered line observed while the sentinel is still absent proves jq
# emitted it mid-run. This is the regression test for jq's --unbuffered flag:
# without it jq buffers its output and nothing reaches stderr until the pipe
# closes.
@test "live lines arrive on stderr before the backend exits" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend

    local err="$TEST_DIR/live.err"
    local sentinel="$TEST_DIR/mock-finished"
    : > "$err"
    [[ ! -e "$sentinel" ]]

    MOCK_DELAY=3 MOCK_SENTINEL="$sentinel" PATH="$TEST_DIR/bin:$PATH" \
        "$RALPH" build -n 1 --skip-push >/dev/null 2>"$err" &
    local pid=$!

    # Poll for up to 10s — the mock needs ~6s to finish, so a renderer that
    # only flushes at exit still gets caught by the sentinel assertion below
    # rather than by this timeout.
    local seen=false waited=0
    while [[ "$waited" -lt 100 ]]; do
        if grep -qF -- '→ Bash ls -la' "$err"; then
            seen=true
            break
        fi
        sleep 0.1
        waited=$((waited + 1))
    done

    [[ "$seen" == true ]]
    [[ ! -e "$sentinel" ]]

    local exit_code=0
    wait "$pid" || exit_code=$?
    [[ "$exit_code" -eq 0 ]]
    [[ -e "$sentinel" ]]
}

# --- Noop early exit ---

@test "build exits early after 2 consecutive noops" {
    "$RALPH" init
    # 5 items = 6 calculated iterations (with 20% headroom)
    for i in 1 2 3 4 5; do
        echo "- [ ] **Task $i**" >> IMPLEMENTATION_PLAN.md
    done
    mkdir -p "$TEST_DIR/bin"
    # Mock backend that succeeds but never commits
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"nothing to do"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"No changes detected for 2 consecutive iterations"* ]]
    [[ "$output" == *"Completed 2 iterations"* ]]
}

@test "noop counter resets when a commit occurs" {
    "$RALPH" init
    # 3 items = 4 calculated iterations
    for i in 1 2 3; do
        echo "- [ ] **Task $i**" >> IMPLEMENTATION_PLAN.md
    done
    mkdir -p "$TEST_DIR/bin"
    # Mock backend: noop on iteration 1, commit on iteration 2, noop on 3 and 4
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
if [[ "\$count" -eq 2 ]]; then
    git commit --allow-empty -m "work done" --quiet
fi
echo '{"type":"result","result":"done"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [[ "$status" -eq 0 ]]
    # Should run: noop(1), commit(2), noop(3), noop(4)=early exit
    [[ "$output" == *"No changes detected for 2 consecutive iterations"* ]]
    [[ "$output" == *"── 4/"* ]]
}

@test "noop detection is disabled when -n is passed" {
    "$RALPH" init
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    mkdir -p "$TEST_DIR/bin"
    # Mock backend that succeeds but never commits
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"nothing to do"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 3 --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"No changes detected"* ]]
    [[ "$output" == *"Completed 3 iterations"* ]]
}

@test "plan exits on the first pass that changes nothing" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # A plan pass commits nothing, so convergence is measured against the
    # plan fingerprint, not HEAD.
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged — pass 1 changed nothing"* ]]
    [[ "$output" == *"Completed 1 iterations"* ]]
}

@test "plan continues while passes keep changing the plan" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # Appends an item on passes 1 and 2, then goes quiet on pass 3.
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
if [[ "\$count" -le 2 ]]; then
    echo "- [ ] **Task \$count**" >> IMPLEMENTATION_PLAN.md
fi
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged — pass 3 changed nothing"* ]]
    [[ "$output" == *"Completed 3 iterations"* ]]
}

@test "plan stops at the cap of 3 with no -n and no iterations" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # Appends an item on every pass, so only the cap can end the run.
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
echo "- [ ] **Task \$count**" >> IMPLEMENTATION_PLAN.md
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Completed 3 iterations"* ]]
    [[ "$output" != *"Plan converged"* ]]
    [[ "$(<"$TEST_DIR/call_count")" == "3" ]]
}

@test "plan counts a spec-only edit as progress" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # Touches nothing but specs/ on pass 1. The plan file is unchanged, so this
    # only continues if specs/ is part of the convergence fingerprint.
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
if [[ "\$count" -eq 1 ]]; then
    mkdir -p specs
    echo "# New spec" > specs/new-thing.md
fi
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged — pass 2 changed nothing"* ]]
    [[ "$output" == *"Completed 2 iterations"* ]]
}

@test "plan counts an edit to a symlinked spec as progress" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin" "$TEST_DIR/external"
    echo "# external spec" > "$TEST_DIR/external/linked.md"
    ln -s "$TEST_DIR/external/linked.md" specs/linked.md
    git add -- specs/linked.md
    git commit -q -m "add linked spec"
    # find without -L skips symlinks, which would make edits here invisible and
    # let the loop declare convergence while work is still landing.
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
CALL_LOG="$TEST_DIR/call_count"
count=0
[[ -f "\$CALL_LOG" ]] && count=\$(cat "\$CALL_LOG")
count=\$((count + 1))
echo "\$count" > "\$CALL_LOG"
if [[ "\$count" -eq 1 ]]; then
    echo "edited on pass 1" >> "$TEST_DIR/external/linked.md"
fi
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged — pass 2 changed nothing"* ]]
}

@test "plan survives an unreadable spec file" {
    [[ "$EUID" -ne 0 ]] || skip "root bypasses file permissions"
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # A spec the loop cannot read must not abort the run under set -e/pipefail.
    # Git must not re-read the file after chmod, or it counts it as a dirty spec:
    # trustctime false ignores the ctime bump, an old mtime keeps the entry non-racy.
    git config core.trustctime false
    echo "# secret" > specs/unreadable.md
    touch -t 202001010000 specs/unreadable.md
    git add -- specs/unreadable.md
    git commit -q -m "add unreadable spec"
    chmod 000 specs/unreadable.md
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan --skip-push -g "the goal"
    chmod 644 specs/unreadable.md
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged"* ]]
}

@test "plan convergence exit still applies when -n is passed" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    # -n caps a plan run but must not disable convergence, unlike build mode.
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan -n 12 --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Plan converged — pass 1 changed nothing"* ]]
    [[ "$output" == *"Completed 1 iterations"* ]]
}

@test "plan never reaches the push block" {
    "$RALPH" init
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"planning"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan -n 1 -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"No 'origin' remote"* ]]
    [[ "$output" == *"Completed 1 iteration"* ]]
}

# mktemp honours $TMPDIR, so the raw stream path is attacker-shaped input as
# far as the EXIT trap is concerned. Interpolating it into a double-quoted trap
# body made a single quote in the path an unterminated string — bash reported
# "unexpected EOF" at exit, leaked the stream file, and rewrote a clean 0 into
# 2. Deferred expansion keeps the path data instead of code.
@test "a quoted TMPDIR does not break the exit trap" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend
    quoted_tmp="$TEST_DIR/o'brien"
    mkdir -p "$quoted_tmp"

    MOCK_TMP_LISTING="$TEST_DIR/tmpdir-listing" TMPDIR="$quoted_tmp" \
        PATH="$TEST_DIR/bin:$PATH" \
        run --separate-stderr "$RALPH" build -n 1 --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"done here"* ]]
    [[ "$stderr" != *"unexpected EOF"* ]]
    # The mock saw the stream file mid-iteration, so the trap had real work to
    # do and the empty-path fallback cannot be what makes this test pass.
    grep -q '^ralph\.' "$TEST_DIR/tmpdir-listing"
    [[ -z "$(find "$quoted_tmp" -maxdepth 1 -name 'ralph.*' -print -quit)" ]]
}

# A hint must name something the user can open. `-b codex` ships no
# BACKEND_JQ_LIVE, so keying this on stream_pointer made it false even when a
# metrics run still held every byte jq choked on — and the hint then charged
# the user a whole extra backend iteration to reprint a file already on disk.
# Retention, not the presence of a live filter, is what decides.
@test "the jq failure hint names a retained stream" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    # codex takes the prompt as a CLI argument, so the mock must not read stdin.
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
echo 'NOT JSON AT ALL'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 -b codex --skip-push --quiet
    [[ "$status" -ne 0 ]]
    [[ "$stderr" == *"jq parse failure on iteration 1"* ]]
    [[ "$stderr" == *"Hint: inspect the raw backend stream at"*"iter-001.stream.jsonl"* ]]
    # The stream is on disk, so asking for another run to see it is wrong.
    [[ "$stderr" != *"re-run without --quiet"* ]]

    # The hint names a file that is really there.
    local hinted
    hinted=$(printf '%s\n' "$stderr" | sed -n 's/^Hint: inspect the raw backend stream at //p')
    [[ -s "$hinted" ]]
}

# The same rule as the jq hint, on the other exit path: a failing iteration has
# already written a partial stream, and when the run retains it that file is
# the backend's own account of the failure. Advising a re-run without --quiet
# there costs a whole extra backend iteration to reproduce bytes already on
# disk, and says nothing at all when --quiet is off.
@test "the backend failure hint names a retained stream" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"partial"}]}}'
exit 42
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push --quiet
    [[ "$status" -eq 42 ]]
    [[ "$stderr" == *"backend command failed on iteration 1"* ]]
    [[ "$stderr" == *"Hint: inspect the raw backend stream at"*"iter-001.stream.jsonl"* ]]
    [[ "$stderr" == *"--dry-run"* ]]
    # The stream is on disk, so asking for another run to see it is wrong.
    [[ "$stderr" != *"re-run without --quiet for full diagnostics"* ]]
}

# The counterpart rule on the warning path: a diagnostic may name only a file
# the user can still open. Without metrics the stream lands in the per-run temp
# file, which the next iteration truncates and the EXIT trap deletes, so naming
# it printed a dead /tmp path once per iteration of an ordinary run — and this
# warning is not gated on --quiet, so every `ralph build --no-metrics` saw it.
@test "the empty-stream warning names no temp path" {
    "$RALPH" init
    seed_open_item
    mkdir -p "$TEST_DIR/bin"
    # A backend that emits nothing at all and exits clean: the stream file is
    # created and stays empty, which is the case this warning exists for.
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --skip-push --no-metrics
    # An empty stream is a report, not a failure: the loop carries on.
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"per-run raw backend stream is missing or empty after iteration 1"* ]]

    # The strongest form of "no /tmp path": the warning names no path at all,
    # whatever $TMPDIR happens to be on the machine running the suite.
    local warning
    warning=$(printf '%s\n' "$stderr" | grep 'is missing or empty after iteration 1')
    [[ "$warning" != *"/"* ]]
}

# The last degradation step: no file was writable anywhere, so the iteration's
# stream lives only in a shell variable. `mktemp` failing is the realistic
# cause — a full or read-only $TMPDIR, or a BSD/macOS mktemp handed a template
# it rejects — and with --no-metrics there is no second candidate to fall back
# to. The tee path needs a real file, so the renderer cannot run here; the dump
# of the captured variable is the only form a default run can print, and the
# summary must still reach stdout from that same variable.
@test "the variable capture fallback still summarises by default" {
    "$RALPH" init
    seed_open_item
    create_streaming_backend
    mkdir -p "$TEST_DIR/tmp"

    # The shim fails only for ralph's own template and execs the real binary
    # otherwise (same idiom as the mkdir and jq shims above). bats implements
    # `run --separate-stderr` with mktemp of its own, and the PATH prefix on a
    # function call stays in force for the whole call, so a shim that failed
    # every invocation broke the harness instead of the run under test.
    local real_mktemp
    real_mktemp=$(command -v mktemp)
    {
        printf '#!/usr/bin/env bash\nREAL_MKTEMP=%q\n' "$real_mktemp"
        cat <<'MOCK'
for arg in "$@"; do
    case "$arg" in *ralph.XXXXXXXXXX) exit 1 ;; esac
done
exec "$REAL_MKTEMP" "$@"
MOCK
    } > "$TEST_DIR/bin/mktemp"
    chmod +x "$TEST_DIR/bin/mktemp"

    TMPDIR="$TEST_DIR/tmp" PATH="$TEST_DIR/bin:$PATH" \
        run --separate-stderr "$RALPH" build -n 1 --skip-push --no-metrics
    # Losing the stream file costs the record, never the iteration.
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"done here"* ]]
    # The dump reads from the captured variable, not from a path.
    [[ "$stderr" == *"Raw backend output:"* ]]
    [[ "$stderr" == *'"type":"result"'* ]]
    [[ "$stderr" != *"Raw stream unavailable"* ]]
    # No writable file means no tee, so nothing rendered live and neither
    # pointer form applies.
    [[ "$stderr" != *"→ Bash ls -la"* ]]
    [[ "$stderr" != *"Raw stream:"* ]]
    [[ "$stderr" != *"Raw stream not retained"* ]]
    # A failed mktemp must leave nothing behind for the EXIT trap to miss.
    [[ -z "$(find "$TEST_DIR/tmp" -maxdepth 1 -name 'ralph.*' -print -quit)" ]]
}

@test "a workspace with no origin skips the push instead of failing" {
    "$RALPH" init
    seed_open_item
    create_committing_backend

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build
    [ "$status" -eq 0 ]
    [[ "$output" == *"No 'origin' remote — skipping push."* ]]
    [[ "$output" != *"Push failed"* ]]
    [[ "$output" != *"No commit on the workspace branch"* ]]
}

@test "a workspace with a bare origin still pushes" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin
    local branch before
    branch=$(git branch --show-current)
    before=$(git rev-parse HEAD)

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build
    [ "$status" -eq 0 ]
    [[ "$output" != *"skipping push."* ]]
    [[ "$output" != *"Push failed"* ]]
    local remote_head
    remote_head=$(git --git-dir="$TEST_DIR/remote.git" rev-parse "$branch")
    [[ "$remote_head" != "$before" ]]
    [[ "$remote_head" == "$(git rev-parse HEAD)" ]]
}

@test "the first workspace push sets an upstream" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin
    run git rev-parse --abbrev-ref '@{u}'
    [ "$status" -ne 0 ]

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git rev-parse --abbrev-ref '@{u}')" == "origin/push-branch" ]]
}

@test "a workspace push keeps the upstream a branch has" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin
    git push --quiet origin push-branch:base
    git branch --quiet --set-upstream-to=origin/base

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse push-branch)" == "$(git rev-parse HEAD)" ]]
    [[ "$(git rev-parse --abbrev-ref '@{u}')" == "origin/base" ]]
}

@test "a workspace push takes the branch a detached pass checks out" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin
    git checkout --quiet --detach
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/commit-claude"
    printf '#!/usr/bin/env bash\ngit checkout --quiet -b pass-branch\nexec "%s"\n' \
        "$TEST_DIR/bin/commit-claude" > "$TEST_DIR/bin/claude"
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse pass-branch)" == "$(git rev-parse HEAD)" ]]
}

@test "a workspace push takes the branch a pass switches to" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/commit-claude"
    printf '#!/usr/bin/env bash\ngit checkout --quiet -b pass-branch\nexec "%s"\n' \
        "$TEST_DIR/bin/commit-claude" > "$TEST_DIR/bin/claude"
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse pass-branch)" == "$(git rev-parse HEAD)" ]]
    run git --git-dir="$TEST_DIR/remote.git" rev-parse -q --verify push-branch
    [ "$status" -ne 0 ]
}

@test "a pushing build prints Push output: by default and not under --quiet" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    add_bare_origin

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"Push output:"* ]]

    seed_open_item
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --quiet
    [ "$status" -eq 0 ]
    [[ "$output" != *"Push output:"* ]]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse "$(git branch --show-current)")" == "$(git rev-parse HEAD)" ]]
}

@test "an origin that is not a repository still fails the push" {
    "$RALPH" init
    seed_open_item
    create_committing_backend
    git remote add origin "$TEST_DIR/not-a-repo"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build
    [ "$status" -eq 1 ]
    [[ "$output" == *"Push failed:"* ]]
    [[ "$output" != *"skipping push."* ]]
}

@test "--skip-push prints neither skip line without an origin" {
    "$RALPH" init
    seed_open_item
    create_committing_backend

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"No 'origin' remote"* ]]
    [[ "$output" != *"No commit on the workspace branch"* ]]
}

@test "a commitless workspace with an origin skips the push" {
    # Re-init to drop setup()'s `initial` commit, so there is no HEAD to push.
    rm -rf .git
    git init --quiet
    git config user.email "test@test.com"
    git config user.name "Test"
    "$RALPH" init
    printf -- '- [ ] one\n- [ ] two\n' > IMPLEMENTATION_PLAN.md
    add_bare_origin
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
echo '{"type":"result","result":"nothing to do"}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build
    [ "$status" -eq 0 ]
    [[ "$output" == *"No commit on the workspace branch — skipping push."* ]]
    [[ "$output" != *"No 'origin' remote"* ]]
    [[ "$output" != *"Push failed"* ]]
}

# --- Nested push ---

@test "nested push set orders deepest first" {
    nested_push_repo c
    nested_push_repo a/b
    nested_push_repo a
    run ralph_fn cycle_push_set
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'./a/b\n./a\n./c' ]]
}

@test "nested push set drops a commitless repository" {
    nested_push_repo src/svc
    git init --quiet src/bare
    run ralph_fn cycle_push_set
    [[ "$status" -eq 0 ]]
    [[ "$output" == "./src/svc" ]]
}

@test "nested push sends a moved repository to its origin" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc
    create_nested_push_backend

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remotes/src/svc.git" rev-parse nested-branch)" == "$(git -C src/svc rev-parse HEAD)" ]]
}

@test "nested push dry run prints the nested line first" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc

    run "$RALPH" build --dry-run -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] Would run: git -C ./src/svc push origin nested-branch"*"[dry-run] Would run: git push origin "* ]]
}

@test "nested push dry run prints HEAD for a detached repository" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/det
    git -C src/det checkout --quiet --detach
    git -C src/det remote remove origin

    run "$RALPH" build --dry-run -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] Would run: git -C ./src/det push origin HEAD"* ]]
}

@test "nested push honours --skip-push" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc
    create_nested_push_backend

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [ "$status" -eq 0 ]
    [[ -z "$(git --git-dir="$TEST_DIR/remotes/src/svc.git" for-each-ref refs/heads/nested-branch)" ]]

    run "$RALPH" build --dry-run -n 1 --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"git -C ./src/svc push"* ]]
}

@test "nested push leaves an unmoved repository alone" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/idle
    nested_push_repo src/svc
    create_nested_push_backend

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ -n "$(git --git-dir="$TEST_DIR/remotes/src/svc.git" for-each-ref refs/heads/nested-branch)" ]]
    [[ -z "$(git --git-dir="$TEST_DIR/remotes/src/idle.git" for-each-ref refs/heads/nested-branch)" ]]
}

@test "nested push sends a repository absent from the base" {
    "$RALPH" init
    seed_open_item
    seed_cycle_base
    nested_push_repo src/late
    create_nested_push_backend

    MOCK_NESTED_REPOS="" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ -n "$(git --git-dir="$TEST_DIR/remotes/src/late.git" for-each-ref refs/heads/nested-branch)" ]]
}

@test "nested push sends deeper repositories first" {
    "$RALPH" init
    seed_open_item
    nested_push_repo a
    nested_push_repo a/b
    create_nested_push_backend
    local remote
    for remote in a a/b; do
        mkdir -p "$TEST_DIR/remotes/$remote.git/hooks"
        cat > "$TEST_DIR/remotes/$remote.git/hooks/pre-receive" <<HOOK
#!/usr/bin/env bash
echo "\$PWD" >> "$TEST_DIR/push-order"
HOOK
        chmod +x "$TEST_DIR/remotes/$remote.git/hooks/pre-receive"
    done

    MOCK_NESTED_REPOS="a a/b" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(<"$TEST_DIR/push-order")" == *"/remotes/a/b.git"*"/remotes/a.git"* ]]
}

@test "nested push skips a repository it cannot push" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/bare
    nested_push_repo src/det
    git -C src/bare remote remove origin
    git -C src/det checkout --quiet --detach
    create_nested_push_backend

    MOCK_NESTED_REPOS="src/bare src/det" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"No 'origin' remote in ./src/bare — skipping push."* ]]
    [[ "$output" == *"Detached HEAD in ./src/det — skipping push."* ]]
    [[ "$output" == *$'\nNo \'origin\' remote — skipping push.'* ]]
}

@test "nested push sets an upstream" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc
    create_nested_push_backend
    run git -C src/svc rev-parse --abbrev-ref '@{u}'
    [ "$status" -ne 0 ]

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git -C src/svc rev-parse --abbrev-ref '@{u}')" == "origin/nested-branch" ]]
}

@test "nested push prints git output unless --quiet" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc
    create_nested_push_backend

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"nested-branch -> nested-branch"* ]]

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 1 --quiet
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remotes/src/svc.git" rev-parse nested-branch)" == "$(git -C src/svc rev-parse HEAD)" ]]
    [[ "$stderr" != *"nested-branch -> nested-branch"* ]]
}

@test "nested push stops on a rejected push" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/svc
    add_bare_origin
    create_nested_push_backend
    mkdir -p "$TEST_DIR/remotes/src/svc.git/hooks"
    printf '#!/usr/bin/env bash\nexit 1\n' > "$TEST_DIR/remotes/src/svc.git/hooks/pre-receive"
    chmod +x "$TEST_DIR/remotes/src/svc.git/hooks/pre-receive"

    MOCK_NESTED_REPOS="src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 1 ]
    [[ "$output" == *"Push failed in ./src/svc:"* ]]
    [[ "$output" == *"pre-receive hook declined"* ]]
    [[ -z "$(git --git-dir="$TEST_DIR/remote.git" for-each-ref refs/heads/push-branch)" ]]
}

@test "nested push stops before the next repository" {
    "$RALPH" init
    seed_open_item
    nested_push_repo src/a
    nested_push_repo src/b
    add_bare_origin
    create_nested_push_backend
    mkdir -p "$TEST_DIR/remotes/src/a.git/hooks"
    printf '#!/usr/bin/env bash\nexit 1\n' > "$TEST_DIR/remotes/src/a.git/hooks/pre-receive"
    chmod +x "$TEST_DIR/remotes/src/a.git/hooks/pre-receive"

    MOCK_NESTED_REPOS="src/a src/b" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 1 ]
    [[ "$output" == *"Push failed in ./src/a:"* ]]
    [[ -z "$(git --git-dir="$TEST_DIR/remotes/src/b.git" for-each-ref refs/heads/nested-branch)" ]]
}

@test "build prompt forbids the agent push" {
    local prompt
    prompt="$(<"$BATS_TEST_DIRNAME/../prompts/build.md")"
    [[ "$prompt" == *"Never run \`git push\`"* ]]
    [[ "$prompt" != *'git -C <toplevel> push'* ]]
}

# --- Push guard ---

# A workspace on main with an empty origin, in a cycle that works on feat/x.
guarded_workspace() {
    "$RALPH" init
    seed_open_item
    git branch -M main
    git init --bare --quiet "$TEST_DIR/remote.git"
    git remote add origin "$TEST_DIR/remote.git"
    mkdir -p .ralph
    echo feat/x > .ralph/feature-branch
    create_nested_push_backend
}

@test "push guard fails a build or fix pass on main and pushes nothing" {
    guarded_workspace

    local mode
    for mode in build fix; do
        MOCK_NESTED_REPOS="." PATH="$TEST_DIR/bin:$PATH" run "$RALPH" "$mode" -n 1
        [ "$status" -eq 1 ]
        [[ "$output" == *"Error: . is on main, but this cycle works on feat/x; Ralph does not push it."* ]]
        [[ "$output" == *"Move the commits to feat/x in ., then run 'ralph $mode'."* ]]
        [[ -z "$(git ls-remote origin)" ]]
    done
}

@test "push guard goes with the push under --skip-push and --dry-run" {
    guarded_workspace

    MOCK_NESTED_REPOS="." PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"does not push it."* ]]

    run "$RALPH" build --dry-run -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] Would run: git push origin main"* ]]
    [[ "$output" != *"does not push it."* ]]
}

@test "push guard lets a build on a feature branch push" {
    guarded_workspace
    git checkout --quiet -b feat/x

    MOCK_NESTED_REPOS="." PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse feat/x)" == "$(git rev-parse HEAD)" ]]
}

@test "push guard refuses a nested default branch before any push" {
    guarded_workspace
    git checkout --quiet -b feat/x
    nested_push_repo src/a
    nested_push_repo src/svc
    git -C src/svc checkout --quiet -B main

    MOCK_NESTED_REPOS="src/a src/svc" PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: ./src/svc is on main, but this cycle works on feat/x; Ralph does not push it."* ]]
    [[ -z "$(git ls-remote origin)" ]]
    [[ -z "$(git -C src/a ls-remote origin)" ]]
    [[ -z "$(git -C src/svc ls-remote origin)" ]]
}

@test "push guard ignores a default branch that the pass does not push" {
    guarded_workspace
    git remote remove origin
    nested_push_repo src/idle
    git -C src/idle checkout --quiet -B main

    MOCK_NESTED_REPOS="." PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$output" == *"No 'origin' remote — skipping push."* ]]
}

@test "the backend does not see RALPH_AUTO_CHILD" {
    "$RALPH" init
    printf -- '- [ ] one\n' > IMPLEMENTATION_PLAN.md
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
cat > /dev/null
echo "${RALPH_AUTO_CHILD-unset}" > "$TEST_DIR/backend-env"
echo '{"type":"result","subtype":"success","duration_ms":500,"duration_api_ms":400,"num_turns":2,"result":"Nothing to do.","session_id":"s2","total_cost_usd":0.01,"usage":{"input_tokens":10,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":5}}'
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    export TEST_DIR
    RALPH_AUTO_CHILD=true PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push -y
    [[ "$status" -eq 0 ]]

    [[ "$(cat "$TEST_DIR/backend-env")" == "unset" ]]
}

@test "a default branch is pushed when no cycle branch is recorded" {
    "$RALPH" init
    seed_open_item
    add_bare_origin
    # Not main: a host's global pre-push hook can refuse that push.
    git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/push-branch
    create_nested_push_backend

    MOCK_NESTED_REPOS="." PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1
    [ "$status" -eq 0 ]
    [[ "$(git --git-dir="$TEST_DIR/remote.git" rev-parse push-branch)" == "$(git rev-parse HEAD)" ]]
}
