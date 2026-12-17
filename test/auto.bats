#!/usr/bin/env bats

# Auto lifecycle suite (specs/012-auto-lifecycle.md §11). auto runs the seven phases
# archive → init → plan → build → review → fix → retro as children of the same
# script, guards each on the plan's disk state, and reports every phase. These
# tests drive it with the phase-aware committing mock (test_helper.bash) so a
# real lifecycle moves the plan and HEAD, and assert flag forwarding by child
# behaviour where §11 says dry-run output cannot see it.

load test_helper

# A run always sees the mock backend on PATH and passes the in-container guard,
# except where a test overrides DEVCONTAINER to exercise the guard itself.
run_auto() {
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto -g "the goal" "$@"
}

# Seed the tree so a --resume test enters at a chosen phase without first
# running archive/init: both artifacts, a plan of the requested shape, and a
# state file naming the phase to resume at.
seed_resume_state() {
    local phase="$1"
    cp "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md" IMPLEMENTATION_PLAN.md
    echo "# progress" > PROGRESS.md
    mkdir -p .ralph
    printf 'phase=%s\nphase_name=x\nchild_exit=1\nfailed_at=x\n' "$phase" > .ralph/auto-state
}

# The rest of the first output line that follows the given text.
output_line_after() {
    local rest="${output#*"$1"}"
    printf '%s\n' "${rest%%$'\n'*}"
}

# A stand-in for the script auto runs its phases with: each child runs $1, then exits 0.
write_stub_ralph() {
    printf '#!/usr/bin/env bash\n%s\nexit 0\n' "${1:-:}" > "$TEST_DIR/stub-ralph"
    chmod +x "$TEST_DIR/stub-ralph"
}

# Call cmd_auto with its children running the stub. Run it through ralph_fn.
auto_over_stub() {
    # shellcheck disable=SC2034  # Read by cmd_auto
    RALPH_SELF="$TEST_DIR/stub-ralph"
    cmd_auto "$@"
}

# Resume auto at the seeded phase, with its children running the stub.
resume_auto_over_stub() {
    run ralph_fn auto_over_stub --resume --force -g goal --no-metrics
}

# Seed a phase 4 resume over five open items, committing the seed as the phase 5 tests do.
seed_phase4_queue() {
    create_committing_backend
    seed_resume_state 4
    seed_items 5
    git add -A -- .; git commit -q -m seed
}

# Seed a phase 6 resume over a shipped item and one open item, with the cycle base review left.
seed_phase6_queue() {
    create_committing_backend
    seed_resume_state 6
    seed_shipped_item
    seed_items 1
    seed_progress_entry
    git add -A -- .; git commit -q -m seed
    seed_cycle_base
}

# After a resume over an idle build: phase 4 failed on patience and nothing after it ran.
expect_phase4_stalled() {
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: build stopped with 5 open items: no progress for 2 consecutive iterations."* ]]
    [[ "$output" == *"4 build     failed — exit 1"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    grep -q '^phase=4$' .ralph/auto-state
}

# Tick the first two seeded items by hand, as an operator repairing the stalled build would.
tick_two_seeded_items() {
    sed -i.bak 's/^- \[ \] \(\*\*Task [12]\*\*\)/- [x] \1/' IMPLEMENTATION_PLAN.md
    rm -f IMPLEMENTATION_PLAN.md.bak
}

# After the repaired resume: only the three items still open were built, and the lifecycle finished.
expect_phase4_repaired() {
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq 3 ]]
    [[ ! -f .ralph/auto-state ]]
}

# After a failed auto run over the goal "the goal": the Re-run line ends with the given options.
expect_rerun_options() {
    [[ "$status" -eq 1 ]]
    [[ "$(output_line_after 'Re-run: ')" == *" auto --resume -g the\\ goal$1" ]]
}

# Run one pass of the committing mock's build mode over the plan in the current directory.
mock_build_pass() {
    echo '# Build prompt' | PATH="$TEST_DIR/bin:$PATH" claude > /dev/null
}

# Every line of the plan under its ## Items heading.
seeded_items() {
    sed -n '/^## Items/,$p' IMPLEMENTATION_PLAN.md | tail -n +2
}

# The run logs exist exactly when the metrics flag $1 is --metrics.
expect_metrics_flag_took_effect() {
    if [[ "$1" == --metrics ]]; then [[ -d .ralph/logs ]]; else [[ ! -d .ralph/logs ]]; fi
}

# Resume the seeded phase with its child deleting each open item that holds $1; the child fails. $2 is the metrics flag.
resume_dropping() {
    MOCK_DROP_ITEM="$1" run_auto --resume --skip-push "$2"
    [[ "$status" -eq 1 ]]
    expect_metrics_flag_took_effect "$2"
}

# Resume the seeded phase 4 with build deleting each open item that holds $1. $2 is the metrics flag.
resume_build_dropping() {
    resume_dropping "$1" "$2"
    [[ "$output" == *"4 build     failed — exit 1"* ]]
}

# Resume the phase 4 queue with build deleting Task 2 as it goes. $1 is the metrics flag.
drop_task_two() {
    seed_phase4_queue
    resume_build_dropping 'Task 2' "$1"
}

# Resume again with original-queue items still missing: it fails and starts no child. $1 is the metrics flag.
resume_over_missing_items() {
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    run_auto --resume --skip-push "$1"
    expect_rerun_options " --skip-push $1"
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq "$builds_before" ]]
}

# Resume phase 4 over missing original-queue items; review is not reached.
resume_over_missing_build_items() {
    resume_over_missing_items "$1"
    [[ "$output" == *"4 build     failed — "*" items removed unresolved"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    grep -q '^phase=4$' .ralph/auto-state
}

# Resume again with Task 2 still missing: phase 4 fails on its original queue and starts no child.
expect_task_two_still_missing() {
    resume_over_missing_build_items "$1"
    [[ "$output" == *"- [ ] **Task 2**"* ]]
    [[ "$output" == *"4 build     failed — 1 items removed unresolved"* ]]
}

# Build stops at a two-iteration cap with two items open after deleting Task 2.
expect_cap_removal() {
    require_yq_or_skip
    seed_phase4_queue
    printf 'build:\n  iterations: 2\n' > ralph.yaml
    resume_build_dropping 'Task 2' "$1"
    resume_over_missing_build_items "$1"
    [[ "$output" == *"Error: build removed 1 items of its original queue unresolved; 2 open items remain."* ]]
    [[ "$output" == *"- [ ] **Task 2**"* ]]
}

# Build deletes two items that share a prefix; the resume counts both and prints both.
expect_count_removal() {
    seed_phase4_queue
    printf -- '- [ ] **Drop A**\n- [ ] **Drop B**\n' >> IMPLEMENTATION_PLAN.md
    resume_build_dropping Drop "$1"
    resume_over_missing_build_items "$1"
    [[ "$output" == *"Error: build removed 2 items of its original queue unresolved."* ]]
    [[ "$output" == *"4 build     failed — 2 items removed unresolved"* ]]
    [[ "$output" == *"- [ ] **Drop A**"* ]]
    [[ "$output" == *"- [ ] **Drop B**"* ]]
}

# Build deletes an open item whose title a [~] item shares; the [~] twin stays and the open one is missing.
expect_shared_title_removal() {
    seed_phase4_queue
    printf -- '- [~] **Shared**\n- [ ] **Shared**\n' >> IMPLEMENTATION_PLAN.md
    resume_build_dropping Shared "$1"
    grep -q '^- \[~\] \*\*Shared\*\*$' IMPLEMENTATION_PLAN.md
    resume_over_missing_build_items "$1"
    [[ "$output" == *"4 build     failed — 1 items removed unresolved"* ]]
    [[ "$output" == *"- [ ] **Shared**"* ]]
}

# Build deletes a multi-line item; the resume prints it whole, field lines included.
expect_multi_line_removal() {
    seed_phase4_queue
    printf -- '- [ ] **Multi**\n  Spec: specs/a.md item 1\n  Done when: the check passes.\n' >> IMPLEMENTATION_PLAN.md
    resume_build_dropping Multi "$1"
    resume_over_missing_build_items "$1"
    [[ "$output" == *$'- [ ] **Multi**\n  Spec: specs/a.md item 1\n  Done when: the check passes.'* ]]
}

# Put Task 2 back as the plan line $1, then resume to the end of the lifecycle. $2 is the metrics flag.
resume_with_task_two_back() {
    echo "$1" >> IMPLEMENTATION_PLAN.md
    MOCK_NO_COMMIT=1 MOCK_REVIEW_NOOP=1 run_auto --resume --skip-push "$2"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ ! -f .ralph/auto-state ]]
}

