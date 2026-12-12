#!/usr/bin/env bats

# Auto lifecycle suite (specs/012-auto-lifecycle.md §11). auto runs the eight phases
# archive → init → plan → branch → build → review → fix → retro, all but branch
# as children of the same script, guards each on the plan's disk state, and reports every phase. These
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
    printf 'phase=%s\nphase_name=x\nchild_exit=1\nfailed_at=x\nphases=8\n' "$phase" > .ralph/auto-state
}

# Seed a resume at phase $1 over a detached workspace whose specs/ is dirty,
# with one plan item of marker $2.
seed_detached_dirty_resume() {
    create_committing_backend
    seed_resume_state "$1"
    echo "- [$2] **item**" >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    git checkout -q --detach
    mkdir -p specs
    echo "draft" > specs/x.md
}

# Resume at phase $1, named $2, and assert it refuses without running the child.
assert_resume_refuses_detached_dirty_specs() {
    local phase=$1 name=$2
    seed_detached_dirty_resume "$phase" " "
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: . is on a detached HEAD."* ]]
    [[ "$output" == *"Check out a branch, then run 'ralph auto --resume'."* ]]
    [[ "$output" == *"$phase $name refused — . is on a detached HEAD"* ]]
    [[ "$(git log -1 --format=%s)" == "seed" ]]
    grep -q "^phase=$phase\$" .ralph/auto-state
    grep -q '^child_exit=1$' .ralph/auto-state
}

# --- CLI acceptance, help, guard, -n rejection ------------------------------

@test "auto --help lists the mode and its options" {
    # --help is the only place an operator learns that auto exists, what the
    # phases are, and that -n belongs to no phase of it (specs/012-auto-lifecycle.md 9).
    run "$RALPH" auto --help -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"ralph auto [options]"* ]]
    [[ "$output" == *"archive, init, plan, branch, build, review, fix, retro"* ]]
    [[ "$output" == *"Auto options:"* ]]
    [[ "$output" == *"--resume"* ]]
    [[ "$output" == *"--force"* ]]
    [[ "$output" == *"      --no-branch      Skip the branch phase"* ]]
    [[ "$output" == *"      --branch         Run the branch phase; overrides enabled: false"* ]]
    [[ "$output" == *"does not accept -n/--iterations"* ]]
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
    DEVCONTAINER=true run "$RALPH" auto --dry-run --no-branch --branch -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --branch cannot be combined with --no-branch."* ]]
    DEVCONTAINER=true run "$RALPH" auto --dry-run --branch --no-branch -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: --no-branch cannot be combined with --branch."* ]]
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
    [[ "$output" == *"5 build     ran"* ]]
    [[ "$output" == *"6 review    ran"* ]]
    [[ "$output" == *"7 fix       ran"* ]]
}

@test "a lifecycle whose review files nothing skips phase 7 and exits 0" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 review    ran"* ]]
    [[ "$output" == *"7 fix       skipped"* ]]
}

@test "a lifecycle whose fix skips still runs phase 8 after it" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 fix       skipped"* ]]
    [[ "$output" == *"8 retro     ran"* ]]
}

@test "a failed retro writes phase 8 and its child exit to .ralph/auto-state" {
    create_committing_backend
    MOCK_RETRO_EXIT=4 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push --no-metrics -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Re-run: "*" auto --resume"* ]]
    grep -q '^phase=8$' .ralph/auto-state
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
    [[ "$output" == *"Resumed from phase 8"* ]]
    [[ "$output" == *"8 retro     ran"* ]]
    [[ "$output" == *"5 build     skipped — resumed at phase 8"* ]]
    [[ "$(git rev-parse HEAD)" == "$head_before" ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "the report prints the eight numbered phase rows" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$output" == *"1 archive"* ]]
    [[ "$output" == *"2 init"* ]]
    [[ "$output" == *"3 plan"* ]]
    [[ "$output" == *"4 branch"* ]]
    [[ "$output" == *"8 retro"* ]]
    [[ "$output" == *"Artifacts: IMPLEMENTATION_PLAN.md and PROGRESS.md"* ]]
}

# --- Guards and skip reasons ------------------------------------------------

@test "phase 6 is skipped when open items remain, naming the count" {
    create_committing_backend
    seed_resume_state 6
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    echo "- [ ] **open**" >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 review    skipped — 1 open items remain"* ]]
}

@test "phase 6 is skipped when the plan holds no shipped item" {
    create_committing_backend
    seed_resume_state 6
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 review    skipped — no shipped items"* ]]
}

@test "phase 6 is skipped without a cycle base" {
    # The child's fourth precondition refuses a run with no .ralph/cycle-base.
    # Without the matching guard auto would report a failed lifecycle for a
    # condition it exists to absorb.
    create_committing_backend
    seed_resume_state 6
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"6 review    skipped — no cycle base"* ]]
}

@test "phase 5 is skipped when the plan holds no open item" {
    create_committing_backend
    seed_resume_state 5
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"5 build     skipped — no open items"* ]]
}

@test "phase 7 is skipped with 'no plan artifacts' when PROGRESS.md vanishes mid-run" {
    # The 5/7/6 guards read the tree afresh each phase. A build that removes
    # PROGRESS.md leaves phase 7's guard naming plan artifacts, not only the plan.
    create_committing_backend
    # Wrap the mock: after a build commit, drop PROGRESS.md so phase 7 guards out.
    sed -i.bak 's#git commit -q -m "mock build commit" >/dev/null 2>&1#&; rm -f PROGRESS.md#' "$TEST_DIR/bin/claude"
    rm -f "$TEST_DIR/bin/claude.bak"
    run_auto --skip-push --no-metrics
    [[ "$output" == *"7 fix       skipped — no plan artifacts"* ]]
}

