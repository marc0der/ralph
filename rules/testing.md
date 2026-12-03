# Testing rules

For `test/*.bats`, `test/test_helper.bash` and the mock backends they create. CI runs the suite
on Linux and on macOS; Linux alone cannot catch a GNU-only form, so these rules must.

## RULE-001: GNU and BSD forms only

Use only command forms that GNU and BSD tools both accept. In particular:

- write `sed -i.bak …` and delete the `.bak`, never `sed -i` with no suffix
- never start a `sed` address at line `0`
- write `paste -sd, -`, never `paste` with no file operand
- never use `date +%N`

*Why:* each of these passed on Linux and failed on macOS (`specs/028-macos-test-portability.md`).

## RULE-002: Skip with a message

When a test needs a tool or form a platform lacks, check for it first and `skip` with a message
that names it, as `require_yq_or_skip` does.
*Why:* a test that passes without running proves nothing and looks green.

## RULE-003: No temporary paths in card rows

Never compare a whole card row that holds a path under the temporary directory. Call
`use_relative_share_dir` first.
*Why:* macOS temporary paths are long enough for the card to cut the row.

## RULE-004: No glibc getopt wording

Never match the quotes in glibc's `getopt` error message.
*Why:* Homebrew's `gnu-getopt` on macOS takes its message from the macOS C library, which leaves
the quotes out.

## RULE-005: Hide a command with `path_hiding`

To hide a command from a test, build its `PATH` with `path_hiding` from `test/test_helper.bash`.
Never remove a whole directory from `PATH`.
*Why:* on NixOS and Ubuntu coreutils share a directory, so removing it hides other commands too;
`path_hiding` shadows that directory without the one command.