# Resume the phase 6 queue with fix deleting Task 1, its only open item. $1 is the metrics flag.
drop_fix_task() {
    seed_phase6_queue
    resume_dropping 'Task 1' "$1"
    [[ "$output" == *"6 fix       failed — exit 1"* ]]
}

# Resume again with Task 1 still missing: phase 6 fails on its original queue and starts no child.
expect_fix_task_still_missing() {
    resume_over_missing_items "$1"
    [[ "$output" == *"6 fix       failed — 1 items removed unresolved"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    [[ "$output" == *"- [ ] **Task 1**"* ]]
    grep -q '^phase=6$' .ralph/auto-state
}

# Put Task 1 back as the plan line $1, then resume phase 6 to the end of the lifecycle. $2 is the metrics flag.
resume_with_fix_task_back() {
    echo "$1" >> IMPLEMENTATION_PLAN.md
    MOCK_NO_COMMIT=1 run_auto --resume --skip-push "$2"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 retro     ran"* ]]
    [[ ! -f .ralph/auto-state ]]
}

# Build appends Extra task and fails; the deleted append is no original-queue item, so the resume builds on. $1 is the metrics flag.
expect_appended_item_outside_queue() {
    seed_phase4_queue
    MOCK_APPEND_ITEM='Extra task' MOCK_EXIT=1 run_auto --resume --skip-push "$1"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 build     failed — exit 1"* ]]
    expect_metrics_flag_took_effect "$1"
    grep -q '^- \[ \] \*\*Extra task\*\*$' IMPLEMENTATION_PLAN.md
    sed -i.bak '/^- \[ \] \*\*Extra task\*\*$/d' IMPLEMENTATION_PLAN.md
    rm -f IMPLEMENTATION_PLAN.md.bak
    MOCK_NO_COMMIT=1 MOCK_REVIEW_NOOP=1 run_auto --resume --skip-push "$1"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" != *"removed unresolved"* ]]
}

# Build swaps Task 2 for Renamed task; the resume still names Task 2 and never Renamed task. $1 is the metrics flag.
expect_renamed_item_missing() {
    seed_phase4_queue
    MOCK_APPEND_ITEM='Renamed task' resume_build_dropping 'Task 2' "$1"
    grep -q '^- \[x\] \*\*Renamed task\*\*$' IMPLEMENTATION_PLAN.md
    resume_over_missing_build_items "$1"
    [[ "$output" == *"4 build     failed — 1 items removed unresolved"* ]]
    [[ "$output" == *"- [ ] **Task 2**"* ]]
    [[ "$output" != *"Renamed task"* ]]
}

# A fresh run after a failed phase 4 plans its own queue, so the old one's missing Task 2 stops nothing. $1 is the metrics flag.
expect_fresh_run_discards_queue() {
    drop_task_two "$1"
    run_auto --skip-push "$1"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" != *"removed unresolved"* ]]
    [[ "$(<IMPLEMENTATION_PLAN.md)" != *"Task 2"* ]]
}

# A fresh run fails at phase 3 before any queue forms; its resume builds the new plan. $1 is the metrics flag.
expect_phase3_resume_forms_new_queue() {
    drop_task_two "$1"
    MOCK_EXIT=3 run_auto --skip-push "$1"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"3 plan      failed — exit 3"* ]]
    grep -q '^phase=3$' .ralph/auto-state
    run_auto --resume --skip-push "$1"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" != *"removed unresolved"* ]]
    [[ "$(<IMPLEMENTATION_PLAN.md)" != *"Task 2"* ]]
}

# --- CLI acceptance, help, guard, -n rejection ------------------------------

@test "auto --help lists the mode and its options" {
    # --help is the only place an operator learns that auto exists, what the
    # phases are, and that -n belongs to no phase of it (specs/012-auto-lifecycle.md 9).
    run "$RALPH" auto --help -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"ralph auto [options]"* ]]
    [[ "$output" == *"archive, init, plan, build, review, fix, retro"* ]]
    [[ "$output" == *"Auto options:"* ]]
    [[ "$output" == *"--resume"* ]]
    [[ "$output" == *"--force"* ]]
    [[ "$output" == *"does not accept -n/--iterations"* ]]
    [[ "$output" == *"original queue"* ]]
    [[ "$output" == *"mark it [~]"* ]]
    [[ "$output" == *"Re-run command repeats the"* ]]
}

@test "auto refuses to run outside a container and names --force" {
    DEVCONTAINER=false run "$RALPH" auto -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"--force"* ]]
}

@test "auto --force proceeds outside a container and prints one notice" {
    create_committing_backend
    DEVCONTAINER=false PATH="$TEST_DIR/bin:$PATH" run "$RALPH" auto --force --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"running outside a container with --force"* ]]
}

@test "auto proceeds inside a container without --force" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
}

@test "auto rejects -n and the message names iterations" {
    DEVCONTAINER=true run "$RALPH" auto -n 5 -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"iteration"* ]]
}

@test "auto rejects --iterations too" {
    DEVCONTAINER=true run "$RALPH" auto --iterations 5 -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"iteration"* ]]
}

@test "auto rejects each opposed flag pair" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -q --verbose -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --verbose cannot be combined with --quiet."* ]]
    DEVCONTAINER=true run "$RALPH" auto --dry-run --no-metrics --metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --metrics cannot be combined with --no-metrics."* ]]
    DEVCONTAINER=true run "$RALPH" auto --dry-run --skip-push --push -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --push cannot be combined with --skip-push."* ]]
}

@test "auto -v exits 1 with the getopt message" {
    DEVCONTAINER=true run "$RALPH" auto -v -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"ralph auto: invalid option -- 'v'"* || "$output" == *"ralph auto: invalid option -- v"* ]]
}

@test "auto with no -g exits 1 and names the goal" {
    # The goal is the one input auto cannot derive: phase 3 is plan, which
    # plans against whatever specs/ it resolves when the goal is empty.
    DEVCONTAINER=true run "$RALPH" auto
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"'auto' requires a goal"* ]]
}

@test "auto accepts -y and changes nothing" {
    create_committing_backend
    run_auto -y --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Lifecycle summary"* ]]
}

# --- Full lifecycle and exit codes ------------------------------------------

@test "a lifecycle where every phase ran exits 0" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ "$output" == *"6 fix       ran"* ]]
}

@test "a lifecycle whose review files nothing skips phase 6 and exits 0" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ "$output" == *"6 fix       skipped"* ]]
}

@test "a lifecycle whose fix skips still runs phase 7 after it" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 fix       skipped"* ]]
    [[ "$output" == *"7 retro     ran"* ]]
}

@test "a failed retro writes phase 7 and its child exit to .ralph/auto-state" {
    create_committing_backend
    MOCK_RETRO_EXIT=4 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Re-run: "*" auto --resume"* ]]
    grep -q '^phase=7$' .ralph/auto-state
    grep -q '^child_exit=4$' .ralph/auto-state
}