@test "phase 7 runs ralph fix, which reads the fix section" {
    require_yq_or_skip
    create_committing_backend
    printf 'build:\n  effort: high\nfix:\n  effort: low\n' > ralph.yaml
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 fix       ran"* ]]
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
    [[ "$output" == *"4 branch    not reached"* ]]
    [[ "$output" == *"5 build     not reached"* ]]
    [[ "$output" == *"6 review    not reached"* ]]
    [[ "$output" == *"8 retro     not reached"* ]]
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
    grep -q '^phases=8$' .ralph/auto-state
    [[ -z "$(sed -n '/^branch_source=/p' .ralph/auto-state)" ]]
}

@test "a completed lifecycle removes .ralph/auto-state" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ ! -f .ralph/auto-state ]]
}

@test "a completed lifecycle that skipped phase 7 also removes .ralph/auto-state" {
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

@test "--resume at phase 8 skips the retro over a progress file without entries" {
    create_committing_backend
    seed_resume_state 8
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"8 retro     skipped — no progress entries"* ]]
}

@test "--resume rejects a recorded phase above 8" {
    create_committing_backend
    seed_resume_state 9
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"has no valid 'phase' (1-8) to resume."* ]]
}

@test "--resume refuses a state file without the phase count" {
    create_committing_backend
    seed_resume_state 3
    sed -i.bak '/^phases=/d' .ralph/auto-state && rm .ralph/auto-state.bak
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: .ralph/auto-state predates the branch phase; re-run 'ralph auto -g <goal>' without --resume."* ]]
    [[ "$output" == *"Lifecycle summary"* ]]
    [[ "$output" == *"3 plan      not reached"* ]]
    grep -q '^phase=3$' .ralph/auto-state
}

@test "--resume rejects a recorded phase of 0" {
    create_committing_backend
    seed_resume_state 0
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"has no valid 'phase' (1-8) to resume."* ]]
}

@test "--resume refuses a state file with another phase count" {
    create_committing_backend
    seed_resume_state 3
    sed -i.bak 's/^phases=.*/phases=7/' .ralph/auto-state && rm .ralph/auto-state.bak
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"predates the branch phase"* ]]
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

@test "phase 3 plans over a dirty specs/ on a detached HEAD" {
    create_committing_backend
    git checkout -q --detach
    mkdir -p specs
    echo "draft" > specs/x.md
    run_auto --skip-push --no-metrics
    [[ "$output" == *"3 plan      ran"* ]]
    grep -q 'mock-planned-item' IMPLEMENTATION_PLAN.md
}

@test "--resume refuses build over a dirty specs/ on a detached HEAD" {
    assert_resume_refuses_detached_dirty_specs 5 "build    "
}

@test "--resume refuses fix over a dirty specs/ on a detached HEAD" {
    assert_resume_refuses_detached_dirty_specs 7 "fix      "
}

@test "--resume skips build with no open item over a detached dirty specs/" {
    seed_detached_dirty_resume 5 x
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"5 build     skipped — no open items"* ]]
}

@test "--resume prints the recorded phase, child exit and manual-repair notice" {
    create_committing_backend
    seed_resume_state 6
    printf -- '- [x] **shipped**\n  Spec: specs/mock.md item 1\n' >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"Resumed from phase 6"* ]]
    [[ "$output" == *"child exit 1"* ]]
    [[ "$output" == *"manual repair"* ]]
}

# --- Branch phase (specs/031-branch-phase.md §3) ----------------------------

# Resume at phase 4 on main, with the plan that stdin appends.
seed_branch_resume() {
    git branch -M main
    create_committing_backend
    seed_resume_state 4
    cat >> IMPLEMENTATION_PLAN.md
    git add -A -- .; git commit -q -m seed
}

# Plan an open item in a nested repository source/a on main.
seed_branch_resume_in_source_a() {
    nested_repo source/a
    git -C source/a branch -M main
    seed_branch_resume <<'PLAN'
- [ ] **open**
  Files: `source/a/x.md`
PLAN
}

# Fail the cut in source/a after the workspace took the fallback name.
fail_fallback_cut() {
    seed_branch_resume_in_source_a
    # A branch named feat leaves no room for refs/heads/feat/<slug>.
    git -C source/a branch feat
    MOCK_BRANCH_NAME="wip/mock-branch" run_auto --resume --skip-push
    git -C source/a branch -q -D feat
}

# Resume in a process group of its own, so a stub's 'kill -TERM 0' stops auto and
# not the suite.
resume_in_own_group() {
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true \
        run setsid -w "$RALPH" auto --resume --skip-push -g "the goal" "$@"
}

# Stop auto at the first checkout in the workspace.
interrupt_at_checkout() {
    printf '#!/usr/bin/env bash\nkill -TERM 0\n' > .git/hooks/post-checkout
    chmod +x .git/hooks/post-checkout
}

# Stop a resume with an mktemp stub at write number $1 of auto.json.
resume_interrupted_at_auto_json_write() {
    cat > "$TEST_DIR/bin/mktemp" <<STUB
#!/usr/bin/env bash
if [[ "\$*" == *auto.json.* ]]; then
    echo >> "$BATS_TEST_TMPDIR/auto-json-writes"
    (( \$(wc -l < "$BATS_TEST_TMPDIR/auto-json-writes") != $1 )) || kill -TERM 0
fi
exec "$(command -v mktemp)" "\$@"
STUB
    chmod +x "$TEST_DIR/bin/mktemp"
    resume_in_own_group
}

@test "phase 4 cuts the model's branch ahead of the first build" {
    git branch -M main
    create_committing_backend
    local start
    start=$(git rev-parse main)
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch" ]]
    [[ "$(cat .ralph/feature-branch)" == "feat/mock-branch" ]]
    [[ "$(git rev-parse main)" == "$start" ]]
}

