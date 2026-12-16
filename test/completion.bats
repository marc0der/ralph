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
    write_plan '- [x] **A**' '- [ ] **B**'
    run ralph_fn count_resolved_items "$before"
    [[ "$status" -eq 0 ]]
    [[ "$output" == "1" ]]
}

@test "count_resolved_items counts an open title that is now [~]" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [~] **A**' '- [~] **B**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "2" ]]
}

@test "count_resolved_items ignores a title that is still open" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [ ] **A**' '- [x] **B**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items ignores a deleted open title" {
    write_plan '- [ ] **A**' '- [ ] **B**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [x] **B**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items ignores an open title renamed while it is ticked" {
    write_plan '- [ ] **A**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [x] **A, reworded**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "0" ]]
}

@test "count_resolved_items ignores an item that was already shipped before" {
    write_plan '- [x] **Old**' '- [ ] **A**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [x] **Old**' '- [ ] **A**' '- [x] **New and pre-ticked**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "0" ]]
}

@test "count_resolved_items matches titles literally, not as patterns" {
    write_plan '- [ ] **Fix a.b [x] (c)* | d$**' '- [ ] **Fix aXb**'
    before=$(ralph_fn open_item_titles)
    write_plan '- [x] **Fix a.b [x] (c)* | d$**' '- [ ] **Fix aXb**'
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items keeps an item's identity when its other lines change" {
    printf '%s\n' '## Items' '- [ ] **A**' '  Steps: one' > IMPLEMENTATION_PLAN.md
    before=$(ralph_fn open_item_titles)
    printf '%s\n' '## Items' '- [x] **A**' '  Steps: one, two' > IMPLEMENTATION_PLAN.md
    run ralph_fn count_resolved_items "$before"
    [[ "$output" == "1" ]]
}

@test "count_resolved_items prints 0 without open titles or without resolved titles" {
    write_plan '- [ ] **A**'
    run ralph_fn count_resolved_items ""
    [[ "$output" == "0" ]]
    run ralph_fn count_resolved_items "$(ralph_fn open_item_titles)"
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
    run --separate-stderr ralph_fn count_resolved_items $'**A**'
    [[ "$output" == "0" ]]
    # shellcheck disable=SC2154  # set by bats `run --separate-stderr`, not by this script
    [[ -z "$stderr" ]]
}