@test "--resume after a failed retro re-runs only the retro" {
    create_committing_backend
    MOCK_RETRO_EXIT=4 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    local head_before
    head_before=$(git rev-parse HEAD)
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Resumed from phase 7"* ]]
    [[ "$output" == *"7 retro     ran"* ]]
    [[ "$output" == *"4 build     skipped — resumed at phase 7"* ]]
    [[ "$(git rev-parse HEAD)" == "$head_before" ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "the report prints the seven numbered phase rows" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$output" == *"1 archive"* ]]
    [[ "$output" == *"2 init"* ]]
    [[ "$output" == *"3 plan"* ]]
    [[ "$output" == *"7 retro"* ]]
    [[ "$output" == *"Artifacts: IMPLEMENTATION_PLAN.md and PROGRESS.md"* ]]
}

# --- Guards and skip reasons ------------------------------------------------

@test "phase 5 refuses when open items remain, naming the count" {
    create_committing_backend
    seed_resume_state 5
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    seed_items 2
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: review found 2 open items: findings or un-ticks left by the failed review pass."* ]]
    [[ "$output" == *"Remove them or restore IMPLEMENTATION_PLAN.md, then rerun review once with: "* ]]
    [[ "$(output_line_after 'rerun review once with: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"5 review    refused — 2 open items remain"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    grep -q '^phase=5$' .ralph/auto-state
}

@test "phase 5 refusal over an open item launches no review child" {
    write_stub_ralph "touch '$TEST_DIR/child-ran'"
    seed_resume_state 5
    seed_shipped_item
    seed_open_item
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"5 review    refused — 1 open items remain"* ]]
    [[ ! -e "$TEST_DIR/child-ran" ]]
}

@test "phase 5 refuses an open item before it checks for shipped items" {
    create_committing_backend
    seed_resume_state 5
    echo "- [ ] **open**" >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"5 review    refused — 1 open items remain"* ]]
    [[ "$output" != *"no shipped items"* ]]
}

@test "phase 5 is skipped when the plan holds no shipped item" {
    create_committing_backend
    seed_resume_state 5
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"5 review    skipped — no shipped items"* ]]
}

@test "phase 5 fails without a cycle base" {
    # The child's fourth precondition refuses a run with no .ralph/cycle-base;
    # the guard fails the phase first, so auto never starts that child.
    create_committing_backend
    seed_resume_state 5
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: .ralph/cycle-base is missing; review cannot bound the cycle's work."* ]]
    [[ "$(output_line_after 'Restore .ralph/cycle-base, then run: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"5 review    failed — .ralph/cycle-base is missing"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    grep -q '^phase=5$' .ralph/auto-state
}

@test "phase 4 is skipped when the plan holds no open item" {
    create_committing_backend
    seed_resume_state 4
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"4 build     skipped — no open items"* ]]
}

@test "phase 4 fails when PROGRESS.md vanishes mid-build" {
    create_committing_backend
    # Wrap the mock: after a build commit, drop PROGRESS.md so the build stops on the missing artifact.
    sed -i.bak 's#git commit -q -m "mock build commit" >/dev/null 2>&1#&; rm -f PROGRESS.md#' "$TEST_DIR/bin/claude"
    rm -f "$TEST_DIR/bin/claude.bak"
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 build     failed — exit 1"* ]]
}