@test "phase 4 passes -b, -m and -e to the branch call" {
    require_yq_or_skip
    printf 'branch:\n  backend: codex\n' > ralph.yaml
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push -b claude -m the-model -e medium
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '"\(.backend) \(.model) \(.effort)"' "${runs[0]}branch/metrics.jsonl")" \
        == "claude the-model medium" ]]
}

@test "phase 4 is skipped as disabled under enabled: false" {
    require_yq_or_skip
    git branch -M main
    create_committing_backend
    printf 'branch:\n  enabled: false\n' > ralph.yaml
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — disabled"* ]]
    [[ "$(git branch --show-current)" == "main" ]]
    [[ ! -f .ralph/feature-branch ]]

    seed_resume_state 4
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"4 branch    skipped — disabled"* ]]
}

@test "--no-branch skips phase 4 and build commits the specs on the current branch" {
    git branch -M main
    create_committing_backend
    mkdir -p specs
    echo "draft" > specs/x.md
    run_auto --no-branch --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — disabled"* ]]
    [[ "$(git branch --show-current)" == "main" ]]
    [[ "$(git log --format=%s main -- specs/x.md)" == "docs(specs): record plan decisions" ]]
    [[ ! -f .ralph/feature-branch ]]
}

@test "--branch runs phase 4 over enabled: false" {
    require_yq_or_skip
    printf 'branch:\n  enabled: false\n' > ralph.yaml
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --branch --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch" ]]
}

@test "phase 4 is skipped when the plan holds no open item" {
    seed_branch_resume <<< "- [x] **shipped**"
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — no open items"* ]]
    [[ ! -f .ralph/feature-branch ]]
}

@test "branch metrics: false records no branch phase folder" {
    require_yq_or_skip
    printf 'branch:\n  metrics: false\n' > ralph.yaml
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    local -a runs=(.ralph/logs/*/)
    [[ -d "${runs[0]}build" ]]
    [[ ! -e "${runs[0]}branch" ]]
}

@test "--metrics records the branch phase over metrics: false" {
    require_yq_or_skip
    printf 'branch:\n  metrics: false\n' > ralph.yaml
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push --metrics
    [[ "$status" -eq 0 ]]
    local -a runs=(.ralph/logs/*/)
    [[ -f "${runs[0]}branch/metrics.jsonl" ]]
}

@test "a stale base in phase 4 sends the resume back to plan" {
    seed_branch_resume_in_source_a
    add_origin source/a "$BATS_TEST_TMPDIR/a.git"
    advance_origin "$BATS_TEST_TMPDIR/a.git"
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 branch    refused — ./source/a not at origin/main"* ]]
    grep -qx 'phase=3' .ralph/auto-state
    grep -qx 'phase_name=plan' .ralph/auto-state
    grep -qx 'child_exit=1' .ralph/auto-state
}

@test "a phase 4 resume refuses a stale main with phase=3" {
    seed_branch_resume <<< "- [ ] **open**"
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    advance_origin "$BATS_TEST_TMPDIR/workspace.git"
    # An inherited value must not count as a check.
    BRANCH_BASE_VERIFIED=true run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 branch    refused — . not at origin/main"* ]]
    [[ ! -f .ralph/feature-branch ]]
    grep -qx 'phase=3' .ralph/auto-state
    grep -qx 'phase_name=plan' .ralph/auto-state
}

@test "phase 4 does not check again a base that the check before plan passed" {
    create_committing_backend
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    # Someone else pushes to main while the planner runs.
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude-reply"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
prompt=$(cat)
if grep -qi 'plan prompt' <<< "$prompt"; then advance_origin "$MOVED_ORIGIN"; fi
exec "$(dirname "$0")/claude-reply" <<< "$prompt"
MOCK
    chmod +x "$TEST_DIR/bin/claude"
    export -f advance_origin
    MOVED_ORIGIN="$BATS_TEST_TMPDIR/workspace.git" run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    [[ "$(git ls-remote origin refs/heads/main | cut -f1)" != "$(git rev-parse main)" ]]
}

@test "a failed cut records phase 4 and exits 1" {
    # A branch named feat leaves no room for refs/heads/feat/<slug>.
    git branch feat
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"4 branch    failed — exit 1"* ]]
    [[ "$output" == *"5 build     not reached"* ]]
    grep -qx 'phase=4' .ralph/auto-state
}

@test "phase 4 cuts one repository from origin/main and carries the spec commit" {
    create_committing_backend
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    local base
    base=$(git rev-parse origin/main)
    mkdir -p specs
    echo "draft" > specs/x.md
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    [[ "$(cat .ralph/feature-branch)" == "feat/mock-branch" ]]
    [[ "$(git log --format=%s origin/main..feat/mock-branch -- specs/x.md)" == "docs(specs): record plan decisions" ]]
    [[ "$(git merge-base main feat/mock-branch)" == "$base" ]]
    [[ "$(git rev-parse main)" == "$base" ]]
}

@test "phase 4 cuts the workspace and the planned services but not a third one" {
    git branch -M main
    local service
    for service in a b c; do
        nested_repo "source/$service"
        git -C "source/$service" branch -M main
    done
    seed_branch_resume <<'PLAN'
- [ ] **first**
  Files: `source/a/x.md`
- [ ] **second**
  Files: `source/b/y.md`
PLAN
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 3 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch" ]]
    [[ "$(git -C source/a branch --show-current)" == "feat/mock-branch" ]]
    [[ "$(git -C source/b branch --show-current)" == "feat/mock-branch" ]]
    [[ "$(git -C source/c branch --show-current)" == "main" ]]
    [[ -z "$(git -C source/c branch --list feat/mock-branch)" ]]
}

