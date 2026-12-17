#!/usr/bin/env bats

load test_helper

# Build completion (specs/032-build-completion.md): an item's title line without
# its marker is its identity, and a title that was open and is now [x] or [~]
# counts as resolved.

seed_plan() {
    cat > IMPLEMENTATION_PLAN.md <<'PLAN'
# Implementation Plan

## Items

- [ ] **Open one**
  Spec: `specs/a.md` item 1
- [x] **Shipped one**
- [ ] **Open two**
- [~] **Blocked one**
PLAN
}

# Write a plan whose items are the arguments, each a full '- [m] **Title**' line.
write_plan() {
    {
        echo "# Implementation Plan"
        echo
        echo "## Items"
        echo
        printf '%s\n' "$@"
    } > IMPLEMENTATION_PLAN.md
}

@test "open_item_titles prints each open title without its marker" {
    seed_plan
    run ralph_fn open_item_titles
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'**Open one**\n**Open two**' ]]
}

@test "resolved_item_titles prints shipped and blocked titles without their markers" {
    seed_plan
    run ralph_fn resolved_item_titles
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'**Shipped one**\n**Blocked one**' ]]
}

@test "count_resolved_items counts an open title that is now [x]" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [x] **A**' '- [ ] **B**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$status" -eq 0 ]]
    [[ "$output" == "1" ]]
}

@test "count_resolved_items counts an open title that is now [~]" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [~] **A**' '- [~] **B**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "2" ]]
}

@test "count_resolved_items ignores a title that is still open" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [ ] **A**' '- [x] **B**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items ignores a deleted open title" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [x] **B**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items ignores an open title renamed while it is ticked" {
    write_plan '- [ ] **A**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [x] **A, reworded**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "0" ]]
}

@test "count_resolved_items ignores an item that was already shipped before" {
    write_plan '- [x] **Old**' '- [ ] **A**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [x] **Old**' '- [ ] **A**' '- [x] **New and pre-ticked**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "0" ]]
}

@test "count_resolved_items matches titles literally, not as patterns" {
    write_plan '- [ ] **Fix a.b [x] (c)* | d$**' '- [ ] **Fix aXb**'
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    write_plan '- [x] **Fix a.b [x] (c)* | d$**' '- [ ] **Fix aXb**'
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items keeps an item's identity when its other lines change" {
    printf '%s\n' '## Items' '- [ ] **A**' '  Steps: one' > IMPLEMENTATION_PLAN.md
    before=$(ralph_fn open_item_titles)
    resolved=$(ralph_fn resolved_item_titles)
    printf '%s\n' '## Items' '- [x] **A**' '  Steps: one, two' > IMPLEMENTATION_PLAN.md
    run ralph_fn count_resolved_items "$before" "$resolved"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items prints 0 without open titles or without resolved titles" {
    write_plan '- [ ] **A**'
    run ralph_fn count_resolved_items "" ""
    [[ "$output" == "0" ]]
    run ralph_fn count_resolved_items "$(ralph_fn open_item_titles)" ""
    [[ "$output" == "0" ]]
}

@test "the Entry Format exemplar is neither open nor resolved" {
    cp "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md" IMPLEMENTATION_PLAN.md
    run ralph_fn open_item_titles
    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
    run ralph_fn resolved_item_titles
    [[ -z "$output" ]]
    echo '- [ ] **Real item**' >> IMPLEMENTATION_PLAN.md
    run ralph_fn open_item_titles
    [[ "$output" == "**Real item**" ]]
}

@test "a plan without ## Items is read whole" {
    printf '%s\n' '- [ ] **Legacy open**' '- [x] **Legacy shipped**' > IMPLEMENTATION_PLAN.md
    run ralph_fn open_item_titles
    [[ "$output" == "**Legacy open**" ]]
    run ralph_fn resolved_item_titles
    [[ "$output" == "**Legacy shipped**" ]]
}

@test "the title helpers print nothing and no error for an absent plan" {
    rm -f IMPLEMENTATION_PLAN.md
    for fn in open_item_titles resolved_item_titles; do
        run --separate-stderr ralph_fn "$fn"
        [[ "$status" -eq 0 ]]
        [[ -z "$output" ]]
        # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
        [[ -z "$stderr" ]]
    done
    run --separate-stderr ralph_fn count_resolved_items $'**A**' ""
    [[ "$output" == "0" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ -z "$stderr" ]]
}

# --- Original queue (specs/033-resume-fidelity.md §3.1) ---

# Record the plan as the build queue; sets $queue to its file.
record_queue() {
    queue=$(ralph_fn auto_queue_file build)
    ralph_fn record_original_queue "$queue"
}