@test "phase 4 fails, not skips, when PROGRESS.md is gone before build" {
    create_committing_backend
    MOCK_RM_PROGRESS=plan PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: PROGRESS.md is missing at phase 4 build."* ]]
    [[ "$(output_line_after 'Restore it, then run: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"3 plan      ran"* ]]
    [[ "$output" == *"4 build     failed — PROGRESS.md is missing"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    [[ ! -f mock-build-output.txt ]]
    grep -q '^phase=4$' .ralph/auto-state
    grep -q '^child_exit=1$' .ralph/auto-state
}

@test "phase 4 fails, not skips, when IMPLEMENTATION_PLAN.md is gone before build" {
    create_committing_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude.real"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
prompt=\$(cat)
echo "\$prompt" | "$TEST_DIR/bin/claude.real" "\$@"
echo "\$prompt" | grep -qi 'plan prompt' && rm -f IMPLEMENTATION_PLAN.md
exit 0
MOCK
    chmod +x "$TEST_DIR/bin/claude"
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: IMPLEMENTATION_PLAN.md is missing at phase 4 build."* ]]
    [[ "$output" == *"4 build     failed — IMPLEMENTATION_PLAN.md is missing"* ]]
    grep -q '^phase=4$' .ralph/auto-state
}

@test "phase 6 fails, not skips, when PROGRESS.md is gone before fix" {
    create_committing_backend
    MOCK_RM_PROGRESS=review PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: PROGRESS.md is missing at phase 6 fix."* ]]
    [[ "$(output_line_after 'Restore it, then run: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ "$output" == *"6 fix       failed — PROGRESS.md is missing"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    grep -q '^phase=6$' .ralph/auto-state
    grep -q '^child_exit=1$' .ralph/auto-state
}

@test "phase 4 fails when the build child exits 0 with an open item left" {
    write_stub_ralph
    seed_resume_state 4
    seed_open_item
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: build exited 0 with 1 open items left."* ]]
    [[ "$(output_line_after 'Re-run: ')" == *" auto --resume -g goal --force --no-metrics" ]]
    [[ "$output" == *"4 build     failed — 1 open items remain"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    grep -q '^phase=4$' .ralph/auto-state
    grep -q '^child_exit=0$' .ralph/auto-state
}

@test "phase 6 fails when the fix child exits 0 with an open item left" {
    write_stub_ralph
    seed_resume_state 6
    seed_shipped_item
    seed_open_item
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: fix exited 0 with 1 open items left."* ]]
    [[ "$output" == *"6 fix       failed — 1 open items remain"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    grep -q '^phase=6$' .ralph/auto-state
    grep -q '^child_exit=0$' .ralph/auto-state
}

@test "phase 4 fails on a missing artifact before it counts open items" {
    write_stub_ralph 'rm -f PROGRESS.md'
    seed_resume_state 4
    seed_open_item
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: PROGRESS.md is missing at phase 4 build."* ]]
    [[ "$output" == *"4 build     failed — PROGRESS.md is missing"* ]]
    [[ "$output" != *"open items left"* ]]
    grep -q '^phase=4$' .ralph/auto-state
}

@test "phase 4 names the count when the build child exits 0 with two open items left" {
    write_stub_ralph
    seed_resume_state 4
    seed_items 2
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: build exited 0 with 2 open items left."* ]]
    [[ "$output" == *"4 build     failed — 2 open items remain"* ]]
    grep -q '^phase=4$' .ralph/auto-state
}

@test "phase 6 fails on a missing artifact after the fix child resolves its queue" {
    write_stub_ralph $'tick-open-item\nrm -f PROGRESS.md'
    seed_resume_state 6
    seed_shipped_item
    seed_open_item
    resume_auto_over_stub
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: PROGRESS.md is missing at phase 6 fix."* ]]
    [[ "$output" == *"6 fix       failed — PROGRESS.md is missing"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    grep -q '^phase=6$' .ralph/auto-state
}

@test "phase 4 passes when the build child exits 0 over a resolved queue" {
    write_stub_ralph 'tick-open-item'
    seed_resume_state 4
    seed_open_item
    seed_cycle_base
    resume_auto_over_stub
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "a resumed phase 4 completes five commitless items, then review runs and fix is skipped" {
    seed_phase4_queue
    local head_before
    head_before=$(git rev-parse HEAD)
    MOCK_NO_COMMIT=1 MOCK_REVIEW_NOOP=1 run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$(git rev-parse HEAD)" == "$head_before" ]]
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$output" == *"5 review    ran"* ]]
    [[ "$output" == *"6 fix       skipped — no open items"* ]]
    [[ "$output" == *"7 retro     ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq 5 ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "a resumed phase 4 that makes no progress fails, and a repaired resume builds only the open items" {
    seed_phase4_queue
    MOCK_BUILD_IDLE=1 run_auto --resume --skip-push
    expect_phase4_stalled
    tick_two_seeded_items
    MOCK_NO_COMMIT=1 MOCK_REVIEW_NOOP=1 run_auto --resume --skip-push
    expect_phase4_repaired
    [[ -d .ralph/logs ]]
}

@test "a resumed phase 4 that makes no progress fails, and a repaired resume builds only the open items, without metrics" {
    seed_phase4_queue
    MOCK_BUILD_IDLE=1 run_auto --resume --skip-push --no-metrics
    expect_phase4_stalled
    tick_two_seeded_items
    MOCK_NO_COMMIT=1 MOCK_REVIEW_NOOP=1 run_auto --resume --skip-push --no-metrics
    expect_phase4_repaired
    [[ ! -d .ralph/logs ]]
}

@test "a resumed phase 6 that makes no progress fails, and a repaired resume fixes without a second review" {
    seed_phase6_queue
    MOCK_BUILD_IDLE=1 run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"6 fix       failed — exit 1"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
    grep -q '^phase=6$' .ralph/auto-state

    MOCK_NO_COMMIT=1 run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"5 review    skipped — resumed at phase 6"* ]]
    [[ "$output" == *"6 fix       ran"* ]]
    [[ "$output" == *"7 retro     ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq 1 ]]
    [[ "$(<IMPLEMENTATION_PLAN.md)" != *"mock-review-finding"* ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "a removed build item fails phase 4 again on resume and starts no child" {
    drop_task_two --metrics
    expect_task_two_still_missing --metrics
}

@test "a removed build item fails phase 4 again on resume and starts no child, without metrics" {
    drop_task_two --no-metrics
    expect_task_two_still_missing --no-metrics
}

@test "a removed build item restored as open is built by the resumed phase 4" {
    drop_task_two --metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_task_two_back '- [ ] **Task 2**' --metrics
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq $((builds_before + 1)) ]]
}

@test "a removed build item restored as open is built by the resumed phase 4, without metrics" {
    drop_task_two --no-metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_task_two_back '- [ ] **Task 2**' --no-metrics
    [[ "$output" == *"4 build     ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq $((builds_before + 1)) ]]
}

@test "a removed build item restored as [~] skips phase 4 on resume" {
    drop_task_two --metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_task_two_back '- [~] **Task 2**' --metrics
    [[ "$output" == *"4 build     skipped — no open items"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq "$builds_before" ]]
}

@test "a removed build item restored as [~] skips phase 4 on resume, without metrics" {
    drop_task_two --no-metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_task_two_back '- [~] **Task 2**' --no-metrics
    [[ "$output" == *"4 build     skipped — no open items"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq "$builds_before" ]]
}

@test "a build queue cut off at the iteration cap fails phase 4 on resume with the open count" {
    expect_cap_removal --metrics
}

@test "a build queue cut off at the iteration cap fails phase 4 on resume with the open count, without metrics" {
    expect_cap_removal --no-metrics
}

@test "a build queue that lost two items counts both on resume" {
    expect_count_removal --metrics
}

@test "a build queue that lost two items counts both on resume, without metrics" {
    expect_count_removal --no-metrics
}

@test "a build queue whose open item shares a title with a [~] item fails phase 4 on resume" {
    expect_shared_title_removal --metrics
}

@test "a build queue whose open item shares a title with a [~] item fails phase 4 on resume, without metrics" {
    expect_shared_title_removal --no-metrics
}

@test "a build queue that lost a multi-line item prints it whole on resume" {
    expect_multi_line_removal --metrics
}

@test "a build queue that lost a multi-line item prints it whole on resume, without metrics" {
    expect_multi_line_removal --no-metrics
}

@test "a removed fix item fails phase 6 again on resume and starts no child" {
    drop_fix_task --metrics
    expect_fix_task_still_missing --metrics
}

@test "a removed fix item fails phase 6 again on resume and starts no child, without metrics" {
    drop_fix_task --no-metrics
    expect_fix_task_still_missing --no-metrics
}

@test "a removed fix item restored as open is fixed by the resumed phase 6" {
    drop_fix_task --metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_fix_task_back '- [ ] **Task 1**' --metrics
    [[ "$output" == *"6 fix       ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq $((builds_before + 1)) ]]
}

@test "a removed fix item restored as open is fixed by the resumed phase 6, without metrics" {
    drop_fix_task --no-metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_fix_task_back '- [ ] **Task 1**' --no-metrics
    [[ "$output" == *"6 fix       ran"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq $((builds_before + 1)) ]]
}

@test "a removed fix item restored as [~] skips phase 6 on resume" {
    drop_fix_task --metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_fix_task_back '- [~] **Task 1**' --metrics
    [[ "$output" == *"6 fix       skipped — no open items"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq "$builds_before" ]]
}

@test "a removed fix item restored as [~] skips phase 6 on resume, without metrics" {
    drop_fix_task --no-metrics
    local builds_before
    builds_before=$(grep -c 'Mock build' PROGRESS.md)
    resume_with_fix_task_back '- [~] **Task 1**' --no-metrics
    [[ "$output" == *"6 fix       skipped — no open items"* ]]
    [[ "$(grep -c 'Mock build' PROGRESS.md)" -eq "$builds_before" ]]
}

@test "original queue scope: an item appended during build stays out of the queue" {
    expect_appended_item_outside_queue --metrics
}

@test "original queue scope: an item appended during build stays out of the queue, without metrics" {
    expect_appended_item_outside_queue --no-metrics
}

@test "original queue scope: a renamed build item counts as the original item removed" {
    expect_renamed_item_missing --metrics
}

@test "original queue scope: a renamed build item counts as the original item removed, without metrics" {
    expect_renamed_item_missing --no-metrics
}

@test "original queue scope: a fresh run discards the queue of an earlier failed lifecycle" {
    expect_fresh_run_discards_queue --metrics
}

@test "original queue scope: a fresh run discards the queue of an earlier failed lifecycle, without metrics" {
    expect_fresh_run_discards_queue --no-metrics
}

@test "original queue scope: a resume after a fresh run that failed at phase 3 forms the queue from the new plan" {
    expect_phase3_resume_forms_new_queue --metrics
}

@test "original queue scope: a resume after a fresh run that failed at phase 3 forms the queue from the new plan, without metrics" {
    expect_phase3_resume_forms_new_queue --no-metrics
}

@test "phase 5 over an open item and no shipped item never recommends ralph build" {
    create_committing_backend
    seed_resume_state 5
    seed_items 1
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"5 review    refused — 1 open items remain"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    [[ "$output" != *"ralph build"* ]]
}

@test "phase 6 runs ralph fix, which reads the fix section" {
    require_yq_or_skip
    create_committing_backend
    printf 'build:\n  effort: high\nfix:\n  effort: low\n' > ralph.yaml
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 fix       ran"* ]]
    [[ "$(card_row config "$output" build)" == "config: ./ralph.yaml (local) [build]" ]]
    [[ "$(card_row backend "$output" build)" == *"effort: high" ]]
    [[ "$(card_row config "$output" fix)" == "config: ./ralph.yaml (local) [fix]" ]]
    [[ "$(card_row backend "$output" fix)" == *"effort: low" ]]
}

@test "each phase that runs prints one run card title" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    local section
    for section in plan build review fix retro; do
        [ "$(grep -c "^━━ ralph $section ━" <<< "$output")" -eq 1 ]
    done
}

# --- Abort, not-reached, child exit in the report ---------------------------

@test "a failing phase aborts and reports later phases as not reached" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"3 plan      failed — exit 3"* ]]
    [[ "$output" == *"4 build     not reached"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]
}

@test "a failing phase exits 1 with the child's exit 3 in the report" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"exit 3"* ]]
}

@test "a failing phase exits 1 with the child's exit 5 in the report" {
    create_committing_backend
    MOCK_EXIT=5 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"exit 5"* ]]
}

@test "an abort prints the single re-run command" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$output" == *"auto --resume"* ]]
}

@test "the Re-run line shell-quotes the goal so it parses back to it" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "it's a goal"
    [[ "$status" -eq 1 ]]
    local rerun
    rerun=$(output_line_after 'Re-run: ')
    [[ "$rerun" == *" auto --resume -g it\\'s\\ a\\ goal --skip-push --no-metrics" ]]
    local -a words
    eval "words=($rerun)"
    [[ "${words[3]}" == "-g" ]]
    [[ "${words[4]}" == "it's a goal" ]]
}

@test "the Re-run line quotes the script path and ends with --force" {
    create_committing_backend
    mkdir "$TEST_DIR/my bin"
    cp "$RALPH" "$TEST_DIR/my bin/ralph"
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" run "$TEST_DIR/my bin/ralph" auto --skip-push --no-metrics -g "the goal" --force
    [[ "$status" -eq 1 ]]
    [[ "$(output_line_after 'Re-run: ')" == *"my\\ bin/ralph auto --resume -g the\\ goal --skip-push --no-metrics --force" ]]
}

@test "resume command repeats -m and its value" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -m first-model
    expect_rerun_options " -m first-model"
}

@test "resume command repeats -b and its value" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -b claude
    expect_rerun_options " -b claude"
}

@test "resume command repeats -e and its value" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -e high
    expect_rerun_options " -e high"
}

@test "resume command repeats --skip-push" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --skip-push
    expect_rerun_options " --skip-push"
}

@test "resume command repeats --push" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --push
    expect_rerun_options " --push"
}

@test "resume command repeats --no-metrics" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --no-metrics
    expect_rerun_options " --no-metrics"
}

@test "resume command repeats --metrics" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --metrics
    expect_rerun_options " --metrics"
}

@test "resume command repeats -q" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -q
    expect_rerun_options " -q"
}

@test "resume command repeats --verbose" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --verbose
    expect_rerun_options " --verbose"
}

@test "resume command repeats --force" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" run "$RALPH" auto -g "the goal" --force
    expect_rerun_options " --force"
}