@test "phase 4 is skipped as already on the shared branch with no model call" {
    seed_branch_resume_in_source_a
    git checkout -q -b feat/mine
    git -C source/a checkout -q -b feat/mine
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — already on feat/mine"* ]]
    [[ "$(cat .ralph/feature-branch)" == "feat/mine" ]]
    local -a runs=(.ralph/logs/*/)
    [[ -d "${runs[0]}build" ]]
    [[ ! -e "${runs[0]}branch" ]]
}

@test "phase 4 refuses a checked-out name that a repository holds" {
    seed_branch_resume_in_source_a
    git -C source/a checkout -q -b feat/x
    git branch feat/x
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: feat/x already exists in .; the branch phase cannot cut it there."* ]]
    [[ "$output" == *"Check out feat/x in ., then run 'ralph auto --resume'."* ]]
    [[ "$output" == *"4 branch    refused — feat/x exists in ."* ]]
    [[ "$output" == *"5 build     not reached"* ]]
    [[ ! -e .ralph/feature-branch ]]
    [[ "$(git branch --show-current)" == "main" ]]
    grep -qx 'phase=4' .ralph/auto-state
    grep -qx 'phase_name=branch' .ralph/auto-state
    grep -qx 'child_exit=1' .ralph/auto-state
}

@test "phase 4 gives the main repositories the one checked-out feature branch" {
    seed_branch_resume_in_source_a
    git -C source/a checkout -q -b feat/other
    printf '#!/usr/bin/env bash\ntouch "%s"\n' "$BATS_TEST_TMPDIR/source-a-checkout" \
        > source/a/.git/hooks/post-checkout
    chmod +x source/a/.git/hooks/post-checkout
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/other in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/other" ]]
    [[ ! -e "$BATS_TEST_TMPDIR/source-a-checkout" ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "existing"' "${runs[0]}auto.json"
    [[ -d "${runs[0]}build" ]]
    [[ ! -e "${runs[0]}branch" ]]
}

@test "phase 4 asks the model when two feature branches differ" {
    local service
    for service in a b; do
        nested_repo "source/$service"
        git -C "source/$service" branch -M main
    done
    git -C source/a checkout -q -b feat/one
    git -C source/b checkout -q -b feat/two
    seed_branch_resume <<'PLAN'
- [ ] **first**
  Files: `source/a/x.md`
- [ ] **second**
  Files: `source/b/y.md`
PLAN
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch" ]]
    [[ "$(git -C source/a branch --show-current)" == "feat/one" ]]
    [[ "$(git -C source/b branch --show-current)" == "feat/two" ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "model"' "${runs[0]}auto.json"
    [[ -f "${runs[0]}branch/metrics.jsonl" ]]
}

@test "phase 4 skips different feature branches with the workspace's branch" {
    seed_branch_resume_in_source_a
    git checkout -q -b feat/one
    git -C source/a checkout -q -b feat/two
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — already on feat/one"* ]]
    [[ "$(cat .ralph/feature-branch)" == "feat/one" ]]
    [[ "$(git -C source/a branch --show-current)" == "feat/two" ]]
    local -a runs=(.ralph/logs/*/)
    [[ -d "${runs[0]}build" ]]
    [[ ! -e "${runs[0]}branch" ]]
}

@test "phase 4 keeps a repository on another feature branch beside the cycle branch" {
    seed_branch_resume_in_source_a
    echo "feat/cycle" > .ralph/feature-branch
    git -C source/a checkout -q -b feat/other
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/cycle in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/cycle" ]]
    [[ "$(git -C source/a branch --show-current)" == "feat/other" ]]
}

# Make the branch call, and no other call, exit 1 after its usual reply.
fail_branch_calls() {
    mv "$TEST_DIR/bin/claude" "$TEST_DIR/bin/claude-reply"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
prompt=$(cat)
"$(dirname "$0")/claude-reply" <<< "$prompt" || exit
[[ "$prompt" != *"Branch prompt"* ]]
MOCK
    chmod +x "$TEST_DIR/bin/claude"
}

