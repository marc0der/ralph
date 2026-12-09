#!/usr/bin/env bats

load test_helper

commit_spec() {
    mkdir -p specs
    echo "# Spec" > specs/a.md
    git add -- specs/a.md
    git commit --quiet -m "docs(specs): add a"
}

# Run plan and assert it fails on the dirty specs/ of $1 without touching the tree.
assert_plan_refuses_dirty_specs() {
    local repo=$1
    shift
    local before
    before=$(git status --porcelain --untracked-files=all)
    run "$RALPH" plan "$@" -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: specs/ has uncommitted changes in $repo."* ]]
    [[ "$output" == *"Commit or stash them before running 'ralph plan'; plan commits its own spec changes."* ]]
    [[ "$(git status --porcelain --untracked-files=all)" == "$before" ]]
}

# Run plan and assert it fails on the detached HEAD of $1 without touching the tree.
assert_plan_refuses_detached_head() {
    local repo=$1
    shift
    local before
    before=$(git status --porcelain --untracked-files=all)
    run "$RALPH" plan "$@" -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: $repo is on a detached HEAD."* ]]
    [[ "$output" == *"Check out a branch before running 'ralph plan'; plan commits its spec changes there."* ]]
    [[ "$(git status --porcelain --untracked-files=all)" == "$before" ]]
}

# Run command $1 and assert it fails on the detached, dirty repository $2 without touching the tree.
assert_refuses_detached_dirty_specs() {
    local command=$1 repo=$2
    shift 2
    local before
    before=$(git status --porcelain --untracked-files=all)
    run "$RALPH" "$command" "$@"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"Error: $repo is on a detached HEAD."* ]]
    [[ "$output" == *"Check out a branch before running 'ralph $command'; build commits the plan's spec changes there."* ]]
    [[ ! -e .ralph/cycle-base ]]
    [[ "$(git status --porcelain --untracked-files=all)" == "$before" ]]
}

# Create a committed nested repository at source/svc, ignored by the workspace.
create_nested_repo() {
    echo "source/" > .gitignore
    git add -- .gitignore
    git commit --quiet -m "chore: ignore source"
    mkdir -p source/svc
    git -C source/svc init --quiet
    git -C source/svc -c user.email=t@t -c user.name=T commit --allow-empty --quiet -m "initial"
}

@test "build rejects non-integer iterations" {
    run "$RALPH" build -n abc
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"iterations must be a positive integer"* ]]
}

@test "build rejects zero iterations" {
    run "$RALPH" build -n 0
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"iterations must be a positive integer"* ]]
}

@test "build rejects negative iterations" {
    run "$RALPH" build -n -1
    [[ "$status" -ne 0 ]]
}

@test "plan rejects non-integer iterations" {
    run "$RALPH" plan -n foo -g "the goal"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"iterations must be a positive integer"* ]]
}

@test "build fails when claude is not in PATH" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    # Keep system paths but remove any directory containing claude
    local filtered_path
    filtered_path=$(echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/claude" ]] || printf "%s:" "$dir"
    done)
    PATH="${filtered_path%:}" run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'claude' CLI not found"* ]]
}

@test "build -b codex fails when codex is not in PATH" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    # Codex is almost certainly not installed, so just verify the error names the right binary
    local filtered_path
    filtered_path=$(echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/codex" ]] || printf "%s:" "$dir"
    done)
    PATH="${filtered_path%:}" run "$RALPH" build -b codex
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'codex' CLI not found"* ]]
}

@test "build -b copilot fails when copilot is not in PATH" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    # Copilot is almost certainly not installed, so just verify the error names the right binary
    local filtered_path
    filtered_path=$(echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/copilot" ]] || printf "%s:" "$dir"
    done)
    PATH="${filtered_path%:}" run "$RALPH" build -b copilot
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'copilot' CLI not found"* ]]
}

@test "build -b pi fails when pi is not in PATH" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    # Pi is preinstalled in the devcontainer image, so we must strip it; on a clean
    # host this is a no-op but still asserts the error names the right binary.
    local filtered_path
    filtered_path=$(echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/pi" ]] || printf "%s:" "$dir"
    done)
    PATH="${filtered_path%:}" run "$RALPH" build -b pi
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'pi' CLI not found"* ]]
}