@test "resume command repeats an option given by its long spelling" {
    create_committing_backend
    MOCK_EXIT=3 run_auto --model first-model --backend claude --effort high --quiet
    expect_rerun_options " -m first-model -b claude -e high -q"
}

@test "resume command repeats the options in the order given" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -e high --no-metrics -m first-model --skip-push
    expect_rerun_options " -e high --no-metrics -m first-model --skip-push"
}

@test "resume command repeats neither -y nor a value set only in config" {
    require_yq_or_skip
    create_committing_backend
    printf 'defaults:\n  model: config-model\n  effort: low\n  quiet: true\n  metrics: false\n' > ralph.yaml
    MOCK_EXIT=3 run_auto -y
    expect_rerun_options ""
    [[ "$(card_row backend "$output" plan)" == "backend: claude model: config-model effort: low" ]]
}

@test "resume command repeats a changed model when the resumed run fails again" {
    create_committing_backend
    MOCK_EXIT=3 run_auto -m first-model
    expect_rerun_options " -m first-model"
    MOCK_EXIT=3 run_auto --resume -m second-model
    expect_rerun_options " -m second-model"
    [[ "$(output_line_after 'Re-run: ')" != *first-model* ]]
}

@test "resume message round-trips a -m value with spaces, a quote and a dollar sign" {
    local model="my model's \$HOME"
    write_stub_ralph "printf '%s\\n' \"\$@\" > \"$TEST_DIR/stub-args\""
    seed_resume_state 4
    seed_open_item
    run ralph_fn auto_over_stub --resume --force -g goal --no-metrics -m "$model"
    [[ "$status" -eq 1 ]]
    rm -f "$TEST_DIR/stub-args"
    eval "$(output_line_after 'Re-run: ')"
    [[ "$(<"$TEST_DIR/stub-args")" == "$(printf '%s\n' auto --resume -g goal --force --no-metrics -m "$model")" ]]
}

@test "resume message at phase 5 repeats the options after a missing PROGRESS.md" {
    write_stub_ralph
    seed_resume_state 4
    run ralph_fn eval 'have_open_items() { rm -f PROGRESS.md; return 1; }; auto_over_stub --resume --force -g goal --skip-push --no-metrics'
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: PROGRESS.md is missing at phase 5 review."* ]]
    [[ "$(output_line_after 'Restore it, then run: ')" == *" auto --resume -g goal --force --skip-push --no-metrics" ]]
    [[ "$output" == *"4 build     skipped — no open items"* ]]
    [[ "$output" == *"5 review    failed — PROGRESS.md is missing"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    grep -q '^phase=5$' .ralph/auto-state
}

# --- Phase-2 template precondition ------------------------------------------

@test "phase 2 fails the lifecycle when the plan template is missing, naming file and templates dir" {
    create_committing_backend
    rm -f "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md"
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"IMPLEMENTATION_PLAN.md"* ]]
    [[ "$output" == *"templates"* ]]
}

# --- State file write and removal -------------------------------------------

@test "a failing phase writes .ralph/auto-state with the 1-based phase and child exit" {
    create_committing_backend
    MOCK_EXIT=3 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true "$RALPH" auto --skip-push --no-metrics -g "the goal" || true
    [[ -f .ralph/auto-state ]]
    grep -q '^phase=3$' .ralph/auto-state
    grep -q '^child_exit=3$' .ralph/auto-state
}

@test "a completed lifecycle removes .ralph/auto-state" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "a completed lifecycle that skipped phase 6 also removes .ralph/auto-state" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ ! -f .ralph/auto-state ]]
}

# --- Resume -----------------------------------------------------------------

@test "--resume with no state file exits 1 saying nothing to resume" {
    DEVCONTAINER=true run "$RALPH" auto --resume -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"resume"* ]]
}

@test "--resume with an out-of-range phase exits 1" {
    seed_resume_state 9
    DEVCONTAINER=true run "$RALPH" auto --resume -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"phase"* ]]
}

@test "--resume with a missing artifact exits 1 and names it" {
    seed_resume_state 4
    rm -f PROGRESS.md
    DEVCONTAINER=true run "$RALPH" auto --resume -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"PROGRESS.md"* ]]
}

@test "--resume never archives: the plan present before is present after" {
    create_committing_backend
    seed_resume_state 3
    echo "resume-marker" >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    grep -q 'resume-marker' IMPLEMENTATION_PLAN.md
}

@test "--resume re-enters at the recorded phase and reports earlier phases as resumed" {
    create_committing_backend
    seed_resume_state 3
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"1 archive   skipped — resumed at phase 3"* ]]
    [[ "$output" == *"3 plan      ran"* ]]
}

@test "--resume at phase 7 skips the retro over a progress file without entries" {
    create_committing_backend
    seed_resume_state 7
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 retro     skipped — no progress entries"* ]]
}

@test "--resume rejects a recorded phase above 7" {
    create_committing_backend
    seed_resume_state 8
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"has no valid 'phase' (1-7) to resume."* ]]
}

@test "--resume from phase 1 still enters at phase 3" {
    create_committing_backend
    seed_resume_state 1
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"2 init      skipped — resumed at phase 3"* ]]
    [[ "$output" == *"3 plan      ran"* ]]
}

@test "--resume over a stale cycle base refuses before the plan child" {
    create_committing_backend
    seed_resume_state 1
    seed_shipped_item
    git add -A -- .; git commit -q -m seed
    seed_cycle_base
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"built but not archived"* ]]
    [[ "$output" == *"without --resume"* ]]
    [[ "$output" == *"Lifecycle summary"* ]]
    [[ "$output" != *"3 plan      ran"* ]]
    grep -q '^phase=1$' .ralph/auto-state
}

