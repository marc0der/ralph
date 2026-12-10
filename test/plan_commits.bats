#!/usr/bin/env bats

load test_helper

# The guard after each plan pass: a pass may create and edit specs, but may not
# commit in any repository, nor delete or move a spec.

# Mock backend that sources $TEST_DIR/script/<n> on iteration n, using the
# CALL_LOG counter idiom from pipeline.bats. Register snippets with
# on_iteration; an iteration with no snippet does nothing.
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

# Register the snippet for iteration $1.
on_iteration() {
    local n="$1"; shift
    printf '%s\n' "$*" > "$TEST_DIR/script/$n"
}

# Count the commits on HEAD in repository $1 (default: the workspace).
commit_count() {
    git -C "${1:-.}" rev-list --count HEAD
}

# Commit specs/existing.md before the plan runs, so a pass can edit, delete or move it.
seed_committed_spec() {
    mkdir -p specs
    echo "# Existing" > specs/existing.md
    git add -- specs/existing.md
    git commit -q -m "docs(specs): add existing"
}

run_plan() {
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" plan -g "the goal" "$@"
}

@test "a pass that commits a spec fails with the commit error" {
    "$RALPH" init
    create_scripted_backend
    on_iteration 1 'mkdir -p specs && echo "# New" > specs/new.md &&
git add -- specs/new.md && git commit -q -m "docs(specs): record decision"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in .; plan may not commit, Ralph commits its spec changes."* ]]
    [[ "$output" != *"This project has its own PROMPT_plan.md"* ]]
    [[ "$(git log -1 --format=%s)" == "docs(specs): record decision" ]]
}

@test "the commit failure names a project-local PROMPT_plan.md" {
    "$RALPH" init
    echo "# Local plan prompt" > PROMPT_plan.md
    create_scripted_backend
    on_iteration 1 'mkdir -p specs && echo "# New" > specs/new.md &&
git add -- specs/new.md && git commit -q -m "docs(specs): record decision"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in .; plan may not commit, Ralph commits its spec changes."* ]]
    [[ "$output" == *"This project has its own PROMPT_plan.md; remove its commit step, or delete it and run 'ralph init --prompts'."* ]]
}

@test "a pass that commits README.md fails with the commit error and pushes nothing" {
    "$RALPH" init
    add_bare_origin
    create_scripted_backend
    on_iteration 1 'echo "x" > README.md && git add -- README.md && git commit -q -m "docs: readme"'

    run_plan
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in .; plan may not commit, Ralph commits its spec changes."* ]]
    [ -z "$(git ls-remote origin)" ]
}

@test "a pass that commits in a nested repository fails with the commit error" {
    "$RALPH" init
    init_repo source/svc
    git -c advice.addEmbeddedRepo=false add -- source/svc
    git commit -q -m "chore: add source/svc"
    create_scripted_backend
    on_iteration 1 'mkdir -p source/svc/specs && echo "# Svc" > source/svc/specs/x.md &&
git -C source/svc add -- specs/x.md && git -C source/svc commit -q -m "docs(specs): add svc spec"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in ./source/svc; plan may not commit, Ralph commits its spec changes."* ]]
}

@test "a pass that removes a nested repository fails with the commit error" {
    "$RALPH" init
    init_repo source/svc
    git -c advice.addEmbeddedRepo=false add -- source/svc
    git commit -q -m "chore: add source/svc"
    create_scripted_backend
    on_iteration 1 'rm -rf -- source/svc'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in ./source/svc; plan may not commit, Ralph commits its spec changes."* ]]
}

@test "a pass that makes the first commit in a nested repository fails" {
    "$RALPH" init
    mkdir -p source/empty
    git -C source/empty init --quiet
    git -C source/empty config user.email "nested@test.com"
    git -C source/empty config user.name "Nested"
    echo "source/" >> .gitignore
    git add -- .gitignore
    git commit -q -m "chore: ignore source"
    create_scripted_backend
    on_iteration 1 'mkdir -p source/empty/specs && echo "# Spec" > source/empty/specs/x.md &&
git -C source/empty add -- specs/x.md && git -C source/empty commit -q -m "docs(specs): add spec"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in ./source/empty; plan may not commit, Ralph commits its spec changes."* ]]
}

