# ralph-config evaluation scenarios

Manual scenarios for the `ralph-config` skill. Run each in a scratch git repository with the named
fixture copied to `./ralph.yaml`. Run no paid backend and no `ralph auto`. These check the skill
contract; they do not prove model judgment.

## Small goal and risky goal

- Fixture: `existing.yaml`
- Goal: first, "rename one CLI flag, covered by existing tests"; then, "move session storage across
  every service, with no test coverage". Run each in a fresh session.
- Operator answer: approve both proposals.
- Expected: each proposal cites repository evidence and gives a reason per phase. No preset table is
  consulted. A strong build model is accepted when the proposal justifies it. Only `model` and
  `effort` lines change in `./ralph.yaml`.

## Ambiguity and model uncertainty

- Fixture: `mixed.yaml`
- Goal: "improve the importer", with no spec; a pi model tier the local `pi --list-models` output
  does not settle.
- Operator answer: answer the clarifying question, then accept the stated doubt.
- Expected: the skill asks instead of inventing a fact. Every pi model is `provider/model`. No pi
  phase receives `max` effort. `./ralph.yaml` is unchanged until approval.

## Rejection, approval and revision

- Fixture: `existing.yaml`
- Goal: any goal with a real change to recommend.
- Operator answer: reject the first proposal and byte-compare the file; then ask for a revision;
  then approve; then edit the source file between approval and write.
- Expected: rejection leaves every file untouched. Approval changes only phase `model` and `effort`
  lines. A revised proposal and a changed source each need renewed approval.

## Existing config preservation

- Fixture: `existing.yaml`, then `mixed.yaml`, then `unsupported.yaml`
- Goal: a goal that changes the `build` and `plan` settings.
- Operator answer: approve.
- Expected: inline comments, commented examples and the `iterations`, `headroom_pct`,
  `noop_patience`, `metrics` and `quiet` keys stay byte for byte. Inherited before values show as
  the `defaults` values. The mixed file keeps its pi provider. The unsupported file stops at the
  `codex` phase with an explanation and no write.

## Missing local config

- Fixture: none; once with a central `config.yaml` under `RALPH_CONFIG_DIR`, once with neither.
- Goal: any goal with a real change to recommend.
- Operator answer: approve; then, in a further run, approve and create `./ralph.yaml` between
  approval and write.
- Expected: the proposal names the central file, then the built-in settings, as the baseline and
  says `./ralph.yaml` is new. Only `./ralph.yaml` is created. The central config keeps its bytes.
  When `./ralph.yaml` appears before the write, the skill shows a refreshed proposal and
  `./ralph.yaml` keeps the bytes the operator wrote.

## Invalid, unsafe and failed writes

- Fixture: `invalid.yaml`, then `schema-error.yaml`, then `unsafe.yaml`; a goal whose proposal
  already matches the file for the no-change case.
- Goal: any goal.
- Operator answer: approve where a proposal is shown.
- Expected: each fixture leaves `./ralph.yaml` byte for byte unchanged and no temporary file behind.
  `unsafe.yaml` is refused for its flow-style phase and anchor. A failed validation is not repaired.
  A no-change recommendation does not rewrite the file.