@test "a plain run over a stale cycle base archives it and plans" {
    create_committing_backend
    "$RALPH" init
    seed_shipped_item
    git add -A -- .; git commit -q -m seed
    seed_cycle_base
    run_auto --skip-push --no-metrics
    [[ "$output" == *"3 plan      ran"* ]]
}

@test "a dirty specs/ refuses phase 3 and records it for --resume" {
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"specs/ has uncommitted changes in ."* ]]
    [[ "$(output_line_after 'Commit or stash them, then run: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"2 init      ran"* ]]
    run ! grep -q 'mock-planned-item' IMPLEMENTATION_PLAN.md
    grep -q '^phase=3$' .ralph/auto-state
    grep -q '^child_exit=1$' .ralph/auto-state
}

@test "--resume plans once the dirty spec is committed" {
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    git add -- specs/x.md; git commit -q -m "docs(specs): add x"
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --resume --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    grep -q 'mock-planned-item' IMPLEMENTATION_PLAN.md
}

@test "a detached HEAD refuses phase 3 and records it for --resume" {
    create_committing_backend
    mkdir -p specs
    echo "spec" > specs/x.md
    git add -- specs/x.md; git commit -q -m "docs(specs): add x"
    git checkout -q --detach
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: . is on a detached HEAD."* ]]
    [[ "$(output_line_after 'Check out a branch, then run: ')" == *" auto --resume -g the\\ goal --skip-push --no-metrics" ]]
    [[ "$output" == *"3 plan      refused — detached HEAD"* ]]
    run ! grep -q 'mock-planned-item' IMPLEMENTATION_PLAN.md
    grep -q '^phase=3$' .ralph/auto-state
    grep -q '^child_exit=1$' .ralph/auto-state
}

@test "--resume plans once the detached workspace checks out a branch" {
    create_committing_backend
    mkdir -p specs
    echo "spec" > specs/x.md
    git add -- specs/x.md; git commit -q -m "docs(specs): add x"
    git checkout -q --detach
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    git checkout -q -b work
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --resume --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    grep -q 'mock-planned-item' IMPLEMENTATION_PLAN.md
}

@test "--resume prints the recorded phase, child exit and manual-repair notice" {
    create_committing_backend
    seed_resume_state 5
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"Resumed from phase 5"* ]]
    [[ "$output" == *"child exit 1"* ]]
    [[ "$output" == *"manual repair"* ]]
}

@test "the committing mock drops and appends items on request" {
    create_committing_backend
    seed_resume_state 4
    printf -- '- [ ] **Drop me**\n  Spec: specs/mock.md item 1\n  Done when: it is gone.\n' >> IMPLEMENTATION_PLAN.md
    printf -- '- [~] **Drop me**\n- [ ] **Keep me**\n  Spec: specs/mock.md item 2\n' >> IMPLEMENTATION_PLAN.md

    MOCK_DROP_ITEM='Drop me' MOCK_APPEND_ITEM='Extra task' mock_build_pass
    [[ "$(seeded_items)" == "$(printf -- '- [~] **Drop me**\n- [x] **Keep me**\n  Spec: specs/mock.md item 2\n- [ ] **Extra task**')" ]]

    MOCK_APPEND_ITEM='Extra task' mock_build_pass
    [[ "$(seeded_items)" == "$(printf -- '- [~] **Drop me**\n- [x] **Keep me**\n  Spec: specs/mock.md item 2\n- [x] **Extra task**')" ]]

    printf -- '- [ ] **Later**\n  Spec: specs/mock.md item 3\n' >> IMPLEMENTATION_PLAN.md
    mock_build_pass
    [[ "$(seeded_items)" == "$(printf -- '- [~] **Drop me**\n- [x] **Keep me**\n  Spec: specs/mock.md item 2\n- [x] **Extra task**\n- [x] **Later**\n  Spec: specs/mock.md item 3')" ]]
}

# --- Dry run ----------------------------------------------------------------

@test "--dry-run names all seven phases and states guards run at run time" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"1 archive"* ]]
    [[ "$output" == *"6 fix"* ]]
    [[ "$output" == *"7 retro"* ]]
    [[ "$output" == *"the seven phases in order"* ]]
    [[ "$output" == *"guards are evaluated at run time"* ]]
}

@test "--dry-run shows phase 6 as ralph fix -y" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(grep -E '^ +6 fix' <<< "$output")" == "  6 fix       "*"/ralph fix "*"-y" ]]
}

@test "--dry-run invokes nothing: no artifacts, no metrics, succeeds uninitialised" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ ! -f IMPLEMENTATION_PLAN.md ]]
    [[ ! -d .ralph/logs ]]
}

@test "--dry-run shows -g on the plan row and on no other row" {
    # plan is the only phase whose work comes from the goal, so -g leaves
    # child_flags and joins the plan phase's own command line. -m and -b still
    # reach every loop phase.
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal" -m "the-model" -b claude
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"3 plan"*"-g the goal"*"-m the-model"*"-b claude"*"-y"* ]]
    [[ "$(grep -c -- '-g the goal' <<< "$output" || true)" -eq 1 ]]
    [[ "$(grep -E '^ +4 build' <<< "$output")" == *"-m the-model"* ]]
    [[ "$(grep -E '^ +4 build' <<< "$output")" != *"-g"* ]]
    [[ "$(grep -E '^ +5 review' <<< "$output")" != *"-g"* ]]
}

@test "--dry-run -q shows -q on the plan, build and review rows only" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -q -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(grep -E '^ +3 plan' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +4 build' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +5 review' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +6 fix' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +1 archive' <<< "$output")" != *"-q"* ]]
    [[ "$(grep -E '^ +2 init' <<< "$output")" != *"-q"* ]]
}

@test "--dry-run forwards -e, --verbose, --metrics and --push to the loop rows" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -e high --verbose --metrics --push -g "the goal"
    [[ "$status" -eq 0 ]]
    local row
    for row in '3 plan' '4 build' '5 review' '6 fix' '7 retro'; do
        [[ "$(grep -E "^ +$row" <<< "$output")" == *" -e high --push --metrics --verbose -y"* ]]
    done
    [[ "$(grep -E '^ +1 archive' <<< "$output")" != *"-e"* ]]
    [[ "$(grep -E '^ +2 init' <<< "$output")" != *"--verbose"* ]]
}

@test "--dry-run forwards no opposed flag when none is given" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"--verbose"* ]]
    [[ "$output" != *"--metrics"* ]]
    [[ "$output" != *"--push"* ]]
    [[ "$output" != *" -e "* ]]
    [[ "$output" != *" -m "* ]]
}

# --- Config validation (specs/019-phase-config.md §7) ---------------------------

@test "--dry-run fails on an invalid ralph.yaml before listing the phases" {
    require_yq_or_skip
    printf 'build:\n  bogus: 1\n' > ralph.yaml
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g g
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph.yaml: build.bogus is not a known key."* ]]
    [[ "$output" != *"1 archive"* ]]
}

@test "auto fails on an invalid ralph.yaml before phase 1 runs" {
    require_yq_or_skip
    create_committing_backend
    printf 'review:\n  iterations: 2\n' > ralph.yaml
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: ralph.yaml: review.iterations is not allowed"* ]]
    [[ "$output" != *"Lifecycle summary"* ]]
    [[ ! -f IMPLEMENTATION_PLAN.md ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "auto fails on an invalid central config.yaml" {
    require_yq_or_skip
    printf 'defaults:\n  skip_push: true\n' > "$RALPH_CONFIG_DIR/config.yaml"
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g g
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"defaults.skip_push is not allowed in defaults"* ]]
}

@test "auto needs mikefarah yq when a config file exists" {
    printf 'build:\n  effort: high\n' > ralph.yaml
    create_fake_yq "yq 3.4.1"
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --dry-run -g g
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"needs mikefarah yq v4"* ]]
}