@test "a pass that deletes a spec fails with the deletion error" {
    "$RALPH" init
    seed_committed_spec
    create_scripted_backend
    on_iteration 1 'rm -- specs/existing.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that stages a spec deletion fails with the deletion error" {
    "$RALPH" init
    seed_committed_spec
    create_scripted_backend
    on_iteration 1 'git rm -q -- specs/existing.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that renames a spec fails with the deletion error" {
    "$RALPH" init
    seed_committed_spec
    create_scripted_backend
    on_iteration 1 'git mv -- specs/existing.md specs/moved.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that deletes a nested spec fails with the deletion error" {
    "$RALPH" init
    init_repo source/svc
    mkdir -p source/svc/specs
    echo "# Svc" > source/svc/specs/x.md
    git -C source/svc add -- specs/x.md
    git -C source/svc commit -q -m "docs(specs): add svc spec"
    echo "source/" >> .gitignore
    git add -- .gitignore
    git commit -q -m "chore: ignore source"
    create_scripted_backend
    on_iteration 1 'rm -- source/svc/specs/x.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/x.md in ./source/svc; plan may not delete or move a spec."* ]]
}

@test "plan passes over a spec deletion that exists before the run" {
    "$RALPH" init
    seed_committed_spec
    rm -- specs/existing.md
    create_scripted_backend

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
}

@test "a pass that deletes a second spec fails over an earlier deletion" {
    "$RALPH" init
    seed_committed_spec
    echo "# Second" > specs/second.md
    git add -- specs/second.md
    git commit -q -m "docs(specs): add second"
    rm -- specs/existing.md
    create_scripted_backend
    on_iteration 1 'rm -- specs/second.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/second.md in .; plan may not delete or move a spec."* ]]
    [[ "$output" != *"deleted specs/existing.md"* ]]
}

@test "an earlier deletion does not excuse the same path in another repository" {
    "$RALPH" init
    seed_committed_spec
    nested_repo source/svc
    mkdir -p source/svc/specs
    echo "# Svc" > source/svc/specs/existing.md
    git -C source/svc add -- specs/existing.md
    git -C source/svc commit -q -m "docs(specs): add svc spec"
    rm -- specs/existing.md
    create_scripted_backend
    on_iteration 1 'rm -- source/svc/specs/existing.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in ./source/svc; plan may not delete or move a spec."* ]]
}

@test "a failed backend over an earlier spec deletion does not fail the guard" {
    "$RALPH" init
    seed_committed_spec
    rm -- specs/existing.md
    create_scripted_backend
    on_iteration 1 'exit 3'

    run_plan --skip-push
    [ "$status" -ne 0 ]
    [ -e "$TEST_DIR/call_count" ]
    [[ "$output" != *"Error: plan pass"* ]]
}

# Leave specs/draft.md untracked, as an earlier plan run does.
seed_untracked_spec() {
    mkdir -p specs
    echo "# Draft" > specs/draft.md
}

# Leave specs/draft.md staged and uncommitted.
seed_staged_spec() {
    seed_untracked_spec
    git add -- specs/draft.md
}

@test "a pass that moves a staged new spec fails with the deletion error" {
    "$RALPH" init
    seed_staged_spec
    create_scripted_backend
    on_iteration 1 'git mv -- specs/draft.md specs/moved.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/draft.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that removes a staged new spec fails with the deletion error" {
    "$RALPH" init
    seed_staged_spec
    create_scripted_backend
    on_iteration 1 'git rm -q -f -- specs/draft.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/draft.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that deletes an untracked spec fails with the deletion error" {
    "$RALPH" init
    seed_untracked_spec
    create_scripted_backend
    # The plan edit would start a second pass, which no longer sees the draft.
    on_iteration 1 'rm -- specs/draft.md && echo "note" >> IMPLEMENTATION_PLAN.md'

    run_plan --skip-push -n 2
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/draft.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that deletes an untracked dangling spec link fails with the deletion error" {
    "$RALPH" init
    mkdir -p specs
    ln -s missing.md specs/link.md
    create_scripted_backend
    on_iteration 1 'rm -- specs/link.md && echo "note" >> IMPLEMENTATION_PLAN.md'

    run_plan --skip-push -n 2
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/link.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that deletes an untracked non-ASCII spec fails with the deletion error" {
    "$RALPH" init
    mkdir -p specs
    echo "# Café" > specs/café.md
    create_scripted_backend
    on_iteration 1 'rm -- specs/café.md && echo "note" >> IMPLEMENTATION_PLAN.md'

    run_plan --skip-push -n 2
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/café.md in .; plan may not delete or move a spec."* ]]
}

