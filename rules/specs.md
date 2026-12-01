# Spec rules

For every file under `specs/`. `specs/` is a chronological record of decisions: an earlier spec
is history, and history is not rewritten.

## RULE-001: Numbered names

Name each spec `specs/NNN-kebab-name.md`, where `NNN` is the next free three-digit number.
*Why:* the number orders the record; review and later specs cite specs by it.

## RULE-002: Start from the template

Start each spec from `specs/000-spec-template.md`, with its frontmatter and numbered sections.
*Why:* a plan item and a finding cite a spec by section number.

## RULE-003: Relations live in the later spec

When a spec overrides or extends an earlier one, record the relation in its own frontmatter
(`supersedes`, `amends`, `extends` or `related`) and in its intro. Never edit the earlier spec to
record it.
*Why:* review reads only the specs a plan cites; the later spec must say what it changed.

## RULE-004: What, not how

State observable behaviour: commands, output, exit codes, files. Never prescribe a function,
variable or algorithm.
*Why:* the plan chooses the mechanism; a spec that fixes one turns a refactor into a spec breach.