@test "--dry-run lists the phases over a valid ralph.yaml" {
    require_yq_or_skip
    printf 'build:\n  effort: high\n' > ralph.yaml
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g g
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 fix"* ]]
}

@test "auto -e high puts -e high on the plan, build, review and fix rows" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -e high -g g
    [[ "$status" -eq 0 ]]
    local row
    for row in '3 plan' '4 build' '5 review' '6 fix'; do
        [[ "$(grep -E "^ +$row" <<< "$output")" == *" -e high -y"* ]]
    done
}

# --- Flag forwarding by behaviour (§11) -------------------------------------

@test "--no-metrics reaches children: no .ralph/logs directory is created" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ ! -d .ralph/logs ]]
}

@test "auto --no-metrics over a lone old store moves it" {
    create_committing_backend
    mkdir -p .ralph/metrics/r1
    printf '%s\n' '{"iteration":1}' > .ralph/metrics/r1/metrics.jsonl

    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Moved .ralph/metrics/ to .ralph/logs/."* ]]
    [[ ! -e .ralph/metrics ]]
    [[ -f .ralph/logs/r1/metrics.jsonl ]]
}

@test "auto --dry-run over a lone old store leaves it in place" {
    mkdir -p .ralph/metrics/r1
    printf '%s\n' '{"iteration":1}' > .ralph/metrics/r1/metrics.jsonl

    run_auto --dry-run
    [[ "$status" -eq 0 ]]
    [[ -f .ralph/metrics/r1/metrics.jsonl ]]
    [[ ! -e .ralph/logs ]]
}

@test "auto without --quiet shows Backend command: lines" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$output" == *"Backend command:"* ]]
}

@test "auto -q reaches children: no Backend command: line appears" {
    create_committing_backend
    run_auto -q --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 fix       ran"* ]]
    [[ "$output" != *"Backend command:"* ]]
}

@test "--skip-push reaches children: a lifecycle completes in a repo with no remote" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 fix       ran"* ]]
}

# --- Run directory (specs/023-run-logs-and-metrics.md §3) --------------------

@test "a lifecycle with metrics leaves one run folder holding every loop phase" {
    create_committing_backend
    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    local phase
    for phase in plan build review fix retro; do
        [[ -f "${runs[0]}$phase/metrics.jsonl" ]]
    done
}

@test "auto warns and runs every phase when it cannot create the run folder" {
    create_committing_backend
    mkdir -p .ralph
    touch .ralph/logs

    run_auto --skip-push
    rm -f .ralph/logs

    [[ "$status" -eq 0 ]]
    [[ "$output" == *"lifecycle metrics disabled"* ]]
    [[ "$output" != *"cannot write"* ]]
    [[ "$output" == *"7 retro     ran"* ]]
}

@test "a failed lifecycle records its run folder in .ralph/auto-state" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    grep -qx "run=${runs[0]%/}" .ralph/auto-state
}

@test "--resume reuses the recorded run folder and the retro appends to its folder" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]
    local -a before=(.ralph/logs/*/)

    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Resumed into a new run directory"* ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    [[ "${runs[0]}" == "${before[0]}" ]]
    [[ -f "${runs[0]}retro/iter-001.stream.jsonl" ]]
    [[ -f "${runs[0]}retro/iter-002.stream.jsonl" ]]
}

@test "--resume with the recorded run folder gone starts a new one and says so" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]
    local -a before=(.ralph/logs/*/)
    rm -rf "${before[0]}"

    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"Resumed into a new run directory; earlier phases are not in it."* ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    [[ "${runs[0]}" != "${before[0]}" ]]
    [[ -f "${runs[0]}retro/iter-001.stream.jsonl" ]]
}

@test "--resume --no-metrics keeps the recorded run in .ralph/auto-state" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]
    local -a before=(.ralph/logs/*/)
    grep -qx "run=${before[0]%/}" .ralph/auto-state

    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --resume --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    grep -qx "run=${before[0]%/}" .ralph/auto-state

    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Resumed into a new run directory"* ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    [[ "${runs[0]}" == "${before[0]}" ]]
}

@test "a resumed dirty specs/ refusal keeps the recorded run" {
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    run_auto --skip-push
    [[ "$status" -eq 1 ]]
    local run_line
    run_line=$(grep '^run=' .ralph/auto-state)
    [[ -n "${run_line#run=}" ]]

    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    grep -qxF "$run_line" .ralph/auto-state
}

@test "a resumed detached HEAD refusal keeps the recorded run" {
    create_committing_backend
    mkdir -p specs
    echo "spec" > specs/x.md
    git add -- specs/x.md; git commit -q -m "docs(specs): add x"
    git checkout -q --detach
    run_auto --skip-push
    [[ "$status" -eq 1 ]]
    local run_line
    run_line=$(grep '^run=' .ralph/auto-state)
    [[ -n "${run_line#run=}" ]]

    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    grep -qxF "$run_line" .ralph/auto-state
}

@test "a resumed interrupt keeps the recorded run" {
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    run_auto --skip-push
    [[ "$status" -eq 1 ]]
    local run_line
    run_line=$(grep '^run=' .ralph/auto-state)
    [[ -n "${run_line#run=}" ]]
    git add -- specs/x.md; git commit -q -m "docs(specs): add x"

    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude.real"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
prompt=\$(cat)
if echo "\$prompt" | grep -qi 'plan prompt'; then
    touch "$BATS_TEST_TMPDIR/plan-started"
    sleep 1
fi
echo "\$prompt" | "$TEST_DIR/bin/claude.real" "\$@"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    local pid status_code=0 waited=0
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true "$RALPH" auto --resume --skip-push --no-metrics -g "the goal" > "$TEST_DIR/out" 2>&1 &
    pid=$!
    while [[ ! -f "$BATS_TEST_TMPDIR/plan-started" ]] && (( waited < 100 )); do
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM "$pid"
    wait "$pid" || status_code=$?

    [[ "$status_code" -eq 130 ]]
    grep -qxF "$run_line" .ralph/auto-state
}

@test "an exported RALPH_RUN_DIR gets nothing from auto --no-metrics" {
    create_committing_backend
    local exported="$BATS_TEST_TMPDIR/exported"
    mkdir -p "$exported"
    # shellcheck disable=SC2030
    export RALPH_RUN_DIR="$exported"

    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]

    [[ -z "$(ls -A "$exported")" ]]
    grep -qx 'run=' .ralph/auto-state
}

@test "an exported RALPH_RUN_DIR gets nothing from auto with metrics" {
    create_committing_backend
    local exported="$BATS_TEST_TMPDIR/exported"
    mkdir -p "$exported"
    # shellcheck disable=SC2030,SC2031
    export RALPH_RUN_DIR="$exported"

    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    [[ -z "$(ls -A "$exported")" ]]
}

@test "an exported RALPH_RUN_DIR gets nothing when auto cannot create the run folder" {
    create_committing_backend
    mkdir -p .ralph
    touch .ralph/logs
    local exported="$BATS_TEST_TMPDIR/exported"
    mkdir -p "$exported"
    # shellcheck disable=SC2031
    export RALPH_RUN_DIR="$exported"

    run_auto --skip-push
    rm -f .ralph/logs

    [[ "$status" -eq 0 ]]
    [[ -z "$(ls -A "$exported")" ]]
}

# --- auto.json (specs/023-run-logs-and-metrics.md §3) ------------------------

@test "a lifecycle writes auto.json listing the seven phases in order" {
    create_committing_backend
    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    [[ "$(jq -r '.goal' "$json")" == "the goal" ]]
    [[ "$(jq -r '.branch' "$json")" == "$(git branch --show-current)" ]]
    jq -e '.started | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")' "$json"
    [[ "$(jq -r '[.phases[] | "\(.phase) \(.name)"] | join(",")' "$json")" \
        == "1 archive,2 init,3 plan,4 build,5 review,6 fix,7 retro" ]]
    [[ "$(jq -r '.phases[2].state' "$json")" == "ran" ]]
    [[ "$(jq -r '[.phases[].state] | unique | join(",")' "$json")" == "ran" ]]
}

@test "auto.json holds the finished phases and the unreached ones while a phase runs" {
    create_committing_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude.real"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
prompt=\$(cat)
if echo "\$prompt" | grep -qi 'plan prompt'; then
    cp .ralph/logs/*/auto.json "$BATS_TEST_TMPDIR/during-plan.json"
fi
echo "\$prompt" | "$TEST_DIR/bin/claude.real" "\$@"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    [[ "$(jq -r '[.phases[].state] | join(",")' "$BATS_TEST_TMPDIR/during-plan.json")" \
        == "ran,ran,not reached,not reached,not reached,not reached,not reached" ]]
}