@test "phase 4 takes the fallback name over an invalid model reply" {
    seed_branch_resume <<< "- [ ] **open**"
    MOCK_BRANCH_NAME="wip/mock-branch" run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"$'\n'* ]]
    [[ "$(git branch --show-current)" == "feat/the-goal" ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "fallback"' "${runs[0]}auto.json"
}

@test "phase 4 takes the fallback name when the branch call exits 1" {
    seed_branch_resume <<< "- [ ] **open**"
    fail_branch_calls
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"* ]]
    [[ "$(git branch --show-current)" == "feat/the-goal" ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "fallback"' "${runs[0]}auto.json"
}

@test "phase 4 cuts <name>-2 when the model's name is a local branch" {
    git branch feat/mock-branch
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch-2 in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch-2" ]]
    [[ "$(cat .ralph/feature-branch)" == "feat/mock-branch-2" ]]
}

@test "phase 4 cuts <name>-2 when the model's name is a branch on origin only" {
    seed_branch_resume <<< "- [ ] **open**"
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    git -C "$BATS_TEST_TMPDIR/workspace.git" branch feat/mock-branch main
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch-2 in 1 repos"* ]]
    [[ "$(git branch --show-current)" == "feat/mock-branch-2" ]]
    [[ -z "$(git branch --list feat/mock-branch)" ]]
}

@test "push guard in auto hints at auto --resume" {
    seed_branch_resume <<< "- [ ] **open**"
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    echo feat/x > .ralph/feature-branch
    run_auto --resume --no-branch --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: . is on main, but this cycle works on feat/x; Ralph does not push it."* ]]
    [[ "$output" == *"Move the commits to feat/x in ., then run 'ralph auto --resume'."* ]]
    [[ "$output" != *"then run 'ralph build'."* ]]
}

@test "an interrupted branch call leaves no temporary stream file" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_branch_resume <<< "- [ ] **open**"
    mkdir "$BATS_TEST_TMPDIR/tmp"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
ls -A "$TMPDIR" > "$TMPDIR/../listing.part"
mv "$TMPDIR/../listing.part" "$TMPDIR/../listing"
sleep 5
MOCK

    # A process group of its own, so the signal reaches every process as Ctrl-C does.
    local pid status_code=0 waited=0
    TMPDIR="$BATS_TEST_TMPDIR/tmp" PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true \
        setsid "$RALPH" auto --resume --skip-push --no-metrics -g "the goal" > "$TEST_DIR/out" 2>&1 &
    pid=$!
    while [[ ! -f "$BATS_TEST_TMPDIR/listing" ]] && (( waited < 100 )); do
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM -- "-$pid"
    wait "$pid" || status_code=$?

    [[ "$status_code" -eq 130 ]]
    grep -q '^ralph\.' "$BATS_TEST_TMPDIR/listing"
    [[ -z "$(find "$BATS_TEST_TMPDIR/tmp" -maxdepth 1 -name 'ralph.*' -print -quit)" ]]
}

# --- Checks before plan (specs/031-branch-phase.md §3) ----------------------

# Put the workspace on main, one commit behind a bare origin.
stale_workspace() {
    add_origin . "$BATS_TEST_TMPDIR/workspace.git"
    advance_origin "$BATS_TEST_TMPDIR/workspace.git"
}

# Archive an earlier cycle that worked on feat/previous.
archive_previous_cycle() {
    mkdir -p .ralph/20260101-000000
    echo "feat/previous" > .ralph/20260101-000000/feature-branch
}

@test "a workspace behind origin/main refuses before plan with phase=3" {
    stale_workspace
    run_auto --skip-push
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: . is not at origin/main; the branch phase cuts the feature branch from there."* ]]
    [[ "$output" == *"Pull or push main in ., then run 'ralph auto --resume'."* ]]
    [[ "$output" == *"3 plan      refused — . not at origin/main"* ]]
    [[ "$output" == *"4 branch    not reached"* ]]
    [[ "$output" != *"TEST BUG"* ]]
    grep -qx 'phase=3' .ralph/auto-state
    grep -qx 'phase_name=plan' .ralph/auto-state
    grep -qx 'child_exit=1' .ralph/auto-state
    local -a runs=(.ralph/logs/*/)
    jq -e '.phases[2].state == "refused — . not at origin/main"' "${runs[0]}auto.json"
}

@test "a workspace on a feature branch plans while origin/main is ahead" {
    create_committing_backend
    stale_workspace
    git checkout -q -b feat/mine
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"3 plan      ran"* ]]
}

@test "--no-branch plans over a stale base and the previous cycle's branch" {
    create_committing_backend
    stale_workspace
    nested_repo source/a
    git -C source/a checkout -q -b feat/previous
    archive_previous_cycle
    run_auto --no-branch --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"3 plan      ran"* ]]
}

@test "a goal repository behind origin/main refuses before plan" {
    nested_repo source/a
    add_origin source/a "$BATS_TEST_TMPDIR/a.git"
    advance_origin "$BATS_TEST_TMPDIR/a.git"
    echo "goal" > source/a/goal.md
    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto -g source/a/goal.md --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"3 plan      refused — ./source/a not at origin/main"* ]]
    [[ "$output" != *"TEST BUG"* ]]
}

@test "the check before plan passes the previous cycle's branch" {
    create_committing_backend
    git branch -M main
    nested_repo source/a
    git -C source/a branch -M main
    git -C source/a checkout -q -b feat/previous
    archive_previous_cycle
    mkdir -p source/a/specs
    echo "draft" > source/a/specs/x.md
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"3 plan      ran"* ]]
    [[ "$output" == *"4 branch    ran — feat/previous in 1 repos"* ]]
    [[ "$(git -C source/a branch --show-current)" == "feat/previous" ]]
}

# --- Dry run ----------------------------------------------------------------

@test "--dry-run names all eight phases and states guards run at run time" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"1 archive"* ]]
    [[ "$output" == *"7 fix"* ]]
    [[ "$output" == *"8 retro"* ]]
    [[ "$output" == *"the eight phases in order"* ]]
    [[ "$output" == *"guards are evaluated at run time"* ]]
    [[ "$output" == *"4 branch    branch (in auto) -b claude -m haiku"* ]]
}

@test "--dry-run prints the branch run card after the phase list" {
    use_relative_config_dir
    git checkout -q -b work
    DEVCONTAINER=true run --separate-stderr "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"8 retro"*"━━ ralph branch "* ]]
    [[ "$(card_row backend "$stderr" branch)" == "backend: claude model: haiku effort: low" ]]
    [[ "$(card_row branch "$stderr" branch)" == "branch: work" ]]
    [[ "$(card_row prompt "$stderr" branch)" == "prompt: $RALPH_CONFIG_DIR/prompts/branch.md" ]]
    [[ "$(card_row enabled "$stderr" branch)" == "enabled: on" ]]
    [[ "$(card_row metrics "$stderr" branch)" == "metrics: off (dry-run)" ]]
    [[ "$(card_row quiet "$stderr" branch)" == "quiet: off" ]]
    [[ -z "$(card_row iterations "$stderr" branch)" ]]
    [[ "$stderr" != *"TEST BUG"* ]]
    [[ ! -e .ralph/feature-branch ]]
}

@test "--dry-run --no-branch prints enabled: off on the branch card" {
    DEVCONTAINER=true run --separate-stderr "$RALPH" auto --dry-run --no-branch -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(card_row enabled "$stderr" branch)" == "enabled: off" ]]
}

@test "--dry-run resolves the branch row and card from -b, -m, -e and -q" {
    DEVCONTAINER=true run --separate-stderr "$RALPH" auto --dry-run -b codex -m the-model -e high -q -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"4 branch    branch (in auto) -b codex -m the-model"* ]]
    [[ "$(card_row backend "$stderr" branch)" == "backend: codex model: the-model effort: high" ]]
    [[ "$(card_row quiet "$stderr" branch)" == "quiet: on" ]]
}

@test "--dry-run takes the branch card's quiet from the config file" {
    require_yq_or_skip
    printf 'branch:\n  quiet: true\n' > ralph.yaml
    DEVCONTAINER=true run --separate-stderr "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(card_row quiet "$stderr" branch)" == "quiet: on" ]]
}

@test "--dry-run prints prompt: none and succeeds without a branch prompt" {
    rm "$RALPH_CONFIG_DIR/prompts/branch.md"
    DEVCONTAINER=true run --separate-stderr "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(card_row prompt "$stderr" branch)" == "prompt: none" ]]
}

@test "--dry-run shows phase 7 as ralph fix -y" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(grep -E '^ +7 fix' <<< "$output")" == "  7 fix       "*"/ralph fix "*"-y" ]]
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
    [[ "$(grep -E '^ +5 build' <<< "$output")" == *"-m the-model"* ]]
    [[ "$(grep -E '^ +5 build' <<< "$output")" != *"-g"* ]]
    [[ "$(grep -E '^ +6 review' <<< "$output")" != *"-g"* ]]
}

@test "--dry-run -q shows -q on the plan, build and review rows only" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -q -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$(grep -E '^ +3 plan' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +5 build' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +6 review' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +7 fix' <<< "$output")" == *" -q "* ]]
    [[ "$(grep -E '^ +1 archive' <<< "$output")" != *"-q"* ]]
    [[ "$(grep -E '^ +2 init' <<< "$output")" != *"-q"* ]]
}

@test "--dry-run forwards -e, --verbose, --metrics and --push to the loop rows" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -e high --verbose --metrics --push -g "the goal"
    [[ "$status" -eq 0 ]]
    local row
    for row in '3 plan' '5 build' '6 review' '7 fix' '8 retro'; do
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
    # The branch row always names the model it resolved; the child rows must not.
    [[ "$(grep -vE '^ +4 branch' <<< "$output")" != *" -m "* ]]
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
    [[ "$output" == *"7 fix"* ]]
}

@test "auto -e high puts -e high on the plan, build, review and fix rows" {
    DEVCONTAINER=true run "$RALPH" auto --dry-run -e high -g g
    [[ "$status" -eq 0 ]]
    local row
    for row in '3 plan' '5 build' '6 review' '7 fix'; do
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
    [[ "$output" == *"7 fix       ran"* ]]
    [[ "$output" != *"Backend command:"* ]]
}

@test "--skip-push reaches children: a lifecycle completes in a repo with no remote" {
    create_committing_backend
    run_auto --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"7 fix       ran"* ]]
}

# --- Run directory (specs/023-run-logs-and-metrics.md §3) --------------------

@test "a lifecycle with metrics leaves one run folder holding every loop phase" {
    create_committing_backend
    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "${#runs[@]}" -eq 1 ]]
    local phase
    for phase in plan branch build review fix retro; do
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
    [[ "$output" == *"8 retro     ran"* ]]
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

@test "a resumed detached HEAD refusal keeps the recorded run" {
    seed_detached_dirty_resume 5 " "
    run_auto --resume --skip-push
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
    MOCK_EXIT=3 run_auto --skip-push
    [[ "$status" -eq 1 ]]
    local run_line
    run_line=$(grep '^run=' .ralph/auto-state)
    [[ -n "${run_line#run=}" ]]
    echo "branch_source=fallback" >> .ralph/auto-state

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
    BRANCH_SOURCE=model PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true \
        "$RALPH" auto --resume --skip-push --no-metrics -g "the goal" > "$TEST_DIR/out" 2>&1 &
    pid=$!
    while [[ ! -f "$BATS_TEST_TMPDIR/plan-started" ]] && (( waited < 100 )); do
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM "$pid"
    wait "$pid" || status_code=$?

    [[ "$status_code" -eq 130 ]]
    grep -qxF "$run_line" .ralph/auto-state
    grep -qx "branch_source=fallback" .ralph/auto-state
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

@test "a lifecycle writes auto.json listing the eight phases in order" {
    git branch -M main
    create_committing_backend
    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    [[ "$(jq -r '.goal' "$json")" == "the goal" ]]
    [[ "$(jq -r '.branch' "$json")" == "main" ]]
    jq -e '.started | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")' "$json"
    [[ "$(jq -r '[.phases[] | "\(.phase) \(.name)"] | join(",")' "$json")" \
        == "1 archive,2 init,3 plan,4 branch,5 build,6 review,7 fix,8 retro" ]]
    [[ "$(jq -r '.phases[2].state' "$json")" == "ran" ]]
    [[ "$(jq -r '[.phases[].state] | unique | join(",")' "$json")" == "ran,ran — feat/mock-branch in 1 repos" ]]
}

@test "auto.json records the cycle branch, its source and the cut repositories" {
    git branch -M main
    create_committing_backend
    run_auto --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    [[ "$(jq -r '.feature_branch' "$json")" == "feat/mock-branch" ]]
    [[ "$(jq -r '.branch_source' "$json")" == "model" ]]
    [[ "$(jq -c '.branched_repos' "$json")" == '["."]' ]]
    [[ "$(jq -r '.branch' "$json")" == "main" ]]
}

@test "a resume after a failed cut appends the rest to branched_repos with no model call" {
    seed_branch_resume_in_source_a
    # A branch named feat leaves no room for refs/heads/feat/<slug>.
    git -C source/a branch feat
    run_auto --resume --skip-push
    [[ "$status" -eq 1 ]]
    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/mock-branch", "model", ["."]]' "$json"

    git -C source/a branch -q -D feat
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    jq -e '[.feature_branch, .branch_source, .branched_repos]
        == ["feat/mock-branch", "model", [".", "./source/a"]]' "$json"
    [[ "$(wc -l < "${runs[0]}branch/metrics.jsonl")" -eq 1 ]]
    [[ "$output" != *"(fallback name)"* ]]
}

@test "a resume after a failed cut of a fallback name reports the suffix" {
    fail_fallback_cut
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"$'\n'* ]]
}

@test "a --no-metrics resume after a failed cut of a fallback name reports the suffix" {
    fail_fallback_cut
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"$'\n'* ]]
}

@test "a failed --no-metrics resume keeps branch_source in .ralph/auto-state" {
    fail_fallback_cut
    git -C source/a branch feat
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 1 ]]
    grep -qx "branch_source=fallback" .ralph/auto-state
}

@test "a resume takes the suffix from .ralph/auto-state and keeps the auto.json branch_source" {
    fail_fallback_cut
    sed -i.bak 's/^branch_source=.*/branch_source=model/' .ralph/auto-state && rm .ralph/auto-state.bak
    run_auto --resume --skip-push
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos"$'\n'* ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "fallback"' "${runs[0]}auto.json"
}

@test "a resume without a branch_source line takes the one in auto.json" {
    fail_fallback_cut
    sed -i.bak '/^branch_source=/d' .ralph/auto-state && rm .ralph/auto-state.bak
    run_auto --resume --skip-push
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"$'\n'* ]]
}

@test "a resume into a new run directory records the branch_source of .ralph/auto-state" {
    fail_fallback_cut
    rm -r .ralph/logs
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branch_source == "fallback"' "${runs[0]}auto.json"
}

@test "a refusal before plan keeps branch_source in .ralph/auto-state" {
    create_committing_backend
    stale_workspace
    seed_resume_state 3
    echo "branch_source=fallback" >> .ralph/auto-state
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"3 plan      refused — . not at origin/main"* ]]
    grep -qx "branch_source=fallback" .ralph/auto-state
}

@test "a detached HEAD refusal keeps branch_source in .ralph/auto-state" {
    seed_detached_dirty_resume 5 " "
    echo "branch_source=fallback" >> .ralph/auto-state
    run_auto --resume --skip-push --no-metrics
    [[ "$output" == *"5 build     refused — . is on a detached HEAD"* ]]
    grep -qx "branch_source=fallback" .ralph/auto-state
}

@test "a resume that cuts nothing adds no fallback suffix" {
    fail_fallback_cut
    git -C source/a checkout -q -b feat/the-goal
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    skipped — already on feat/the-goal"$'\n'* ]]
}

@test "a resume that names the branch again adds no fallback suffix" {
    fail_fallback_cut
    git checkout -q main
    git branch -q -D feat/the-goal
    rm .ralph/feature-branch
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 2 repos"$'\n'* ]]
}

@test "a resume after a second failed cut reports the source of the new name" {
    fail_fallback_cut
    git checkout -q main
    git branch -q -D feat/the-goal
    rm .ralph/feature-branch
    git -C source/a branch feat
    run_auto --resume --skip-push
    [[ "$status" -eq 1 ]]

    git -C source/a branch -q -D feat
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/mock-branch in 1 repos"$'\n'* ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '[.feature_branch, .branch_source] == ["feat/the-goal", "fallback"]' "${runs[0]}auto.json"
}

@test "a resume after an interrupted fallback cut reports the suffix" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_branch_resume_in_source_a
    interrupt_at_checkout
    MOCK_BRANCH_NAME="wip/mock-branch" resume_in_own_group --no-metrics
    [[ "$status" -eq 130 ]]

    rm .git/hooks/post-checkout
    run_auto --resume --skip-push --no-metrics
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"4 branch    ran — feat/the-goal in 1 repos (fallback name)"$'\n'* ]]
}