@test "original queue file lives under .ralph and is named per phase" {
    [[ "$(ralph_fn auto_queue_file build)" == ".ralph/auto-queue-build.md" ]]
    [[ "$(ralph_fn auto_queue_file fix)" == ".ralph/auto-queue-fix.md" ]]
}

@test "original queue record keeps a multi-line item whole and drops other lines" {
    printf '%s\n' '## Items' '' '- [ ] **Multi**' '  Spec: specs/a.md item 1' '  Done when: all' '' 'Prose between items.' '- [ ] **Single**' > IMPLEMENTATION_PLAN.md
    record_queue
    [[ "$(<"$queue")" == $'- [ ] **Multi**\n  Spec: specs/a.md item 1\n  Done when: all\n- [ ] **Single**' ]]
}

@test "original queue record leaves out the Entry Format exemplar" {
    cp "$RALPH_CONFIG_DIR/templates/IMPLEMENTATION_PLAN.md" IMPLEMENTATION_PLAN.md
    echo '- [ ] **Real item**' >> IMPLEMENTATION_PLAN.md
    record_queue
    [[ "$(<"$queue")" == '- [ ] **Real item**' ]]
}

@test "original queue record of an empty queue is an empty file in a new directory" {
    write_plan '- [x] **Shipped**' '- [~] **Blocked**'
    [[ ! -d .ralph/nested ]]
    ralph_fn record_original_queue .ralph/nested/auto-queue-build.md
    [[ -f .ralph/nested/auto-queue-build.md ]]
    [[ ! -s .ralph/nested/auto-queue-build.md ]]
    rm -f IMPLEMENTATION_PLAN.md
    ralph_fn record_original_queue .ralph/nested/absent.md
    [[ -f .ralph/nested/absent.md && ! -s .ralph/nested/absent.md ]]
}

@test "original queue record keeps a [~] twin of an open title and no other resolved item" {
    write_plan '- [~] **Shared**' '- [ ] **Shared**' '- [x] **Shipped**' '- [ ] **Other**'
    record_queue
    [[ "$(<"$queue")" == $'- [~] **Shared**\n- [ ] **Shared**\n- [ ] **Other**' ]]
}

@test "original queue missing items print nothing for an unchanged plan" {
    write_plan '- [ ] **A**' '  Steps: one' '- [ ] **B**'
    record_queue
    run ralph_fn missing_queue_items "$queue"
    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
}

@test "original queue missing items print a deleted item in full" {
    write_plan '- [ ] **Keep**' '- [ ] **Multi**' '  Spec: specs/a.md item 1' '  Done when: all'
    record_queue
    write_plan '- [x] **Keep**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'- [ ] **Multi**\n  Spec: specs/a.md item 1\n  Done when: all' ]]
}

@test "original queue missing items count per title occurrence" {
    write_plan '- [ ] **Drop**' '- [ ] **Drop**' '- [ ] **Keep**'
    record_queue
    write_plan '- [x] **Drop**' '- [ ] **Keep**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == '- [ ] **Drop**' ]]
    write_plan '- [ ] **Keep**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == $'- [ ] **Drop**\n- [ ] **Drop**' ]]
}

@test "original queue missing items name an open item that shared its title with a [~] item" {
    write_plan '- [~] **Shared**' '- [ ] **Shared**' '  Steps: one'
    record_queue
    write_plan '- [~] **Shared**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == $'- [ ] **Shared**\n  Steps: one' ]]
}

@test "original queue missing items print open items before resolved ones, per title in record order" {
    write_plan '- [ ] **B**' '- [~] **A**' '- [ ] **A**' '- [x] **A**'
    record_queue
    write_plan '- [x] **A**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == $'- [ ] **B**\n- [ ] **A**\n- [~] **A**' ]]
    write_plan '- [x] **A**' '- [x] **A**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == $'- [ ] **B**\n- [ ] **A**' ]]
}

@test "original queue missing items accept an item restored as [x] or [~]" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    record_queue
    write_plan '- [x] **A**' '- [~] **B**'
    run ralph_fn missing_queue_items "$queue"
    [[ -z "$output" ]]
}

@test "original queue missing items name a renamed item and ignore an appended one" {
    write_plan '- [ ] **A**'
    record_queue
    write_plan '- [x] **A, reworded**' '- [ ] **Appended**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == '- [ ] **A**' ]]
    write_plan '- [x] **A**'
    run ralph_fn missing_queue_items "$queue"
    [[ -z "$output" ]]
}