@test "a pass that edits an untracked spec passes" {
    "$RALPH" init
    seed_untracked_spec
    create_scripted_backend
    on_iteration 1 'echo "# Edit" >> specs/draft.md'

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
    grep -qxF "# Edit" specs/draft.md
}

@test "a pass that deletes a nested untracked spec fails in a path with a space" {
    "$RALPH" init
    nested_repo "source/my svc"
    mkdir -p "source/my svc/specs"
    echo "# Svc" > "source/my svc/specs/draft.md"
    create_scripted_backend
    on_iteration 1 'rm -- "source/my svc/specs/draft.md"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/draft.md in ./source/my svc; plan may not delete or move a spec."* ]]
}

@test "a pass that deletes a nested committed spec fails in a path with a space" {
    "$RALPH" init
    nested_repo "source/my svc"
    mkdir -p "source/my svc/specs"
    echo "# Svc" > "source/my svc/specs/existing.md"
    git -C "source/my svc" add -- specs/existing.md
    git -C "source/my svc" commit -q -m "docs(specs): add svc spec"
    create_scripted_backend
    on_iteration 1 'rm -- "source/my svc/specs/existing.md"'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in ./source/my svc; plan may not delete or move a spec."* ]]
}

@test "an earlier staged removal does not excuse deleting the untracked copy" {
    "$RALPH" init
    seed_committed_spec
    git rm -q --cached -- specs/existing.md
    create_scripted_backend
    on_iteration 1 'rm -- specs/existing.md'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/existing.md in .; plan may not delete or move a spec."* ]]
}

@test "plan passes over an untracked spec with a non-ASCII name" {
    "$RALPH" init
    mkdir -p specs
    echo "# Draft" > specs/café.md
    create_scripted_backend

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
}

@test "plan passes over an untracked spec that is a dangling link" {
    "$RALPH" init
    mkdir -p specs
    ln -s missing.md specs/link.md
    create_scripted_backend

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
}

@test "a backend that fails after deleting an untracked spec fails the guard" {
    "$RALPH" init
    seed_untracked_spec
    create_scripted_backend
    on_iteration 1 'rm -- specs/draft.md && exit 3'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 deleted specs/draft.md in .; plan may not delete or move a spec."* ]]
}

@test "plan runs beside a nested repository that git cannot read" {
    "$RALPH" init
    mkdir -p vendor/broken
    echo "gitdir: /nonexistent" > vendor/broken/.git
    create_scripted_backend

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" == *"Completed 1 iteration"* ]]
}

@test "a pass that creates and edits specs leaves them uncommitted" {
    "$RALPH" init
    seed_committed_spec
    local before
    before=$(commit_count)
    create_scripted_backend
    on_iteration 1 'echo "edit" >> specs/existing.md && echo "# New" > specs/new.md'

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
    [ "$(commit_count)" -eq "$before" ]
    [ "$(git status --porcelain -- specs)" == "$(printf ' M specs/existing.md\n?? specs/new.md')" ]
}

@test "a pass that commits nothing passes" {
    "$RALPH" init
    create_scripted_backend

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" != *"Error: plan pass"* ]]
    [[ "$output" == *"Completed 1 iteration"* ]]
}

@test "a run that changes no spec makes no commit" {
    "$RALPH" init
    local before
    before=$(commit_count)
    create_scripted_backend
    on_iteration 1 'echo "x" > notes.txt'

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [ "$(commit_count)" -eq "$before" ]
}

@test "a pass that edits a nested submodule spec moves no HEAD" {
    "$RALPH" init
    init_repo source/svc
    git -c advice.addEmbeddedRepo=false add -- source/svc
    git commit -q -m "chore: add source/svc"
    local head nested_head
    head=$(git rev-parse HEAD)
    nested_head=$(git -C source/svc rev-parse HEAD)
    create_scripted_backend
    on_iteration 1 'mkdir -p source/svc/specs && echo "# Svc" > source/svc/specs/x.md'

    run_plan --skip-push
    [ "$status" -eq 0 ]
    [ "$(git rev-parse HEAD)" == "$head" ]
    [ "$(git -C source/svc rev-parse HEAD)" == "$nested_head" ]
    [ "$(git -C source/svc status --porcelain --untracked-files=all -- specs)" == "?? specs/x.md" ]
}