@test "build fails outside a git repo" {
    command -v claude >/dev/null 2>&1 || skip "claude CLI not installed"
    cd "$BATS_TEST_TMPDIR" || return 1
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"not inside a git repository"* ]]
}

@test "build fails without init artifacts" {
    run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"missing workspace artifacts required for 'build'"* ]]
    [[ "$output" == *"IMPLEMENTATION_PLAN.md"* ]]
    [[ "$output" == *"PROGRESS.md"* ]]
    [[ "$output" == *"Run 'ralph init'"* ]]
}

@test "build fails when only IMPLEMENTATION_PLAN.md is present" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"missing workspace artifacts required for 'build'"* ]]
    [[ "$output" == *"PROGRESS.md"* ]]
    [[ "$output" == *"Run 'ralph init'"* ]]
}

@test "plan fails without IMPLEMENTATION_PLAN.md" {
    run "$RALPH" plan -g "the goal"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"missing workspace artifacts required for 'plan'"* ]]
    [[ "$output" == *"IMPLEMENTATION_PLAN.md"* ]]
    [[ "$output" == *"Run 'ralph init'"* ]]
}

@test "plan fails without a goal" {
    # plan derives its work from the goal, so an absent one is a hard stop,
    # not a default: a bare 'ralph plan' plans against whatever specs/ it
    # resolves, which in a meta repository is the wrong node's.
    "$RALPH" init
    run "$RALPH" plan
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'plan' requires a goal"* ]]
    [[ "$output" == *"-g <specification or directory>"* ]]
}

@test "plan --dry-run fails without a goal" {
    # --dry-run prints the prompt it would send; with no goal there is no
    # prompt worth printing, so the stop runs before the preview.
    "$RALPH" init
    run "$RALPH" plan --dry-run
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'plan' requires a goal"* ]]
}

@test "plan -n 1 fails without a goal" {
    # '-n' picks the iteration count, it does not grant permission to run
    # against no goal.
    "$RALPH" init
    run "$RALPH" plan -n 1
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'plan' requires a goal"* ]]
}

@test "plan fails on a cycle built but not archived" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" plan -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *".ralph/cycle-base is left from a cycle that was built but not archived."* ]]
    [[ "$output" == *"Run 'ralph archive' (or 'ralph clean'), then 'ralph init', before running 'ralph plan'."* ]]
}

@test "plan --dry-run fails on a cycle built but not archived" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"built but not archived"* ]]
    [[ "$output" != *"[dry-run]"* ]]
}

@test "plan -n 1 fails on a cycle built but not archived" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" plan -n 1 -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"built but not archived"* ]]
}

@test "plan without claude in PATH fails on a cycle built but not archived" {
    # The stale cycle stop runs before resolve_backend, so a missing CLI cannot mask it.
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    cp IMPLEMENTATION_PLAN.md "$TEST_DIR/plan.before"
    local filtered_path
    filtered_path=$(echo "$PATH" | tr ':' '\n' | while read -r dir; do
        [[ -x "$dir/claude" ]] || printf "%s:" "$dir"
    done)
    PATH="${filtered_path%:}" run "$RALPH" plan -g "the goal"
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"built but not archived"* ]]
    [[ "$output" != *"'claude' CLI not found"* ]]
    cmp IMPLEMENTATION_PLAN.md "$TEST_DIR/plan.before"
}

@test "plan without a goal reports the goal over a stale cycle" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    run "$RALPH" plan
    [[ "$status" -eq 1 ]]
    [[ "$output" == *"'plan' requires a goal"* ]]
    [[ "$output" != *"built but not archived"* ]]
}

@test "plan runs over a base that is not stale when an item is open" {
    "$RALPH" init
    seed_open_item
    seed_cycle_base
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan runs over a base that is not stale when an item is superseded" {
    "$RALPH" init
    seed_shipped_item
    echo "- [~] **Superseded task**" >> IMPLEMENTATION_PLAN.md
    seed_cycle_base
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan runs over a shipped plan with no stale base" {
    "$RALPH" init
    seed_shipped_item
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan runs after archive and init end a stale cycle" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    "$RALPH" archive
    "$RALPH" init
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan runs after clean and init end a stale cycle" {
    "$RALPH" init
    seed_shipped_item
    seed_cycle_base
    "$RALPH" clean
    "$RALPH" init
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan fails on an unstaged edit under specs/" {
    "$RALPH" init
    commit_spec
    echo "edit" >> specs/a.md
    assert_plan_refuses_dirty_specs .
}

