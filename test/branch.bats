#!/usr/bin/env bats

load test_helper

# The git helpers of the branch phase (specs/031-branch-phase.md §3 Terms).

# Point $1's origin/HEAD at branch $2, with an origin that is never contacted.
seed_origin_head() {
    git -C "$1" remote add origin "$TEST_DIR/absent.git"
    git -C "$1" symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/$2"
}

# Write a plan whose '## Items' section is stdin.
write_plan() {
    { printf '# Implementation Plan\n\n## Items\n\n'; cat; } > IMPLEMENTATION_PLAN.md
}

@test "default_branch prints the origin/HEAD target ahead of a local main" {
    git branch -M main
    seed_origin_head . release/next

    run ralph_fn default_branch .

    [ "$status" -eq 0 ]
    [ "$output" = "release/next" ]
}

@test "default_branch prefers a local main to a local master" {
    git branch -M master
    git branch main

    run ralph_fn default_branch .

    [ "$status" -eq 0 ]
    [ "$output" = "main" ]
}

@test "default_branch reads the given repository and falls back to master" {
    git branch -M main
    init_repo source/a
    git -C source/a branch -M master

    run ralph_fn default_branch source/a

    [ "$status" -eq 0 ]
    [ "$output" = "master" ]
}

@test "default_branch fails without origin/HEAD, main or master" {
    git branch -M trunk

    run ralph_fn default_branch .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "repo_branch prints the branch of the given repository" {
    init_repo source/a
    git -C source/a checkout --quiet -b feat/x

    run ralph_fn repo_branch source/a

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x" ]
}

@test "repo_branch prints the bare name when a tag shares it" {
    git branch -M main
    git update-ref refs/tags/main HEAD

    run ralph_fn repo_branch .

    [ "$output" = "main" ]
}

@test "repo_branch prints HEAD for a detached repository" {
    git checkout --quiet --detach

    run ralph_fn repo_branch .

    [ "$status" -eq 0 ]
    [ "$output" = "HEAD" ]
}

@test "on_feature_branch succeeds on a branch that is not the default" {
    git branch -M main
    git checkout --quiet -b feat/x

    run ralph_fn on_feature_branch .

    [ "$status" -eq 0 ]
}

@test "on_feature_branch succeeds in a repository without a default branch" {
    git branch -M trunk

    run ralph_fn on_feature_branch .

    [ "$status" -eq 0 ]
}

@test "on_feature_branch fails on the default branch" {
    git branch -M main

    run ralph_fn on_feature_branch .

    [ "$status" -eq 1 ]
}

@test "on_feature_branch fails on a detached HEAD" {
    git branch -M main
    git checkout --quiet --detach

    run ralph_fn on_feature_branch .

    [ "$status" -eq 1 ]
}

@test "on_feature_branch fails in a repository without commits" {
    git init --quiet source/new
    git -C source/new symbolic-ref HEAD refs/heads/feat/x

    run ralph_fn on_feature_branch source/new

    [ "$status" -eq 1 ]
}

@test "owning_repo prints the nested repository of a path that does not exist yet" {
    init_repo source/a

    run ralph_fn owning_repo source/a/new.md

    [ "$status" -eq 0 ]
    [ "$output" = "./source/a" ]
}

@test "owning_repo prints a repository for its own directory" {
    init_repo source/a

    run ralph_fn owning_repo source/a

    [ "$output" = "./source/a" ]
}

@test "owning_repo prints the innermost of two nested repositories" {
    init_repo source/a
    init_repo source/a/vendor/b

    run ralph_fn owning_repo source/a/vendor/b/x.md

    [ "$output" = "./source/a/vendor/b" ]
}

@test "owning_repo does not match a repository on a partial directory name" {
    init_repo source/a

    run ralph_fn owning_repo source/ab/x.md

    [ "$output" = "." ]
}

@test "owning_repo strips a leading ./ and the workspace directory" {
    init_repo source/a

    run ralph_fn owning_repo ./source/a/new.md
    [ "$output" = "./source/a" ]

    run ralph_fn owning_repo "$PWD/source/a/new.md"
    [ "$output" = "./source/a" ]
}

@test "owning_repo keeps a repository path that holds a space" {
    init_repo "source/my repo"

    run ralph_fn owning_repo "source/my repo/new.md"

    [ "$output" = "./source/my repo" ]
}

@test "goal_repo prints the repository of an existing goal" {
    init_repo source/a
    echo "# Goal" > source/a/goal.md

    run ralph_fn goal_repo source/a/goal.md

    [ "$status" -eq 0 ]
    [ "$output" = "./source/a" ]
}

@test "goal_repo prints the workspace for a goal that does not exist" {
    init_repo source/a

    run ralph_fn goal_repo source/a/missing.md

    [ "$status" -eq 0 ]
    [ "$output" = "." ]
}

@test "branch_repo_set prints the workspace and the repository of a named file" {
    init_repo source/a
    init_repo source/b
    write_plan <<'PLAN'
- [ ] **Task**
  Files: `source/a/x.md`
PLAN

    run ralph_fn branch_repo_set

    [ "$status" -eq 0 ]
    [ "$output" = $'.\n./source/a' ]
}

@test "branch_repo_set reads only the Files line of open items below Items" {
    init_repo source/a
    cat > IMPLEMENTATION_PLAN.md <<'PLAN'
# Implementation Plan

## Entry Format

- [ ] **Exemplar**
  Files: `source/a/x.md`

## Items

- [ ] **Open without files**
  Scope: Leave `source/a/x.md` alone.
- [x] **Shipped**
  Files: `source/a/x.md`
- [~] **Superseded**
  Files: `source/a/x.md`
PLAN

    run ralph_fn branch_repo_set

    [ "$status" -eq 0 ]
    [ "$output" = "." ]
}

@test "branch_repo_set maps a new path to the repository of its deepest parent" {
    init_repo source/a
    write_plan <<'PLAN'
- [ ] **Task**
  Files: `source/a/new/deeper/x.md`
PLAN

    run ralph_fn branch_repo_set

    [ "$output" = $'.\n./source/a' ]
}

@test "branch_repo_set prints each repository once, in repo_state order" {
    init_repo source/a
    init_repo source/b
    write_plan <<'PLAN'
- [ ] **First**
  Files: `source/b/x.md`, `source/a/y.md`
- [ ] **Second**
  Files: `source/b/z.md`, `ralph`
PLAN

    run ralph_fn branch_repo_set

    [ "$output" = $'.\n./source/a\n./source/b' ]
}

@test "branch_repo_set prints the workspace in a subdirectory of a repository" {
    mkdir work
    cd work
    write_plan < /dev/null

    run ralph_fn branch_repo_set

    [ "$status" -eq 0 ]
    [ "$output" = "." ]
}

@test "branch_repo_set adds a nested repository with a dirty specs directory" {
    init_repo source/a
    init_repo source/b
    mkdir source/b/specs
    echo "# Spec" > source/b/specs/x.md
    write_plan < /dev/null

    run ralph_fn branch_repo_set

    [ "$status" -eq 0 ]
    [ "$output" = $'.\n./source/b' ]
}

@test "valid_branch_name accepts each of the nine types" {
    local type
    for type in feat fix docs refactor perf test build ci chore; do
        run ralph_fn valid_branch_name "$type/add-v2-flow"
        [ "$status" -eq 0 ]
    done
}

@test "valid_branch_name fails a name that is not <type>/<slug>" {
    local name
    for name in feat/Bad--name feat/Bad feat/a--b feat/-a feat/a- feat/a_b "feat/a b" \
        feat/é feat/a/b feat/ add-flow feature/a style/a xfeat/a; do
        run ralph_fn valid_branch_name "$name"
        [ "$status" -eq 1 ]
    done
}

@test "valid_branch_name allows a slug of 50 characters and no more" {
    local slug
    slug=$(printf 'a%.0s' {1..50})

    run ralph_fn valid_branch_name "feat/$slug"
    [ "$status" -eq 0 ]

    run ralph_fn valid_branch_name "feat/${slug}a"
    [ "$status" -eq 1 ]
}

@test "valid_branch_name fails a name that git check-ref-format rejects" {
    mkdir bin
    cat > bin/git <<'MOCK'
#!/usr/bin/env bash
[ "$1" != check-ref-format ]
MOCK
    chmod +x bin/git

    PATH="$PWD/bin:$PATH" run ralph_fn valid_branch_name feat/x

    [ "$status" -eq 1 ]
}

@test "fallback_branch_name drops the directory, number and .md of a spec file" {
    mkdir specs
    echo "# Spec" > specs/031-branch-phase.md

    run ralph_fn fallback_branch_name specs/031-branch-phase.md

    [ "$status" -eq 0 ]
    [ "$output" = "feat/branch-phase" ]
}

@test "fallback_branch_name drops the parent and number of a spec directory" {
    mkdir -p specs/031-checkout

    run ralph_fn fallback_branch_name specs/031-checkout

    [ "$status" -eq 0 ]
    [ "$output" = "feat/checkout" ]
}

@test "fallback_branch_name turns a whole sentence goal into one slug" {
    run ralph_fn fallback_branch_name "(Support) A/B tests, WITH retries!"

    [ "$status" -eq 0 ]
    [ "$output" = "feat/support-a-b-tests-with-retries" ]
}

@test "fallback_branch_name cuts the slug to 50 characters" {
    local long
    long=$(printf 'a%.0s' {1..60})

    run ralph_fn fallback_branch_name "$long"

    [ "$output" = "feat/${long:0:50}" ]
}

@test "fallback_branch_name trims the hyphen that the cut leaves" {
    local word
    word=$(printf 'a%.0s' {1..49})

    run ralph_fn fallback_branch_name "$word bcd"

    [ "$output" = "feat/$word" ]
}

@test "fallback_branch_name dates the name of an empty stem" {
    local before after
    before=$(date +%Y%m%d)

    run ralph_fn fallback_branch_name "!!!"

    after=$(date +%Y%m%d)
    [ "$status" -eq 0 ]
    [ "$output" = "feat/ralph-$before" ] || [ "$output" = "feat/ralph-$after" ]
}

# Write $2 as the feature-branch file of the cycle archived at timestamp $1.
archive_feature_branch() {
    mkdir -p ".ralph/$1"
    printf '%s\n' "$2" > ".ralph/$1/feature-branch"
}

@test "previous_cycle_branch prints the first line of the newest feature-branch file" {
    archive_feature_branch 20260101-000000 feat/old
    archive_feature_branch 20260301-000000 $'feat/new\nfeat/second-line'
    archive_feature_branch 20260201-000000 feat/middle
    mkdir .ralph/20260401-000000
    echo feat/current > .ralph/feature-branch

    run ralph_fn previous_cycle_branch

    [ "$status" -eq 0 ]
    [ "$output" = "feat/new" ]
}

@test "previous_cycle_branch prints nothing without an archived feature-branch file" {
    mkdir -p .ralph/20260101-000000

    run ralph_fn previous_cycle_branch

    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "have_repo_on_previous_branch prints the first repository on that branch" {
    init_repo source/a
    init_repo source/b
    git -C source/a checkout --quiet -b feat/old
    git -C source/b checkout --quiet -b feat/old
    archive_feature_branch 20260101-000000 feat/old

    run ralph_fn have_repo_on_previous_branch

    [ "$status" -eq 0 ]
    [ "$output" = "./source/a" ]
}

@test "have_repo_on_previous_branch keeps a repository path that holds a space" {
    init_repo "source/my repo"
    git -C "source/my repo" checkout --quiet -b feat/old
    archive_feature_branch 20260101-000000 feat/old

    run ralph_fn have_repo_on_previous_branch

    [ "$output" = "./source/my repo" ]
}

@test "have_repo_on_previous_branch checks only the given repositories" {
    init_repo source/a
    git -C source/a checkout --quiet -b feat/old
    archive_feature_branch 20260101-000000 feat/old

    run ralph_fn have_repo_on_previous_branch .
    [ "$status" -eq 1 ]
    [ -z "$output" ]

    run ralph_fn have_repo_on_previous_branch . ./source/a
    [ "$status" -eq 0 ]
    [ "$output" = "./source/a" ]
}

@test "have_repo_on_previous_branch checks the workspace in a subdirectory of a repository" {
    git checkout --quiet -b feat/old
    mkdir work
    cd work
    archive_feature_branch 20260101-000000 feat/old

    run ralph_fn have_repo_on_previous_branch

    [ "$status" -eq 0 ]
    [ "$output" = "." ]
}

@test "have_repo_on_previous_branch fails without an archived feature-branch file" {
    run ralph_fn have_repo_on_previous_branch

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo prints a repository behind origin/main" {
    add_origin . "$TEST_DIR/origin.git"
    advance_origin "$TEST_DIR/origin.git"

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 0 ]
    [ "$output" = ". main" ]
}

@test "have_stale_base_repo checks a detached HEAD" {
    add_origin . "$TEST_DIR/origin.git"
    advance_origin "$TEST_DIR/origin.git"
    git checkout --quiet --detach

    run ralph_fn have_stale_base_repo .

    [ "$output" = ". main" ]
}

@test "have_stale_base_repo fetches the branch when a tag shares its name" {
    add_origin . "$TEST_DIR/origin.git"
    git -C "$TEST_DIR/origin.git" update-ref refs/tags/main main
    advance_origin "$TEST_DIR/origin.git"

    run ralph_fn have_stale_base_repo .

    [ "$output" = ". main" ]
}

@test "have_stale_base_repo prints the first stale one of the given repositories" {
    init_repo source/a
    init_repo source/b
    add_origin . "$TEST_DIR/origin.git"
    add_origin source/a "$TEST_DIR/a.git"
    add_origin source/b "$TEST_DIR/b.git"
    advance_origin "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/b.git"

    run ralph_fn have_stale_base_repo . ./source/a ./source/b

    [ "$status" -eq 0 ]
    [ "$output" = "./source/a main" ]
}

@test "have_stale_base_repo passes a repository ahead of origin/main" {
    add_origin . "$TEST_DIR/origin.git"
    git commit --quiet --allow-empty -m local

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo passes a repository on a feature branch" {
    add_origin . "$TEST_DIR/origin.git"
    advance_origin "$TEST_DIR/origin.git"
    git checkout --quiet -b feat/x

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo passes a repository without origin" {
    git branch -M main

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo passes a detached repository without a default branch" {
    git branch -M trunk
    git remote add origin "$TEST_DIR/absent.git"
    git checkout --quiet --detach

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo passes a repository without commits" {
    add_origin . "$TEST_DIR/origin.git"
    git init --quiet source/new
    seed_origin_head source/new main
    git -C source/new remote set-url origin "$TEST_DIR/origin.git"

    run ralph_fn have_stale_base_repo source/new

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo passes when origin lacks the default branch" {
    add_origin . "$TEST_DIR/origin.git"
    git -C "$TEST_DIR/origin.git" branch -m main x/main

    run ralph_fn have_stale_base_repo .

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "have_stale_base_repo prints git's error when origin is unreachable" {
    git branch -M main
    git remote add origin "$TEST_DIR/absent.git"

    run --separate-stderr ralph_fn have_stale_base_repo .

    [ "$status" -eq 0 ]
    [ "$output" = ". main" ]
    [[ "$stderr" == *"absent.git"* ]]
}

# Put the workspace and source/a on main.
two_repos_on_main() {
    init_repo source/a
    git branch -M main
    git -C source/a branch -M main
}

@test "shared_feature_branch prints the feature branch every repository is on" {
    two_repos_on_main
    git checkout --quiet -b feat/x
    git -C source/a checkout --quiet -b feat/x

    run ralph_fn shared_feature_branch . ./source/a

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x" ]
}

@test "shared_feature_branch fails on two different feature branches" {
    two_repos_on_main
    git checkout --quiet -b feat/x
    git -C source/a checkout --quiet -b feat/y

    run ralph_fn shared_feature_branch . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "shared_feature_branch fails when every repository is on its default branch" {
    two_repos_on_main

    run ralph_fn shared_feature_branch . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "shared_feature_branch fails when the shared name is one repository's default" {
    two_repos_on_main
    git checkout --quiet -b develop
    git -C source/a checkout --quiet -b develop
    seed_origin_head source/a develop

    run ralph_fn shared_feature_branch . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "mixed_branch_listing lists each repository when one is on a feature branch" {
    two_repos_on_main
    git -C source/a checkout --quiet -b feat/x

    run ralph_fn mixed_branch_listing "" . ./source/a

    [ "$status" -eq 0 ]
    [ "$output" = $'  . main\n  source/a feat/x' ]
}

@test "mixed_branch_listing finds two different feature branches mixed" {
    two_repos_on_main
    git checkout --quiet -b feat/x
    git -C source/a checkout --quiet -b feat/y

    run ralph_fn mixed_branch_listing "" . ./source/a

    [ "$status" -eq 0 ]
    [ "$output" = $'  . feat/x\n  source/a feat/y' ]
}

@test "mixed_branch_listing names a detached repository HEAD" {
    two_repos_on_main
    git checkout --quiet -b feat/x
    git -C source/a checkout --quiet --detach

    run ralph_fn mixed_branch_listing "" . ./source/a

    [ "$status" -eq 0 ]
    [ "$output" = $'  . feat/x\n  source/a HEAD' ]
}

@test "mixed_branch_listing passes one feature branch in every repository" {
    two_repos_on_main
    git checkout --quiet -b feat/x
    git -C source/a checkout --quiet -b feat/x

    run ralph_fn mixed_branch_listing "" . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "mixed_branch_listing passes default branches and a detached HEAD" {
    two_repos_on_main
    git -C source/a checkout --quiet --detach

    run ralph_fn mixed_branch_listing "" . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "mixed_branch_listing passes the cycle branch beside a default branch" {
    two_repos_on_main
    git -C source/a checkout --quiet -b feat/x

    run ralph_fn mixed_branch_listing feat/x . ./source/a

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "mixed_branch_listing refuses a shared feature branch that is not the cycle's" {
    two_repos_on_main
    git checkout --quiet -b feat/y
    git -C source/a checkout --quiet -b feat/y

    run ralph_fn mixed_branch_listing feat/x . ./source/a

    [ "$status" -eq 0 ]
    [ "$output" = $'  . feat/y\n  source/a feat/y' ]
}

@test "shared_feature_branch fails when given no repository" {
    run ralph_fn shared_feature_branch

    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "free_branch_name prints a name that nothing holds" {
    add_origin . "$TEST_DIR/origin.git"

    run ralph_fn free_branch_name feat/x .

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x" ]
}

@test "free_branch_name counts past each local branch that has the name" {
    git branch feat/x

    run ralph_fn free_branch_name feat/x .
    [ "$output" = "feat/x-2" ]

    git branch feat/x-2

    run ralph_fn free_branch_name feat/x .
    [ "$output" = "feat/x-3" ]
}

@test "free_branch_name appends -2 when origin holds the name" {
    add_origin . "$TEST_DIR/origin.git"
    git -C "$TEST_DIR/origin.git" branch feat/x main

    run ralph_fn free_branch_name feat/x .

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x-2" ]
}

@test "free_branch_name passes a branch on origin that only ends in the name" {
    add_origin . "$TEST_DIR/origin.git"
    git -C "$TEST_DIR/origin.git" branch x/feat/x main

    run ralph_fn free_branch_name feat/x .

    [ "$output" = "feat/x" ]
}

@test "free_branch_name appends -2 for the previous cycle's branch" {
    archive_feature_branch 20260101-000000 feat/x

    run ralph_fn free_branch_name feat/x .

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x-2" ]
}

@test "free_branch_name frees the name in every given repository only" {
    init_repo source/a
    init_repo source/b
    git -C source/a branch feat/x
    git -C source/b branch feat/x-2

    run ralph_fn free_branch_name feat/x . ./source/a ./source/b
    [ "$output" = "feat/x-3" ]

    run ralph_fn free_branch_name feat/x . ./source/b
    [ "$output" = "feat/x" ]
}

@test "free_branch_name skips origin in a repository without one" {
    run --separate-stderr ralph_fn free_branch_name feat/x .

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x" ]
    [ -z "$stderr" ]
}

@test "free_branch_name prints git's error and keeps the name when origin is unreachable" {
    git remote add origin "$TEST_DIR/absent.git"

    run --separate-stderr ralph_fn free_branch_name feat/x .

    [ "$status" -eq 0 ]
    [ "$output" = "feat/x" ]
    [[ "$stderr" == *"absent.git"* ]]
}

# A prompt that holds only the two placeholders, so a test can compare it whole.
write_branch_prompt() {
    printf 'goal:\n{{GOAL_TEXT}}\nitems:\n{{OPEN_ITEMS}}\n' > "${1:-$RALPH_CONFIG_DIR/prompts/branch.md}"
}

@test "branch_prompt puts a file goal's text and the open item titles in the prompt" {
    write_branch_prompt
    mkdir specs
    printf '# Checkout flow\nTake a card.\n' > specs/checkout.md
    cat > IMPLEMENTATION_PLAN.md <<'PLAN'
# Implementation Plan

## Entry Format

- [ ] **Short imperative title**

## Items

- [x] **Shipped thing**
- [ ] **Match src/**/*.sh files**
  Files: `ralph`
- [~] **Blocked thing**
- [ ] Wire it up
PLAN

    run ralph_fn branch_prompt specs/checkout.md

    [ "$status" -eq 0 ]
    [ "$output" = $'goal:\n# Checkout flow\nTake a card.\nitems:\nMatch src/**/*.sh files\nWire it up' ]
}

@test "branch_prompt lists the spec names of a directory goal in C order" {
    write_branch_prompt
    mkdir -p feature/nested feature/folder.md
    echo "text of a" > feature/a.md
    echo "text of B" > feature/B.md
    echo "notes" > feature/notes.txt
    echo "deep" > feature/nested/deep.md
    echo '- [ ] **Task**' | write_plan

    run ralph_fn branch_prompt feature

    [ "$status" -eq 0 ]
    [ "$output" = $'goal:\nB.md\na.md\nitems:\nTask' ]
}

@test "branch_prompt keeps a sentence goal and each '&' as written" {
    write_branch_prompt
    echo '- [ ] **Read & write**' | write_plan

    run ralph_fn branch_prompt "save & load"

    [ "$status" -eq 0 ]
    [ "$output" = $'goal:\nsave & load\nitems:\nRead & write' ]
}

@test "branch_prompt leaves a placeholder in the goal text unexpanded" {
    write_branch_prompt
    echo '- [ ] **Task**' | write_plan

    run ralph_fn branch_prompt 'fill {{OPEN_ITEMS}} in'

    [ "$output" = $'goal:\nfill {{OPEN_ITEMS}} in\nitems:\nTask' ]
}

@test "branch_prompt prefers PROMPT_branch.md to the installed prompt" {
    write_branch_prompt PROMPT_branch.md
    echo '- [ ] **Task**' | write_plan

    run ralph_fn branch_prompt "a goal"

    [ "$output" = $'goal:\na goal\nitems:\nTask' ]
}

@test "branch_prompt fails without a branch prompt" {
    rm "$RALPH_CONFIG_DIR/prompts/branch.md"
    echo '- [ ] **Task**' | write_plan

    # The '||' turns errexit off inside the function, as a caller's does.
    run --separate-stderr ralph_fn eval 'branch_prompt "a goal" || echo failed'

    [ "$output" = "failed" ]
    [[ "$stderr" == *"no prompt found for mode 'branch'"* ]]
    [[ "$stderr" != *"No such file"* ]]
}

@test "branch_prompt fails on a goal or a prompt it cannot read" {
    write_branch_prompt
    echo "the goal" > goal.md
    chmod 000 goal.md
    [[ ! -r goal.md ]] || skip "this user reads a mode 000 file"
    echo '- [ ] **Task**' | write_plan

    run --separate-stderr ralph_fn eval 'branch_prompt goal.md || echo failed'

    [ "$output" = "failed" ]

    chmod 000 "$RALPH_CONFIG_DIR/prompts/branch.md"

    run --separate-stderr ralph_fn eval 'branch_prompt "a goal" || echo failed'

    [ "$output" = "failed" ]
}

# Mock claude that records its arguments and prompt, then replies $MOCK_REPLY.
create_naming_backend() {
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/claude" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" > mock-args
cat > mock-prompt
jq -cn --arg reply "${MOCK_REPLY-feat/mock-branch}" \
    '{type: "result", result: $reply, num_turns: 1, total_cost_usd: 0.5}'
exit "${MOCK_EXIT:-0}"
MOCK
    chmod +x "$TEST_DIR/bin/claude"
    PATH="$TEST_DIR/bin:$PATH"
    write_branch_prompt
    echo '- [ ] **Open task**' | write_plan
}

# Call branch_model_name as a caller does, in a command substitution under '||'.
# $1 is the metrics directory; $2 to $4 are the backend, model and effort.
ask_branch_model() {
    local call
    printf -v call 'branch_model_name %q %q %q %q %q' "a goal" "${1:-}" "${2:-}" "${3:-}" "${4:-}"
    run --separate-stderr ralph_fn eval "name=\$($call) || echo failed; echo \"\$name\""
}

@test "branch_model_name prints a valid reply of the default branch model" {
    create_naming_backend

    ask_branch_model

    [ "$output" = "feat/mock-branch" ]
    [ "$(cat mock-prompt)" = $'goal:\na goal\nitems:\nOpen task' ]
    [[ "$(paste -sd' ' - < mock-args)" == *"--model haiku --verbose --effort low"* ]]
    run ! grep -qxF -- --dangerously-skip-permissions mock-args
}

@test "branch_model_name keeps a permission flag that extra_args names" {
    require_yq_or_skip
    create_naming_backend
    printf 'branch:\n  extra_args: ["--dangerously-skip-permissions"]\n' > ralph.yaml

    ask_branch_model

    [ "$output" = "feat/mock-branch" ]
    [ "$(grep -cxF -- --dangerously-skip-permissions mock-args)" -eq 1 ]
    [ "$(tail -n 1 mock-args)" = "--dangerously-skip-permissions" ]
}

@test "branch_model_name passes the prompt as an argument, without codex's permission flag" {
    create_naming_backend
    cat > "$TEST_DIR/bin/codex" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" > mock-args
echo '{"item":{"type":"agent_message","text":"docs/readme"}}'
MOCK
    chmod +x "$TEST_DIR/bin/codex"

    ask_branch_model "" codex model-x high

    [ "$output" = "docs/readme" ]
    [[ "$(paste -sd' ' - < mock-args)" == "exec --json --model model-x -c model_reasoning_effort=high goal: a goal items: Open task" ]]
}

@test "branch_model_name takes the last non-empty line of the reply" {
    create_naming_backend

    MOCK_REPLY=$'Here is the name:\nfix/the-bug\n\n' ask_branch_model

    [ "$output" = "fix/the-bug" ]
}

@test "branch_model_name fails on a reply that is no branch name" {
    create_naming_backend

    MOCK_REPLY=$'fix/the-bug\nHope that helps.' ask_branch_model

    [ "$output" = "failed" ]
}

@test "branch_model_name fails when the backend exits 1 and still records the call" {
    create_naming_backend

    MOCK_EXIT=1 ask_branch_model "$TEST_DIR/run/branch"

    [ "$output" = "failed" ]
    [ "$(jq -r '"\(.section) \(.git.noop)"' run/branch/metrics.jsonl)" = "branch true" ]
}

@test "branch_model_name records one metrics record and stream per call" {
    create_naming_backend
    seed_shipped_item

    ask_branch_model "$TEST_DIR/run/branch"

    [ "$output" = "feat/mock-branch" ]
    [ "$(wc -l < run/branch/metrics.jsonl)" -eq 1 ]
    run jq -r '[.iteration, .mode, .section, .branch, .backend, .model, .effort, .cost_usd,
        .git.noop, .plan_items_completed] | join(" ")' run/branch/metrics.jsonl
    [ "$output" = "1 branch branch $(git branch --show-current) claude haiku low 0.5 false 0" ]
    grep -q '"result":"feat/mock-branch"' run/branch/iter-001.stream.jsonl

    ask_branch_model "$TEST_DIR/run/branch"

    [ -s run/branch/iter-002.stream.jsonl ]
    [ "$(jq -s 'map(.iteration) | join(" ")' -r run/branch/metrics.jsonl)" = "1 2" ]
}

@test "branch_model_name removes its temporary stream without a metrics directory" {
    create_naming_backend
    mkdir tmp

    TMPDIR="$TEST_DIR/tmp" ask_branch_model

    [ "$output" = "feat/mock-branch" ]
    [ -z "$(ls -A tmp)" ]
    [ ! -e .ralph ]
}

@test "branch_model_name warns and asks anyway when it cannot create the metrics directory" {
    create_naming_backend
    touch blocker

    ask_branch_model "$TEST_DIR/blocker/branch"

    [ "$output" = "feat/mock-branch" ]
    [[ "$stderr" == *"Warning: cannot create $TEST_DIR/blocker/branch; metrics disabled"* ]]
    [[ "$stderr" != *"metrics capture failed"* ]]
}

@test "branch_model_name fails without a branch prompt and calls no backend" {
    create_naming_backend
    rm "$RALPH_CONFIG_DIR/prompts/branch.md"

    ask_branch_model "$TEST_DIR/run/branch"

    [ "$output" = "failed" ]
    [ ! -e mock-args ]
    [ ! -e run ]
}

@test "branch_model_name fails and names a backend CLI that is not on PATH" {
    create_naming_backend

    # shellcheck disable=SC2016  # expands inside ralph_fn
    run --separate-stderr ralph_fn eval '
        eval "real_$(declare -f backend_claude)"
        backend_claude() { real_backend_claude; BACKEND_CLI=absent-cli; }
        name=$(branch_model_name "a goal" "" "" "" "") || echo failed'

    [ "$output" = "failed" ]
    [[ "$stderr" == *"Error: 'absent-cli' CLI not found in PATH."* ]]
    [ ! -e mock-args ]
}

@test "branch_model_name warns and asks anyway when the metrics directory is read-only" {
    create_naming_backend
    mkdir -p run/branch tmp
    chmod 555 run/branch
    [[ ! -w run/branch ]] || skip "this user writes into a mode 555 directory"

    TMPDIR="$TEST_DIR/tmp" ask_branch_model "$TEST_DIR/run/branch"

    [ "$output" = "feat/mock-branch" ]
    [[ "$stderr" == *"Warning: metrics capture failed for the branch call"* ]]
    [ -z "$(ls -A tmp)" ]
}

# Run branch_cut_set in this shell as a caller does, then print what it sets.
# $1 is the cycle branch; $2 is the goal.
cut_set() {
    local call
    printf -v call 'branch_cut_set %q %q' "${2:-a goal}" "${1:-}"
    run --separate-stderr ralph_fn eval "code=0; $call || code=\$?
        printf 'code=%s\nstate=%s\nname=%s\n' \"\$code\" \"\$BRANCH_STATE\" \"\$BRANCH_NAME\"
        printf 'cut=%s\n' \"\${BRANCH_TO_CUT[@]}\""
}

# Plan an open item in source/a, so that the set is the workspace and source/a.
plan_in_source_a() {
    two_repos_on_main
    write_plan <<'PLAN'
- [ ] **Task**
  Files: `source/a/x.md`
PLAN
}

@test "branch_cut_set cuts every repository on its default branch or detached" {
    plan_in_source_a
    git -C source/a checkout --quiet --detach

    cut_set

    [ "$output" = $'code=0\nstate=\nname=\ncut=.\ncut=./source/a' ]
    [ -z "$stderr" ]
}

@test "branch_cut_set cuts only the repositories off the cycle branch" {
    plan_in_source_a
    git checkout --quiet -b feat/x

    cut_set feat/x

    [ "$output" = $'code=0\nstate=\nname=feat/x\ncut=./source/a' ]
}

@test "branch_cut_set skips a set that shares one feature branch" {
    plan_in_source_a
    git checkout --quiet -b feat/y
    git -C source/a checkout --quiet -b feat/y

    cut_set

    [ "$output" = $'code=0\nstate=skipped — already on feat/y\nname=feat/y\ncut=' ]
}

@test "branch_cut_set skips a set that is on the cycle branch" {
    plan_in_source_a
    # A repository without commits is on no feature branch, yet a cut one counts as done.
    rm -rf source/a/.git
    git init --quiet source/a
    git -C source/a symbolic-ref HEAD refs/heads/feat/x
    git checkout --quiet -b feat/x

    cut_set feat/x

    [ "$output" = $'code=0\nstate=skipped — already on feat/x\nname=feat/x\ncut=' ]
}

@test "branch_cut_set refuses a mixed set and lists each repository" {
    plan_in_source_a
    git -C source/a checkout --quiet -b feat/x

    cut_set

    [ "$output" = $'code=4\nstate=refused — mixed branches\nname=\ncut=' ]
    [ "$stderr" = "Error: the repositories this cycle touches are on different branches:
  . main
  source/a feat/x
Put them all on one feature branch, or all on their default branch, then run 'ralph auto --resume'." ]
}

@test "branch_cut_set refuses a feature branch that is not the cycle's" {
    plan_in_source_a
    git checkout --quiet -b feat/y
    git -C source/a checkout --quiet -b feat/y

    cut_set feat/x

    [[ "$output" == "code=4"* ]]
    [[ "$stderr" == *"  source/a feat/y"* ]]
}

@test "branch_cut_set refuses a repository on the previous cycle's branch" {
    plan_in_source_a
    git -C source/a checkout --quiet -b feat/old
    archive_feature_branch 20260101-000000 feat/old

    cut_set

    [ "$output" = $'code=4\nstate=refused — ./source/a on the previous cycle\'s branch\nname=\ncut=' ]
    [ "$stderr" = "Error: ./source/a is still on feat/old, the previous cycle's branch.
Check out main in ./source/a, then run 'ralph auto --resume'." ]
}

@test "branch_cut_set asks for another branch where there is no default branch" {
    git branch -M trunk
    write_plan < /dev/null
    archive_feature_branch 20260101-000000 trunk

    cut_set

    [[ "$stderr" == *"Check out another branch in ., then run"* ]]
}

@test "branch_cut_set ignores the previous branch outside the set" {
    plan_in_source_a
    init_repo source/b
    git -C source/b checkout --quiet -b feat/old
    archive_feature_branch 20260101-000000 feat/old

    cut_set

    [ "$output" = $'code=0\nstate=\nname=\ncut=.\ncut=./source/a' ]
}

@test "branch_cut_set refuses a nested repository behind origin/main" {
    plan_in_source_a
    add_origin source/a "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/a.git"

    cut_set

    [[ "$output" == $'code=3\nstate=refused — ./source/a not at origin/main\n'* ]]
    [ "$stderr" = "Error: ./source/a is not at origin/main; the branch phase cuts the feature branch from there.
Pull or push main in ./source/a, then run 'ralph auto --resume'." ]
}

@test "branch_cut_set refuses a stale nested repository beside the cycle branch" {
    plan_in_source_a
    add_origin source/a "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/a.git"
    git checkout --quiet -b feat/x

    cut_set feat/x

    [[ "$output" == "code=3"* ]]
}

@test "branch_cut_set does not check the workspace base again" {
    plan_in_source_a
    add_origin . "$TEST_DIR/origin.git"
    advance_origin "$TEST_DIR/origin.git"
    touch source/a/goal.md

    # A goal in source/a, so that only the workspace's own exclusion applies.
    BRANCH_BASE_VERIFIED=true cut_set "" source/a/goal.md

    [ "$output" = $'code=0\nstate=\nname=\ncut=.\ncut=./source/a' ]
    [ -z "$stderr" ]
}

@test "branch_cut_set does not check the goal repository base again" {
    plan_in_source_a
    add_origin source/a "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/a.git"
    touch source/a/goal.md

    BRANCH_BASE_VERIFIED=true cut_set "" source/a/goal.md

    [ "$output" = $'code=0\nstate=\nname=\ncut=.\ncut=./source/a' ]
    [ -z "$stderr" ]
}

@test "branch_cut_set checks the workspace base after no check before plan" {
    plan_in_source_a
    add_origin . "$TEST_DIR/origin.git"
    advance_origin "$TEST_DIR/origin.git"
    touch source/a/goal.md

    BRANCH_BASE_VERIFIED=false cut_set "" source/a/goal.md

    [[ "$output" == $'code=3\nstate=refused — . not at origin/main\n'* ]]
}

@test "branch_cut_set checks the goal repository base after no check before plan" {
    plan_in_source_a
    add_origin source/a "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/a.git"
    touch source/a/goal.md

    BRANCH_BASE_VERIFIED=false cut_set "" source/a/goal.md

    [[ "$output" == $'code=3\nstate=refused — ./source/a not at origin/main\n'* ]]
}

# Run run_branch_phase in this shell as a caller does, then print what it sets.
# The arguments are its own; the goal defaults to a sentence.
branch_phase() {
    local call
    printf -v call ' %q' "${1:-a goal}" "${2:-}" "${3:-}" "${4:-}" "${5:-}"
    run --separate-stderr ralph_fn eval "code=0
        BRANCH_SOURCE=stale BRANCH_CUT=(stale)
        run_branch_phase$call || code=\$?
        printf 'code=%s\nstate=%s\nname=%s\nsource=%s\ncut=%s\n' \"\$code\" \
            \"\$BRANCH_STATE\" \"\$BRANCH_NAME\" \"\$BRANCH_SOURCE\" \"\${BRANCH_CUT[*]}\""
}

record_cycle_branch() {
    mkdir -p .ralph
    echo "$1" > .ralph/feature-branch
}

@test "run_branch_phase writes the model's name to .ralph/feature-branch" {
    create_naming_backend

    branch_phase "a goal" "$TEST_DIR/run/branch" "" sonnet high

    [[ "$output" == $'code=0\nstate=ran — feat/mock-branch in 1 repos\nname=feat/mock-branch\nsource=model\n'* ]]
    [ "$(cat .ralph/feature-branch)" = "feat/mock-branch" ]
    [[ "$(paste -sd' ' - < mock-args)" == *"--model sonnet --verbose --effort high"* ]]
    [ -s run/branch/metrics.jsonl ]
}

@test "run_branch_phase falls back to a name from the goal when the model call fails" {
    create_naming_backend
    mkdir specs
    echo "the flow" > specs/012-checkout-flow.md

    MOCK_EXIT=1 branch_phase specs/012-checkout-flow.md

    [[ "$output" == $'code=0\nstate=ran — feat/checkout-flow in 1 repos (fallback name)\n'* ]]
    [[ "$output" == *$'\nname=feat/checkout-flow\nsource=fallback\n'* ]]
    [ "$(cat .ralph/feature-branch)" = "feat/checkout-flow" ]
}

@test "run_branch_phase suffixes a name that a repository to cut holds" {
    create_naming_backend
    plan_in_source_a
    git -C source/a branch feat/mock-branch

    branch_phase

    [ "$output" = $'code=0\nstate=ran — feat/mock-branch-2 in 2 repos\nname=feat/mock-branch-2\nsource=model\ncut=. ./source/a' ]
    [ "$(cat .ralph/feature-branch)" = "feat/mock-branch-2" ]
    [ "$(git symbolic-ref --short HEAD)" = "feat/mock-branch-2" ]
    [ "$(git -C source/a symbolic-ref --short HEAD)" = "feat/mock-branch-2" ]
}

@test "run_branch_phase resumes with the recorded name and cuts only the rest" {
    create_naming_backend
    plan_in_source_a
    git checkout --quiet -b feat/x
    record_cycle_branch feat/x

    branch_phase

    [ "$output" = $'code=0\nstate=ran — feat/x in 1 repos\nname=feat/x\nsource=\ncut=./source/a' ]
    [ "$(git -C source/a symbolic-ref --short HEAD)" = "feat/x" ]
    [ "$(cat .ralph/feature-branch)" = "feat/x" ]
    [ ! -e mock-args ]
}

@test "run_branch_phase cuts the model's name from main without an upstream" {
    create_naming_backend
    git branch -M main
    add_origin . "$TEST_DIR/origin.git"
    mkdir specs
    echo "the flow" > specs/flow.md

    branch_phase

    [ -z "$stderr" ]
    [ "$(git symbolic-ref --short HEAD)" = "feat/mock-branch" ]
    [ "$(git rev-parse HEAD)" = "$(git rev-parse main)" ]
    run ! git rev-parse --abbrev-ref '@{u}'
    [ "$(cat specs/flow.md)" = "the flow" ]
}

@test "run_branch_phase cuts a repository without commits" {
    create_naming_backend
    plan_in_source_a
    rm -rf source/a/.git
    git init --quiet source/a

    branch_phase

    [[ "$output" == $'code=0\nstate=ran — feat/mock-branch in 2 repos\n'* ]]
    [ "$(git -C source/a symbolic-ref --short HEAD)" = "feat/mock-branch" ]
}

@test "run_branch_phase stops on a failed cut, and a resume cuts the rest" {
    create_naming_backend
    plan_in_source_a
    # A branch 'feat' leaves git no room for 'feat/<slug>'.
    git -C source/a branch feat

    branch_phase

    [ "$output" = $'code=1\nstate=failed — exit 1\nname=feat/mock-branch\nsource=model\ncut=.' ]
    [[ "$stderr" == "Error: cannot cut feat/mock-branch in ./source/a:"$'\n'*"refs/heads/feat"* ]]
    [ "$(git symbolic-ref --short HEAD)" = "feat/mock-branch" ]
    [ "$(git -C source/a symbolic-ref --short HEAD)" = "main" ]
    [ "$(cat .ralph/feature-branch)" = "feat/mock-branch" ]

    git -C source/a branch --quiet -D feat
    rm mock-args
    branch_phase

    [ "$output" = $'code=0\nstate=ran — feat/mock-branch in 1 repos\nname=feat/mock-branch\nsource=\ncut=./source/a' ]
    [ "$(git -C source/a symbolic-ref --short HEAD)" = "feat/mock-branch" ]
    [ ! -e mock-args ]
}

@test "run_branch_phase records the branch every repository is already on" {
    create_naming_backend
    plan_in_source_a
    git checkout --quiet -b feat/y
    git -C source/a checkout --quiet -b feat/y

    branch_phase

    [ "$output" = $'code=0\nstate=skipped — already on feat/y\nname=feat/y\nsource=existing\ncut=' ]
    [ "$(cat .ralph/feature-branch)" = "feat/y" ]
    [ ! -e mock-args ]
}

@test "run_branch_phase sets no source when every repository is on the recorded branch" {
    create_naming_backend
    git checkout --quiet -b feat/x
    record_cycle_branch feat/x

    branch_phase

    [ "$output" = $'code=0\nstate=skipped — already on feat/x\nname=feat/x\nsource=\ncut=' ]
}

@test "run_branch_phase asks the model when the recorded name is empty" {
    create_naming_backend
    record_cycle_branch ""

    branch_phase

    [[ "$output" == *$'name=feat/mock-branch\nsource=model\n'* ]]
    [ "$(cat .ralph/feature-branch)" = "feat/mock-branch" ]
}

@test "run_branch_phase records nothing for a mixed set" {
    create_naming_backend
    plan_in_source_a
    git -C source/a checkout --quiet -b feat/x

    branch_phase

    [ "$output" = $'code=4\nstate=refused — mixed branches\nname=\nsource=\ncut=' ]
    [ ! -e .ralph/feature-branch ]
    [ ! -e mock-args ]
}

@test "run_branch_phase returns 3 for a stale nested repository and records nothing" {
    create_naming_backend
    plan_in_source_a
    add_origin source/a "$TEST_DIR/a.git"
    advance_origin "$TEST_DIR/a.git"

    branch_phase

    [[ "$output" == "code=3"* ]]
    [ ! -e .ralph/feature-branch ]
    [ ! -e mock-args ]
}

@test "run_branch_phase cuts the enclosing repository from a subdirectory" {
    git branch -M main
    mkdir work
    cd work
    create_naming_backend

    branch_phase

    [ "$output" = $'code=0\nstate=ran — feat/mock-branch in 1 repos\nname=feat/mock-branch\nsource=model\ncut=.' ]
    [ "$(cat .ralph/feature-branch)" = "feat/mock-branch" ]
    [ "$(git -C .. symbolic-ref --short HEAD)" = "feat/mock-branch" ]
}

@test "run_branch_phase fails and records nothing without a branch name" {
    # shellcheck disable=SC2016  # ralph_fn's eval expands the variables
    run --separate-stderr ralph_fn eval 'branch_cut_set() { BRANCH_TO_CUT=(); BRANCH_NAME=""; }
        code=0
        run_branch_phase "a goal" || code=$?
        printf "code=%s\nstate=%s\n" "$code" "$BRANCH_STATE"'

    [ "$output" = $'code=1\nstate=failed — exit 1' ]
    [ "$stderr" = "Error: the branch phase found no branch name to record." ]
    [ ! -e .ralph/feature-branch ]
}

@test "run_branch_phase fails when it cannot write the branch file" {
    create_naming_backend
    mkdir -p .ralph/feature-branch

    branch_phase

    [[ "$output" == $'code=1\nstate=failed — exit 1\n'* ]]
}