@test "original queue missing items keep an indented first plan line out of the last recorded item" {
    write_plan '- [ ] **A**' '  Steps: one'
    record_queue
    printf '%s\n' '  stray' '- [x] **B**' > IMPLEMENTATION_PLAN.md
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == $'- [ ] **A**\n  Steps: one' ]]
}

@test "original queue missing items match titles literally, not as patterns" {
    write_plan '- [ ] **Fix a.b [x] (c)* | d$**' '- [ ] **Fix aXb**'
    record_queue
    write_plan '- [x] **Fix aXb**'
    run ralph_fn missing_queue_items "$queue"
    [[ "$output" == '- [ ] **Fix a.b [x] (c)* | d$**' ]]
}

# --- Resolution counts as build progress ---

# Print line $2 of the metrics file of phase folder $1 under the run's logs.
metrics_line() {
    local files=(.ralph/logs/*/"$1"/metrics.jsonl)
    sed -n "${2}p" "${files[0]}"
}

@test "build counts a commitless tick as progress and resets patience" {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    on_iteration 2 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    # Without the tick counting, the run stops after iteration 2.
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"Completed 4 iterations"* ]]
}

@test "build counts an open item resolved to [~] as progress without a shipped item" {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    on_iteration 2 "tick-open-item '~'"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 4 iterations"* ]]

    local line
    line=$(metrics_line build 2)
    [[ $(jq -r '.git.noop' <<<"$line") == "false" ]]
    [[ $(jq -r '.plan_items_completed' <<<"$line") == "0" ]]
    line=$(metrics_line build 1)
    [[ $(jq -r '.git.noop' <<<"$line") == "true" ]]
}

@test "a commitless tick under -n 1 records git.noop false, no commits and one completed item" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 1 --skip-push
    [ "$status" -eq 0 ]

    local line
    line=$(metrics_line build 1)
    [[ $(jq -r '.git.noop' <<<"$line") == "false" ]]
    [[ $(jq -r '.git.commits' <<<"$line") == "0" ]]
    [[ $(jq -r '.plan_items_completed' <<<"$line") == "1" ]]
}

@test "a commitless tick resets patience under --no-metrics" {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    on_iteration 2 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push --no-metrics
    [ "$status" -eq 1 ]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"Completed 4 iterations"* ]]
    [[ "$output" != *"Metrics recorded:"* ]]
}

@test "a commitless tick resets patience in fix" {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    on_iteration 2 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" fix --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Error: fix stopped with"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"Completed 4 iterations"* ]]
}

# --- Completion stop and its failure paths ---

# Register tick-open-item for iterations 1 to $1: each pass resolves one item and commits nothing.
tick_iterations() {
    local i
    for ((i = 1; i <= $1; i++)); do
        on_iteration "$i" "tick-open-item"
    done
}

@test "five commitless ticks resolve the queue without an extra call or a commit" {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    tick_iterations 5
    local head_before
    head_before=$(git rev-parse HEAD)

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$(<"$TEST_DIR/call_count")" == "5" ]]
    [[ "$output" == *"Queue resolved after 5 iterations"* ]]
    [[ "$output" == *"Metrics recorded:"* ]]
    [[ "$(git rev-parse HEAD)" == "$head_before" ]]
}

@test "-n 5 over two ticking items stops after two calls" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend
    tick_iterations 2

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build -n 5 --skip-push
    [ "$status" -eq 0 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    [[ "$output" == *"Queue resolved after 2 iterations"* ]]
}

@test "build.iterations: 5 over two ticking items stops after two calls" {
    require_yq_or_skip
    "$RALPH" init
    seed_items 2
    printf 'build:\n  iterations: 5\n' > ralph.yaml
    create_scripted_backend
    tick_iterations 2

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    [[ "$output" == *"Queue resolved after 2 iterations"* ]]
}

@test "an idle pass then a tick of the last item resolves the queue" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 2 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    [[ "$output" == *"Queue resolved after 2 iterations"* ]]
}

@test "a pass that ticks the last item and deletes PROGRESS.md fails and names it" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item; rm -f PROGRESS.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped: PROGRESS.md is missing after iteration 1."* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "a pass that ticks the last item and deletes the plan fails and names it" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item; rm -f IMPLEMENTATION_PLAN.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped: IMPLEMENTATION_PLAN.md is missing after iteration 1."* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"cat:"* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "an idle pass then a pass deleting PROGRESS.md names it at the patience boundary" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 2 "rm -f PROGRESS.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped: PROGRESS.md is missing after iteration 2."* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"no progress for"* ]]
}

@test "an idle pass then a pass deleting the plan names it at the patience boundary" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 2 "rm -f IMPLEMENTATION_PLAN.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped: IMPLEMENTATION_PLAN.md is missing after iteration 2."* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"no progress for"* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"cat:"* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"stopped with 0 open items"* ]]
}

@test "-n 3 over a pass that ticks the last item and deletes PROGRESS.md fails" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item; rm -f PROGRESS.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 3 --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped: PROGRESS.md is missing after iteration 1."* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "a fix pass that deletes PROGRESS.md names the fix phase" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "rm -f PROGRESS.md"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" fix --skip-push
    [ "$status" -eq 1 ]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: fix stopped: PROGRESS.md is missing"* ]]
}

@test "a pass that ticks the last item and exits 3 keeps the backend failure" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item; exit 3"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 3 ]
    [[ "$output" == *"backend command failed"* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "a tick and commit that fails to push keeps the push failure" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "tick-open-item; echo built > built.txt; git add built.txt; git commit -q -m built"
    git remote add origin "$TEST_DIR/not-a-repo"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build
    [ "$status" -eq 1 ]
    [[ "$output" == *"Push failed:"* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

# --- An empty queue must come from resolution, not removal ---

@test "a pass that deletes the only open item fails and names the removal" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/Task 1/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build emptied its queue but removed 1 open items unresolved."* ]]
    [[ "$output" != *"Queue resolved"* ]]
    [[ "$output" == *"Metrics recorded:"* ]]
}

@test "a pass that renames the only open item and ticks it fails" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "sed -i.bak 's/^- \\[ \\] \\*\\*Task 1\\*\\*/- [x] **Task renamed**/' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"removed 1 open items unresolved"* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "one [x] and one [~] resolution empty the queue without a removal error" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend
    on_iteration 1 "tick-open-item"
    on_iteration 2 "tick-open-item '~'"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" == *"1 items remain blocked or superseded"* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"unresolved"* ]]
}

@test "a deletion then a tick of the last item fails and names the removal" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/Task 1/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"
    on_iteration 2 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build emptied its queue but removed 1 open items unresolved."* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "a pass that deletes two open items names both removals" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/Task [12]/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build emptied its queue but removed 2 open items unresolved."* ]]
}

