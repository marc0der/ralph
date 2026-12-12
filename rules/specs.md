# Spec rules

`specs/` is an append-only event log of decisions. Each spec adds to or overrides the specs
before it, so the current requirement for any behaviour is what you get by applying specs `001` to
`NNN` in order. These rules govern how a spec is named, written, related to earlier specs, and
frozen.

## Context

*Applies to:* every file under `specs/`, and every author of one: a human, or the `plan` pass.
`build` and `review` never edit a spec.
*Level:* Strategic. The log is the standard that `build` implements and `review` audits.
*Audience:* developers and the `plan` agent writing a spec; reviewers reading one.

## Core Principles

1. *Append only:* history is not rewritten. To change a decision, write a new spec.
2. *Order is authority:* a higher number overrides a lower one, never the reverse. Spec `010` may
   change anything in `001` to `009`, and nothing in `011` or later.
3. *The later spec carries the link:* a spec names every spec it changes; the changed spec never
   learns of it. Review reads only the specs a plan cites, so an override must be visible from
   the overriding side.
4. *What, not how:* a spec records a decision about behaviour, not about mechanism.

## Rules

### Must Have (Critical)

- *RULE-001 Numbered names:* Name each spec `specs/NNN-kebab-name.md`, where `NNN` is the next
  free three-digit number. Never reuse, renumber or fill a gap.
  *Why:* the number is the order of the log; review, plan items and later specs cite it.
- *RULE-002 Start from the template:* Start each spec from `specs/000-spec-template.md`, with its
  frontmatter and numbered sections.
  *Why:* a plan item and a finding cite a spec by section number.
- *RULE-003 Backward only:* A spec adds to or overrides only specs with a lower number. Its
  relation keys list only lower ids, and its text never changes a higher-numbered spec.
  *Why:* the log is applied in order; a forward override would let an older decision undo a newer
  one.
- *RULE-004 Declare every relation in frontmatter:* List each earlier spec this one touches under
  the key that says how: `supersedes` for one it replaces whole, `amends` for one it overrides in
  part, `extends` for one it adds to without overriding. `related` names context and is optional.
  Quote ids, as in `amends: ["014"]`, and leave out empty keys.
  *Why:* the frontmatter is the index of the log; an override missing from it is invisible.
- *RULE-005 Name what an amendment replaces:* A spec that `amends` names, in its intro, each
  amended spec and the sections it replaces. Every section it does not name stands.
  *Why:* a partial override with no stated boundary leaves the reader to guess which clause binds.
- *RULE-006 Frozen once merged:* Edit a spec in place until the feature branch that authored it
  merges into the default branch, across any number of cycles on that branch. After that, change
  it only through a later spec. Never edit an earlier spec to record that a later one changed it.
  *Why:* plans and findings cite specs by section; rewriting a past spec moves the standard under
  code that already shipped against it.
- *RULE-007 What, not how:* State observable behaviour: commands, output, exit codes, files.
  Never prescribe a function, variable or algorithm.
  *Why:* the plan chooses the mechanism; a spec that fixes one turns a refactor into a spec breach.

### Should Have (Important)

- *RULE-101 Amend the latest statement:* When a later spec has already replaced a clause, amend
  that later spec, not the original. `029` replaces the table in `025` §2, so a new change to that
  table amends `029`.
  *Why:* following the relation keys backward then leads to the clause that binds.
- *RULE-102 Supersede, don't amend away:* When a spec replaces every section of an earlier one,
  declare `supersedes`, not `amends`.
  *Why:* a reader can then skip the superseded spec entirely.

### Could Have (Preferred)

- *RULE-201 Cite by id and section:* Refer to another spec as `specs/NNN-name.md` on first
  mention, then by id and section, as in `025` §2.
  *Why:* one citation form makes the chain easy to search.

## Patterns & Anti-Patterns

### ✅ Do This

```markdown
---
id: "029"
created: 2026-11-24
area: [config, backend]
amends: ["025"]
---

# Claude Phase Default Values

Corrective follow-up to `025-claude-phase-defaults.md`. This spec replaces the table in 025 §2,
two clauses of 025 §3 and the `retro` line in 025 §5. The rest of 025 stands.
```

### ❌ Don't Do This

```markdown
<!-- specs/025-claude-phase-defaults.md, edited after its cycle was archived -->
## 2. Rule

> Note: see 029 for the current values.     <- rewrites history (RULE-006)

<!-- specs/031-branch-phase.md -->
amends: ["032"]                              <- overrides forward (RULE-003)
```

An `extends` spec that quietly contradicts a clause of the spec it extends is also a breach: it
overrides, so it must declare `amends` and name the clause (RULE-004, RULE-005).

## Decision Framework

*When two specs disagree on a clause:*
1. The higher-numbered spec wins on that clause.
2. A clause a later spec does not name still binds; an amendment is partial.
3. Nothing in a superseded spec binds.

*When facing edge cases:*
- A spec not yet merged into the default branch is wrong: edit it in place (RULE-006).
- A merged spec is wrong, even in one word that changes meaning: write a new spec
  that amends it. A typo that changes no meaning stays.
- You cannot tell which earlier specs a change touches: read every spec with the same `area`
  before you write the frontmatter.

## Quality Gates

- *Automated checks:* none in the suite. This loop prints every relation that points forward, and
  nothing when the log complies (needs mikefarah `yq` v4):

  ```bash
  for f in specs/0*.md; do
    id=$(yq --front-matter=extract '.id' "$f")
    for k in supersedes amends extends related; do
      for r in $(yq --front-matter=extract ".$k // [] | .[]" "$f"); do
        [ "$r" \< "$id" ] || echo "FORWARD: $f $k $r"
      done
    done
  done
  ```

- *Code review focus:* a diff under `specs/` adds one new file, or edits only specs authored in
  a branch not yet merged. The frontmatter keys agree with the intro's list of replaced sections.

## Related Rules

- `rules/coupling.md` — RULE-007 sends behaviour to `specs/`, not to `AGENTS.md`.
- `rules/commits.md` — how a new spec is committed.

## References

- `specs/000-spec-template.md` — the frontmatter keys and section layout.
- `prompts/review.md` — the anchor set: review reads only the specs a plan cites.
- [sdkman rules template](https://github.com/sdkman/prompt-library/blob/main/templates/00-rules-template.md)
  — the layout of this file.

---

## TL;DR

*Key Principles:*
- `specs/` is an append-only log; a change to a decision is a new spec.
- A higher number overrides a lower one, never the reverse.
- The overriding spec names what it overrides; the overridden spec is never touched.

*Critical Rules:*
- Must take the next free number and start from `000-spec-template.md`.
- Must list every touched earlier spec under `supersedes`, `amends` or `extends`, with lower ids
  only.
- Must name the replaced sections in the intro of an amending spec.
- Must not edit a spec once its branch has merged into the default branch.

*Quick Decision Guide:*
When in doubt, write a new spec that amends the latest one stating the clause.
