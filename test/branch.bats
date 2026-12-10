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