@test "plan fails on a staged edit under specs/" {
    "$RALPH" init
    commit_spec
    echo "edit" >> specs/a.md
    git add -- specs/a.md
    assert_plan_refuses_dirty_specs .
}

@test "plan fails on an untracked spec" {
    "$RALPH" init
    mkdir -p specs
    echo "# Draft" > specs/x.md
    assert_plan_refuses_dirty_specs .
}

@test "plan fails on an untracked spec in a nested specs/ directory" {
    "$RALPH" init
    mkdir -p specs/features
    echo "# Draft" > specs/features/x.md
    assert_plan_refuses_dirty_specs .
}

@test "plan fails on an untracked spec in a nested repository" {
    "$RALPH" init
    create_nested_repo
    mkdir -p source/svc/specs
    echo "# Draft" > source/svc/specs/x.md
    local nested_before
    nested_before=$(git -C source/svc status --porcelain --untracked-files=all)
    assert_plan_refuses_dirty_specs ./source/svc
    [[ "$(git -C source/svc status --porcelain --untracked-files=all)" == "$nested_before" ]]
}

@test "plan --dry-run fails on an untracked spec" {
    "$RALPH" init
    mkdir -p specs
    echo "# Draft" > specs/x.md
    assert_plan_refuses_dirty_specs . --dry-run
    [[ "$output" != *"[dry-run]"* ]]
}

@test "plan -n 1 fails on an untracked spec" {
    "$RALPH" init
    mkdir -p specs
    echo "# Draft" > specs/x.md
    assert_plan_refuses_dirty_specs . -n 1
}

@test "plan runs over a dirty README.md when specs/ is clean" {
    "$RALPH" init
    commit_spec
    echo "readme" > README.md
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"specs/ has uncommitted changes"* ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan fails when the workspace with specs/ is on a detached HEAD" {
    "$RALPH" init
    commit_spec
    git checkout --quiet --detach
    assert_plan_refuses_detached_head .
}

@test "plan fails when a nested repository with specs/ is on a detached HEAD" {
    "$RALPH" init
    create_nested_repo
    mkdir -p source/svc/specs
    echo "# Spec" > source/svc/specs/a.md
    git -C source/svc add -- specs/a.md
    git -C source/svc -c user.email=t@t -c user.name=T commit --quiet -m "docs(specs): add a"
    git -C source/svc checkout --quiet --detach
    assert_plan_refuses_detached_head ./source/svc
}

@test "plan runs when a nested repository without specs/ is on a detached HEAD" {
    "$RALPH" init
    commit_spec
    create_nested_repo
    git -C source/svc checkout --quiet --detach
    run "$RALPH" plan --dry-run -g "the goal"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"is on a detached HEAD"* ]]
    [[ "$output" == *"[dry-run] Would run"* ]]
}

@test "plan --dry-run fails when the workspace is on a detached HEAD" {
    "$RALPH" init
    commit_spec
    git checkout --quiet --detach
    assert_plan_refuses_detached_head . --dry-run
    [[ "$output" != *"[dry-run]"* ]]
}

@test "plan -n 1 fails when the workspace is on a detached HEAD" {
    "$RALPH" init
    commit_spec
    git checkout --quiet --detach
    assert_plan_refuses_detached_head . -n 1
}

@test "build fails on a dirty specs/ on a detached HEAD" {
    "$RALPH" init
    seed_open_item
    commit_spec
    git checkout --quiet --detach
    echo "draft" > specs/new.md
    assert_refuses_detached_dirty_specs build .
}

@test "fix fails on a dirty specs/ on a detached HEAD" {
    "$RALPH" init
    seed_open_item
    commit_spec
    git checkout --quiet --detach
    echo "draft" > specs/new.md
    assert_refuses_detached_dirty_specs fix .
}

@test "build --dry-run fails on a dirty specs/ on a detached HEAD" {
    "$RALPH" init
    seed_open_item
    commit_spec
    git checkout --quiet --detach
    echo "draft" > specs/new.md
    assert_refuses_detached_dirty_specs build . --dry-run
    [[ "$output" != *"[dry-run]"* ]]
}