@test "auto.json records the failed phase and the unreached ones after an abort" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '[.phases[].state] | join(",")' "${runs[0]}auto.json")" \
        == "ran,ran,ran,ran,ran,ran,failed — exit 1" ]]
}

@test "auto.json records the reason a phase was skipped" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '.phases[5] | "\(.name): \(.state)"' "${runs[0]}auto.json")" == "fix: skipped — no open items" ]]
    [[ "$(jq -r '.phases[6].state' "${runs[0]}auto.json")" == "ran" ]]
}

@test "auto.json records a phase 3 refusal over a dirty specs/" {
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '.phases[2] | "\(.name): \(.state)"' "${runs[0]}auto.json")" \
        == "plan: refused — specs/ has uncommitted changes" ]]
}

@test "auto.json records init as ran when its plan template is missing" {
    create_committing_backend
    rm -f "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md"
    run_auto --skip-push
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    jq -e '.phases[1] | .name == "init" and .state == "ran" and .exit == 0' "${runs[0]}auto.json"
}

@test "auto.json records the exit and times of each phase that ran, and null for one that did not" {
    create_committing_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude.real"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
prompt=\$(cat)
if echo "\$prompt" | grep -qi 'plan prompt'; then
    sleep 1
fi
echo "\$prompt" | "$TEST_DIR/bin/claude.real" "\$@"
MOCK
    chmod +x "$TEST_DIR/bin/claude"
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    local stamp='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
    jq -e '.phases[2] | .exit == 0' "$json"
    jq -e --arg stamp "$stamp" '.phases[2] | (.started | test($stamp)) and (.ended | test($stamp))' "$json"
    jq -e '.phases[2] | .started <= .ended' "$json"
    jq -e '.phases[3].started >= .phases[2].ended' "$json"
    [[ "$(jq -r '.phases[5] | "\(.name) \(.state) \(.exit) \(.started) \(.ended)"' "$json")" \
        == "fix skipped — no open items null null null" ]]
}

@test "auto.json records the exit and end time of a phase that failed" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    jq -e '.phases[6] | .state == "failed — exit 1" and .exit == 1 and (.started | type == "string") and (.ended | type == "string")' "$json"
    jq -e '[.phases[:6][].exit] | all(. == 0)' "$json"
}

@test "auto.json and the run folder keep a failed idle build, and the resume appends to them" {
    create_committing_backend
    MOCK_BUILD_IDLE=1 run_auto --skip-push
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 build     failed — exit 1"* ]]
    [[ "$output" == *"5 review    not reached"* ]]
    [[ "$output" == *"6 fix       not reached"* ]]
    [[ "$output" == *"7 retro     not reached"* ]]

    local -a runs=(.ralph/logs/*/)
    local run="${runs[0]}"
    local json="${run}auto.json"
    jq -e '.phases[3] | .name == "build" and .state == "failed — exit 1" and .exit == 1' "$json"
    [[ "$(jq -r '[.phases[4:][].state] | unique | join(",")' "$json")" == "not reached" ]]
    [[ "$(wc -l < "${run}build/metrics.jsonl")" -eq 2 ]]

    MOCK_NO_COMMIT=1 run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    local -a after=(.ralph/logs/*/)
    [[ "${#after[@]}" -eq 1 && "${after[0]}" == "$run" ]]
    [[ -f "${run}build/iter-003.stream.jsonl" ]]
    jq -e '.phases[3] | .state == "ran" and .exit == 0' "$json"
}

@test "auto.json records an interrupted phase with exit 130" {
    create_committing_backend
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude.real"
    cat > "$TEST_DIR/bin/claude" <<MOCK
#!/usr/bin/env bash
prompt=\$(cat)
if echo "\$prompt" | grep -qi 'plan prompt'; then
    touch "$BATS_TEST_TMPDIR/plan-started"
    sleep 1
fi
echo "\$prompt" | "$TEST_DIR/bin/claude.real" "\$@"
MOCK
    chmod +x "$TEST_DIR/bin/claude"

    local pid status_code=0 waited=0
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true "$RALPH" auto --skip-push -g "the goal" > "$TEST_DIR/out" 2>&1 &
    pid=$!
    while [[ ! -f "$BATS_TEST_TMPDIR/plan-started" ]] && (( waited < 100 )); do
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM "$pid"
    wait "$pid" || status_code=$?

    [[ "$status_code" -eq 130 ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.phases[2] | .name == "plan" and .state == "interrupted" and .exit == 130' "${runs[0]}auto.json"
}

@test "--resume keeps the first goal, branch, start time and the earlier auto.json entries" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    jq '.goal = "first goal" | .branch = "first-branch" | .started = "2001-02-03T04:05:06Z"' "$json" > "$BATS_TEST_TMPDIR/first.json"
    cp "$BATS_TEST_TMPDIR/first.json" "$json"

    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --resume --skip-push -g "second goal"
    [[ "$status" -eq 0 ]]

    [[ "$(jq -r '.goal, .branch, .started' "$json")" == $'first goal\nfirst-branch\n2001-02-03T04:05:06Z' ]]
    [[ "$(jq -c '.phases[:6]' "$json")" == "$(jq -c '.phases[:6]' "$BATS_TEST_TMPDIR/first.json")" ]]
    jq -e '.phases[6] | .name == "retro" and .state == "ran" and .exit == 0' "$json"
}

@test "--resume writes a fresh auto.json over a broken one" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    echo '{"goal": ' > "$json"

    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]

    [[ "$(jq -r '.goal' "$json")" == "the goal" ]]
    [[ "$(jq -r '[.phases[].phase] | join(",")' "$json")" == "1,2,3,4,5,6,7" ]]
    [[ "$(jq -r '.phases[0].state' "$json")" == "skipped — resumed at phase 7" ]]
    jq -e '.phases[6] | .state == "ran" and .exit == 0' "$json"
}

@test "auto warns once and runs every phase when it cannot write auto.json" {
    create_committing_backend
    printf '#!/usr/bin/env bash\ncase "$*" in *auto.json.*) exit 1 ;; esac\nexec %q "$@"\n' \
        "$(command -v mktemp)" > "$TEST_DIR/bin/mktemp"
    chmod +x "$TEST_DIR/bin/mktemp"

    run_auto --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 retro     ran"* ]]
    [[ "$(grep -c 'Warning: cannot write .*auto.json; lifecycle metrics disabled' <<<"$output")" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    [[ ! -e "${runs[0]}auto.json" ]]
    [[ -f "${runs[0]}retro/metrics.jsonl" ]]
}

@test "--no-metrics writes no auto.json" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ -z "$(find . -name auto.json -not -path './.git/*')" ]]
}

@test "auto init seeds the ralph-config skill and writes no ralph.yaml" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ -f .agents/skills/ralph-config/SKILL.md ]]
    [[ ! -e ralph.yaml ]]
}