@test "-n 3 over a pass that deletes the only item fails and names the removal" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/Task 1/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 3 --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build emptied its queue but removed 1 open items unresolved."* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

@test "two [x] and one [~] resolution report one blocked item" {
    "$RALPH" init
    seed_items 3
    create_scripted_backend
    on_iteration 1 "tick-open-item"
    on_iteration 2 "tick-open-item '~'"
    on_iteration 3 "tick-open-item"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 0 ]
    [[ "$output" == *"Queue resolved after 3 iterations; 1 items remain blocked or superseded"* ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" != *"unresolved"* ]]
}

@test "a removal error in fix names the fix phase" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/Task 1/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" fix --skip-push
    [ "$status" -eq 1 ]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: fix emptied its queue but removed 1 open items unresolved."* ]]
}

# --- Edits that are not progress ---

# Run build over five open items; passes 1 and 2 run the snippets $1 and $2.
build_over_edits() {
    "$RALPH" init
    seed_items 5
    create_scripted_backend
    on_iteration 1 "$1"
    on_iteration 2 "$2"
    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
}

@test "progress-log prose does not count as progress" {
    build_over_edits "echo 'Prose one' >> PROGRESS.md" "echo 'Prose two' >> PROGRESS.md"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 5 open items"* ]]
    grep -qF 'Prose two' PROGRESS.md
}

@test "an appended open item does not count as progress" {
    build_over_edits "echo '- [ ] **Added one**' >> IMPLEMENTATION_PLAN.md" \
        "echo '- [ ] **Added two**' >> IMPLEMENTATION_PLAN.md"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 7 open items"* ]]
}

@test "an appended pre-ticked item does not count as progress" {
    build_over_edits "echo '- [x] **Pre-ticked one**' >> IMPLEMENTATION_PLAN.md" \
        "echo '- [x] **Pre-ticked two**' >> IMPLEMENTATION_PLAN.md"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 5 open items"* ]]
    grep -qF 'Pre-ticked two' IMPLEMENTATION_PLAN.md
}

@test "deleting an open item does not count as progress" {
    build_over_edits "sed -i.bak '/Task 1/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak" \
        "sed -i.bak '/Task 2/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 3 open items"* ]]
    [[ "$(<IMPLEMENTATION_PLAN.md)" != *"Task 2"* ]]
}