@test "a run with an origin leaves its spec change uncommitted and pushes nothing" {
    "$RALPH" init
    add_bare_origin
    local before
    before=$(commit_count)
    create_scripted_backend
    on_iteration 1 'mkdir -p specs && echo "# New" > specs/new.md'

    run_plan
    [ "$status" -eq 0 ]
    [ "$(commit_count)" -eq "$before" ]
    [ -n "$(git status --porcelain -- specs)" ]
    [[ "$output" != *"No upstream branch found"* ]]
    [ -z "$(git ls-remote origin)" ]
}

@test "a backend that fails after editing a spec leaves it uncommitted" {
    "$RALPH" init
    local before
    before=$(commit_count)
    create_scripted_backend
    on_iteration 1 'mkdir -p specs && echo "# New" > specs/new.md && exit 1'

    run_plan --skip-push
    [ "$status" -ne 0 ]
    [ "$(commit_count)" -eq "$before" ]
    [ -n "$(git status --porcelain -- specs)" ]
}

@test "a backend that fails after committing commits nothing of its own" {
    "$RALPH" init
    create_scripted_backend
    on_iteration 1 'mkdir -p specs && echo "# New" > specs/new.md &&
git add -- specs/new.md && git commit -q -m "docs(specs): planner commit" &&
echo "# Edit" >> specs/new.md && exit 1'

    run_plan --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: plan pass 1 committed in .; plan may not commit, Ralph commits its spec changes."* ]]
    [[ "$(git log -1 --format=%s)" == "docs(specs): planner commit" ]]
    [ -n "$(git status --porcelain -- specs)" ]
}

# Run a plan whose first pass runs snippet $1, and send SIGTERM while that pass
# is in flight. Leaves the exit code in status_code and the output in $TEST_DIR/out.
interrupt_plan() {
    local pid waited=0
    create_scripted_backend
    on_iteration 1 "$1 && touch '$TEST_DIR/edited' && sleep 1"

    PATH="$TEST_DIR/bin:$PATH" "$RALPH" plan -g "the goal" --skip-push > "$TEST_DIR/out" 2>&1 &
    pid=$!
    while [[ ! -f "$TEST_DIR/edited" ]] && (( waited < 100 )); do
        sleep 0.1
        waited=$((waited + 1))
    done
    kill -TERM "$pid"
    status_code=0
    wait "$pid" || status_code=$?
}

@test "a plan run interrupted after editing a spec leaves it uncommitted" {
    "$RALPH" init
    local before status_code
    before=$(commit_count)

    interrupt_plan "mkdir -p specs && echo '# New' > specs/new.md"

    [ "$status_code" -eq 130 ]
    grep -q "Interrupted at iteration 1" "$TEST_DIR/out"
    [ "$(commit_count)" -eq "$before" ]
    [ -n "$(git status --porcelain -- specs)" ]
}

@test "a plan run interrupted after deleting a spec still fails the guard" {
    "$RALPH" init
    seed_committed_spec
    local status_code

    interrupt_plan "rm -- specs/existing.md"

    [ "$status_code" -eq 1 ]
    grep -qF "Error: plan pass 1 deleted specs/existing.md in .; plan may not delete or move a spec." "$TEST_DIR/out"
}

@test "the plan prompt says Ralph commits spec changes before the first build pass" {
    grep -qF "Ralph commits your spec changes before the first build pass." "$BATS_TEST_DIRNAME/../prompts/plan.md"
}

run_build() {
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push "$@"
}

# Initialise a workspace that build will run in, with a backend that changes nothing.
seed_build() {
    "$RALPH" init
    seed_open_item
    create_scripted_backend
}

dirty_spec() {
    mkdir -p "${1:-.}/specs"
    echo "# Spec" > "${1:-.}/specs/new.md"
}

@test "build commits dirty specs/ before it writes the cycle base" {
    seed_build
    dirty_spec
    local before
    before=$(commit_count)

    run_build
    [ "$status" -eq 0 ]
    [ "$(commit_count)" -eq $((before + 1)) ]
    [[ "$(git log -1 --format=%s)" == "docs(specs): record plan decisions" ]]
    [[ "$(git log -1 --format=%b)" == "- A specs/new.md" ]]
    [ "$(cat .ralph/cycle-base)" == ". $(git rev-parse HEAD)" ]
}