@test "a resume after an interrupted cut records the repositories cut before it" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_branch_resume_in_source_a
    interrupt_at_checkout
    MOCK_BRANCH_NAME="wip/mock-branch" resume_in_own_group
    [[ "$status" -eq 130 ]]
    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/the-goal", "fallback", ["."]]' "$json"

    rm .git/hooks/post-checkout
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]
    jq -e '[.feature_branch, .branch_source, .branched_repos]
        == ["feat/the-goal", "fallback", [".", "./source/a"]]' "$json"
}

@test "an interrupt after a failed cut records each cut repository once" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_branch_resume_in_source_a
    git -C source/a branch feat
    # The first write opens phase 4; the second is the report of the failed cut.
    resume_interrupted_at_auto_json_write 2
    [[ "$status" -eq 130 ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '.branched_repos == ["."]' "${runs[0]}auto.json"
}

@test "an interrupt before the cut records no inherited branch name" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_branch_resume <<< "- [ ] **open**"
    echo "feat/the-goal" > .ralph/feature-branch
    BRANCH_NAME=main BRANCH_TO_CUT=. resume_interrupted_at_auto_json_write 1
    [[ "$status" -eq 130 ]]
    local -a runs=(.ralph/logs/*/)
    jq -e '[.feature_branch, .branched_repos] == [null, null]' "${runs[0]}auto.json"
}

@test "an interrupt before the first phase exits 130 and keeps the state file" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_resume_state 4
    cp .ralph/auto-state "$BATS_TEST_TMPDIR/auto-state"
    mkdir -p "$TEST_DIR/bin"
    printf '#!/usr/bin/env bash\nkill -TERM 0\n' > "$TEST_DIR/bin/date"
    chmod +x "$TEST_DIR/bin/date"
    resume_in_own_group
    [[ "$status" -eq 130 ]]
    [[ "$output" == *"Lifecycle summary"* ]]
    [[ "$output" != *"phase_num: unbound variable"* ]]
    cmp .ralph/auto-state "$BATS_TEST_TMPDIR/auto-state"
}

@test "an interrupt before the first phase leaves the earlier auto.json unchanged" {
    command -v setsid >/dev/null || skip "setsid is not on PATH"
    seed_resume_state 4
    mkdir -p .ralph/logs/earlier "$TEST_DIR/bin"
    echo "run=.ralph/logs/earlier" >> .ralph/auto-state
    echo '{"goal": "the goal", "phases": []}' > .ralph/logs/earlier/auto.json
    cp .ralph/logs/earlier/auto.json "$BATS_TEST_TMPDIR/auto.json"
    cat > "$TEST_DIR/bin/jq" <<STUB
#!/usr/bin/env bash
[[ "\$*" != *earlier/auto.json ]] || kill -TERM 0
exec "$(command -v jq)" "\$@"
STUB
    chmod +x "$TEST_DIR/bin/jq"
    resume_in_own_group
    [[ "$status" -eq 130 ]]
    cmp .ralph/logs/earlier/auto.json "$BATS_TEST_TMPDIR/auto.json"
}

@test "a resume keeps the recorded feature_branch over an edited branch file" {
    git branch feat
    seed_branch_resume <<< "- [ ] **open**"
    run_auto --resume --skip-push
    [[ "$status" -eq 1 ]]

    git branch -q -D feat
    echo "feat/edited" > .ralph/feature-branch
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/mock-branch", "model", ["."]]' \
        "${runs[0]}auto.json"
}

@test "auto.json records a name from the branch file as existing" {
    seed_branch_resume <<< "- [ ] **open**"
    echo "feat/recorded" > .ralph/feature-branch
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/recorded", "existing", ["."]]' \
        "${runs[0]}auto.json"
}

@test "auto.json records an empty branched_repos when every repository is on the branch" {
    seed_branch_resume <<< "- [ ] **open**"
    git checkout -q -b feat/mine
    run_auto --resume --skip-push
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/mine", "existing", []]' \
        "${runs[0]}auto.json"
}

@test "auto.json records no cycle branch when the branch file cannot be written" {
    seed_branch_resume <<< "- [ ] **open**"
    mkdir .ralph/feature-branch
    run_auto --resume --skip-push
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    jq -e '.phases[3].state == "failed — exit 1"
        and ([.feature_branch, .branch_source, .branched_repos] == [null, null, null])' "${runs[0]}auto.json"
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
        == "ran,ran,not reached,not reached,not reached,not reached,not reached,not reached" ]]
    jq -e 'has("feature_branch") and has("branch_source") and has("branched_repos")
        and ([.feature_branch, .branch_source, .branched_repos] == [null, null, null])' \
        "$BATS_TEST_TMPDIR/during-plan.json"
}

@test "auto.json records the failed phase and the unreached ones after an abort" {
    git branch -M main
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '[.phases[].state] | join(",")' "${runs[0]}auto.json")" \
        == "ran,ran,ran,ran — feat/mock-branch in 1 repos,ran,ran,ran,failed — exit 1" ]]
}

@test "auto.json records the reason a phase was skipped" {
    create_committing_backend
    MOCK_REVIEW_NOOP=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 0 ]]

    local -a runs=(.ralph/logs/*/)
    [[ "$(jq -r '.phases[6] | "\(.name): \(.state)"' "${runs[0]}auto.json")" == "fix: skipped — no open items" ]]
    [[ "$(jq -r '.phases[7].state' "${runs[0]}auto.json")" == "ran" ]]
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
    jq -e --arg stamp "$stamp" '.phases[3] | .name == "branch" and .exit == 0 and (.ended | test($stamp))' "$json"
    [[ "$(jq -r '.phases[6] | "\(.name) \(.state) \(.exit) \(.started) \(.ended)"' "$json")" \
        == "fix skipped — no open items null null null" ]]
}