@test "an untracked file does not count as progress" {
    build_over_edits "echo one > untracked-one.txt" "echo two > untracked-two.txt"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 5 open items"* ]]
    [[ -f untracked-two.txt ]]
}

@test "changing an open item's title does not count as progress" {
    build_over_edits "sed -i.bak 's/Task 1/Task 1 reworded/' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak" \
        "sed -i.bak 's/Task 2/Task 2 reworded/' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$output" == *"stopped with 5 open items"* ]]
    grep -qF 'Task 2 reworded' IMPLEMENTATION_PLAN.md
}

# --- Duplicate titles resolve per occurrence ---

@test "idle passes beside a resolved twin of an open title do not count as progress" {
    "$RALPH" init
    echo '- [~] **A**' >> IMPLEMENTATION_PLAN.md
    echo '- [ ] **A**' >> IMPLEMENTATION_PLAN.md
    seed_items 3
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
}

@test "appending a shipped twin of an open title does not count as progress" {
    "$RALPH" init
    echo '- [ ] **A**' >> IMPLEMENTATION_PLAN.md
    seed_items 3
    create_scripted_backend
    on_iteration 1 "echo '- [x] **A**' >> IMPLEMENTATION_PLAN.md"

    PATH="$TEST_DIR/bin:$PATH" run "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$output" == *"no progress for 2 consecutive iterations"* ]]
    grep -qxF -- '- [x] **A**' IMPLEMENTATION_PLAN.md
}

@test "deleting the open twin of a blocked title fails as a removal" {
    "$RALPH" init
    echo '- [~] **A**' >> IMPLEMENTATION_PLAN.md
    echo '- [ ] **A**' >> IMPLEMENTATION_PLAN.md
    create_scripted_backend
    on_iteration 1 "sed -i.bak '/^- \\[ \\] \\*\\*A\\*\\*/d' IMPLEMENTATION_PLAN.md; rm -f IMPLEMENTATION_PLAN.md.bak"

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "1" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build emptied its queue but removed 1 open items unresolved."* ]]
    [[ "$output" != *"Queue resolved"* ]]
}

# --- Iteration limit ---

@test "a capped build that resolves one item and adds one per pass exits 1 at the self-sized limit" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend
    local i
    for i in 1 2 3; do
        on_iteration "$i" "tick-open-item; echo '- [ ] **New $i**' >> IMPLEMENTATION_PLAN.md"
    done

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "3" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ "$stderr" == *"Error: build stopped with 2 open items: iteration limit 3 reached."* ]]
    [[ "$stderr" != *"no progress for"* ]]
    [[ "$output" == *"Completed 3 iterations"* ]]
    [[ "$output" == *"Metrics recorded:"* ]]
}

@test "-n 2 over an idle backend exits 1 at the iteration limit with no patience line" {
    "$RALPH" init
    seed_items 3
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build -n 2 --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    [[ "$stderr" == *"Error: build stopped with 3 open items: iteration limit 2 reached."* ]]
    [[ "$stderr$output" != *"no progress for"* ]]
}

@test "build.iterations: 2 over an idle backend exits 1 at the iteration limit with no patience line" {
    require_yq_or_skip
    "$RALPH" init
    seed_items 3
    printf 'build:\n  iterations: 2\n' > ralph.yaml
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$(<"$TEST_DIR/call_count")" == "2" ]]
    [[ "$stderr" == *"Error: build stopped with 3 open items: iteration limit 2 reached."* ]]
    [[ "$stderr$output" != *"no progress for"* ]]
}

@test "idle fix -n 1 exits 1 at the iteration limit and records its metrics" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" fix -n 1 --skip-push
    [ "$status" -eq 1 ]
    [[ "$stderr" == *"Error: fix stopped with 2 open items: iteration limit 1 reached."* ]]
    [[ "$output" == *"Metrics recorded:"* ]]
}

@test "a stall that ends on the last allowed pass reports patience, not the limit" {
    "$RALPH" init
    seed_items 1
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --skip-push
    [ "$status" -eq 1 ]
    [[ "$output" == *"Completed 2 iterations"* ]]
    [[ "$stderr" == *"no progress for 2 consecutive iterations"* ]]
    [[ "$stderr" != *"iteration limit"* ]]
}

@test "a dry run that leaves the queue open exits 0 with no limit error" {
    "$RALPH" init
    seed_items 2
    create_scripted_backend

    PATH="$TEST_DIR/bin:$PATH" run --separate-stderr "$RALPH" build --dry-run -n 2
    [ "$status" -eq 0 ]
    [[ "$stderr" != *"iteration limit"* ]]
    [[ ! -f "$TEST_DIR/call_count" ]]
}