@test "build lists two spec changes and counts the rest" {
    seed_build
    mkdir -p specs
    touch specs/a.md specs/b.md specs/c.md specs/d.md specs/e.md

    run_build
    [ "$status" -eq 0 ]
    [ "$(git log -1 --format=%b)" == "$(printf -- '- A specs/a.md\n- A specs/b.md\n- and 3 more')" ]
}

@test "build commits a nested submodule spec and bumps its gitlink" {
    seed_build
    init_repo source/svc
    git -c advice.addEmbeddedRepo=false add -- source/svc
    git commit -q -m "chore: add source/svc"
    dirty_spec source/svc

    run_build
    [ "$status" -eq 0 ]
    [[ "$(git -C source/svc log -1 --format=%s)" == "docs(specs): record plan decisions" ]]
    [[ "$(git log -1 --format=%s)" == "chore: bump source/svc to $(git -C source/svc rev-parse --short HEAD)" ]]
    [ -z "$(git status --porcelain -- source/svc)" ]
    grep -qxF "./source/svc $(git -C source/svc rev-parse HEAD)" .ralph/cycle-base
}

@test "build commits a spec in an ignored nested clone without a bump" {
    seed_build
    nested_repo source/svc
    git add -- .gitignore
    git commit -q -m "chore: ignore source"
    dirty_spec source/svc
    local before
    before=$(commit_count)

    run_build
    [ "$status" -eq 0 ]
    [[ "$(git -C source/svc log -1 --format=%s)" == "docs(specs): record plan decisions" ]]
    [ "$(commit_count)" -eq "$before" ]
}

@test "build commits a dirty spec in a nested repository named 'my repo'" {
    seed_build
    nested_repo "my repo"
    dirty_spec "my repo"

    run_build
    [ "$status" -eq 0 ]
    [[ "$(git -C "my repo" log -1 --format=%s)" == "docs(specs): record plan decisions" ]]
    [ -z "$(git -C "my repo" status --porcelain)" ]
}

@test "build with a clean specs/ commits nothing" {
    seed_build
    seed_committed_spec
    local before
    before=$(commit_count)

    run_build
    [ "$status" -eq 0 ]
    [ "$(commit_count)" -eq "$before" ]

    run_build --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" != *"Would commit specs/"* ]]
}

@test "build leaves a staged file outside specs/ staged" {
    seed_build
    echo "readme" > README.md
    git add -- README.md
    dirty_spec

    run_build
    [ "$status" -eq 0 ]
    [ "$(git show --name-only --format= HEAD)" == "specs/new.md" ]
    [ "$(git status --porcelain -- README.md)" == "A  README.md" ]
}

@test "build commits nothing for a spec edit that is staged and then reverted" {
    seed_build
    seed_committed_spec
    echo "edit" >> specs/existing.md
    git add -- specs/existing.md
    echo "# Existing" > specs/existing.md
    local before
    before=$(commit_count)

    run_build
    [ "$status" -eq 0 ]
    [ "$(commit_count)" -eq "$before" ]
}

@test "build commits a staged removal of the only spec" {
    seed_build
    seed_committed_spec
    git rm -q -- specs/existing.md

    run_build
    [ "$status" -eq 0 ]
    [[ "$(git log -1 --format=%b)" == "- D specs/existing.md" ]]
}

@test "build commits an unstaged removal of the only spec" {
    seed_build
    seed_committed_spec
    rm -- specs/existing.md

    run_build
    [ "$status" -eq 0 ]
    [[ "$(git log -1 --format=%b)" == "- D specs/existing.md" ]]
}

@test "a failing spec commit stops build with exit 1" {
    seed_build
    printf '#!/bin/sh\necho "hook says no" >&2\nexit 1\n' > .git/hooks/pre-commit
    chmod +x .git/hooks/pre-commit
    dirty_spec

    run_build
    [ "$status" -eq 1 ]
    [[ "$output" == *"hook says no"* ]]
    [ ! -e .ralph/cycle-base ]
    [ ! -e "$TEST_DIR/call_count" ]
}

@test "fix commits dirty specs/" {
    seed_build
    dirty_spec

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" fix -n 1 --skip-push
    [ "$status" -eq 0 ]
    [[ "$(git log -1 --format=%s)" == "docs(specs): record plan decisions" ]]
}

@test "build --dry-run prints the would-commit line and commits nothing" {
    seed_build
    dirty_spec
    local before
    before=$(commit_count)

    run_build --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] Would commit specs/ in ."* ]]
    [ "$(commit_count)" -eq "$before" ]
}