@test "auto.json records the exit and end time of a phase that failed" {
    create_committing_backend
    MOCK_RETRO_EXIT=1 PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --skip-push -g "the goal"
    [[ "$status" -eq 1 ]]

    local -a runs=(.ralph/logs/*/)
    local json="${runs[0]}auto.json"
    jq -e '.phases[7] | .state == "failed — exit 1" and .exit == 1 and (.started | type == "string") and (.ended | type == "string")' "$json"
    jq -e '[.phases[:7][].exit] | all(. == 0)' "$json"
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
    jq '.goal = "first goal" | .branch = "first-branch" | .started = "2001-02-03T04:05:06Z"
        | .feature_branch = "feat/first" | .branch_source = "fallback" | .branched_repos = ["./first"]' \
        "$json" > "$BATS_TEST_TMPDIR/first.json"
    cp "$BATS_TEST_TMPDIR/first.json" "$json"

    PATH="$TEST_DIR/bin:$PATH" DEVCONTAINER=true run "$RALPH" auto --resume --skip-push -g "second goal"
    [[ "$status" -eq 0 ]]

    [[ "$(jq -r '.goal, .branch, .started' "$json")" == $'first goal\nfirst-branch\n2001-02-03T04:05:06Z' ]]
    [[ "$(jq -c '.phases[:7]' "$json")" == "$(jq -c '.phases[:7]' "$BATS_TEST_TMPDIR/first.json")" ]]
    jq -e '.phases[7] | .name == "retro" and .state == "ran" and .exit == 0' "$json"
    jq -e '[.feature_branch, .branch_source, .branched_repos] == ["feat/first", "fallback", ["./first"]]' "$json"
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
    [[ "$(jq -r '[.phases[].phase] | join(",")' "$json")" == "1,2,3,4,5,6,7,8" ]]
    [[ "$(jq -r '.phases[0].state' "$json")" == "skipped — resumed at phase 8" ]]
    jq -e '.phases[7] | .state == "ran" and .exit == 0' "$json"
}

@test "auto warns once and runs every phase when it cannot write auto.json" {
    create_committing_backend
    printf '#!/usr/bin/env bash\ncase "$*" in *auto.json.*) exit 1 ;; esac\nexec %q "$@"\n' \
        "$(command -v mktemp)" > "$TEST_DIR/bin/mktemp"
    chmod +x "$TEST_DIR/bin/mktemp"

    run_auto --skip-push
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"8 retro     ran"* ]]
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