@test "build names a detached nested repository behind an attached dirty one" {
    "$RALPH" init
    seed_open_item
    create_nested_repo
    git -C source/svc checkout --quiet --detach
    mkdir -p specs source/svc/specs
    echo "draft" > specs/new.md
    echo "draft" > source/svc/specs/new.md
    assert_refuses_detached_dirty_specs build ./source/svc
}

@test "build and fix run on a detached HEAD with a clean specs/" {
    "$RALPH" init
    seed_open_item
    commit_spec
    git checkout --quiet --detach
    local command
    for command in build fix; do
        run "$RALPH" "$command" --dry-run
        [[ "$status" -eq 0 ]]
        [[ "$output" != *"is on a detached HEAD"* ]]
        [[ "$output" == *"[dry-run] Would run"* ]]
    done
}

@test "build rejects a goal" {
    # build reads its work from IMPLEMENTATION_PLAN.md, so a goal cannot
    # change what it does. Accepting one silently would let the operator
    # believe the run was steered by it.
    "$RALPH" init
    run "$RALPH" build -g "the goal"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'build' does not accept -g/--goal"* ]]
    [[ "$output" == *"IMPLEMENTATION_PLAN.md"* ]]
}

@test "review rejects a goal" {
    "$RALPH" init
    run "$RALPH" review -g "the goal"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'review' does not accept -g/--goal"* ]]
    [[ "$output" == *"IMPLEMENTATION_PLAN.md"* ]]
}

@test "build rejects --goal before any other precondition" {
    # The refusal sits in the option loop, so it fires on an uninitialised
    # workspace too: the flag is wrong whatever the workspace holds.
    run "$RALPH" build --goal "the goal"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"'build' does not accept -g/--goal"* ]]
}

@test "build fails with no incomplete items" {
    echo "- [x] **Completed task**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"no incomplete items"* ]]
}

@test "build -n 5 fails with no incomplete items" {
    # The hard stop is not part of the iteration heuristic: '-n' picks the
    # iteration count, it does not grant permission to run against no work.
    echo "- [x] **Completed task**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    run "$RALPH" build -n 5 --dry-run
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"no incomplete items"* ]]
}

@test "build ignores the Entry Format template entry" {
    # The scaffolded plan carries an example entry at column zero. Counting it
    # would send the build loop off to implement the template itself.
    "$RALPH" init
    run "$RALPH" build
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"no incomplete items"* ]]
}

@test "build counts only items below the Items heading" {
    "$RALPH" init
    printf -- '- [ ] **Real task**\n' >> IMPLEMENTATION_PLAN.md
    run "$RALPH" build --dry-run
    [[ "$status" -eq 0 ]]
    # 1 real item + 20% headroom = 2, not 4 (which would include the example).
    [[ "$(card_row iterations "$output" build)" == "iterations: auto(2) "* ]]
}

@test "build tolerates trailing whitespace on the Items heading" {
    # A stray space must not send counting back to the whole-file fallback,
    # which would re-count the Entry Format exemplar.
    "$RALPH" init
    sed -i.bak 's/^## Items$/## Items /' IMPLEMENTATION_PLAN.md && rm -f IMPLEMENTATION_PLAN.md.bak
    printf -- '- [ ] **Real task**\n' >> IMPLEMENTATION_PLAN.md
    run "$RALPH" build --dry-run
    [[ "$status" -eq 0 ]]
    [[ "$(card_row iterations "$output" build)" == "iterations: auto(2) "* ]]
}

@test "build -n overrides calculated iterations" {
    echo "- [ ] **Task one**" > IMPLEMENTATION_PLAN.md
    touch PROGRESS.md
    run "$RALPH" build -n 10 --dry-run
    [[ "$status" -eq 0 ]]
    [[ "$(card_row iterations "$output" build)" == "iterations: 10 "* ]]
}

@test "build calculates iterations from plan with headroom" {
    # 5 items * 1.2 = 6 iterations
    for i in 1 2 3 4 5; do
        echo "- [ ] **Task $i**" >> IMPLEMENTATION_PLAN.md
    done
    touch PROGRESS.md
    run "$RALPH" build --dry-run
    [[ "$status" -eq 0 ]]
    [[ "$(card_row iterations "$output" build)" == "iterations: auto(6) "* ]]
}
