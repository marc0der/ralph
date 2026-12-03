# Shell rules

For `bin/ralph`.

`install.sh` is a separate installer that runs under bash 3.2. It shares no code with `bin/ralph`,
so only RULE-003 and RULE-005 apply to it.

## RULE-001: One script

Put all code in `bin/ralph`. Never source a library or call a helper script.
*Why:* `ralph_fn` in `test/test_helper.bash` loads functions by sourcing `bin/ralph` alone; code
anywhere else is invisible to the suite.

## RULE-002: Check dependencies first

Check each CLI dependency with `command -v` before its first use, and fail with a message that
names the missing tool.
*Why:* a missing tool must stop the run before the backend starts, not halfway through a pass.

## RULE-003: Errors on stderr

Write each error to stderr, start it with `Error:`, and exit or return non-zero.
*Why:* callers and tests capture stdout; an error must still reach the operator when they do.

## RULE-004: Linux and macOS

Assume only Bash 4.4, util-linux `getopt`, mikefarah `yq` v4, `git` and `jq`. When another tool
differs between GNU and BSD, branch on `command -v` and support both. Never use `readlink -f`.

```bash
if command -v md5sum &>/dev/null; then md5sum | cut -d' ' -f1
elif command -v md5 &>/dev/null; then md5
else echo "Error: no md5sum or md5 command found — install coreutils" >&2; return 1; fi
```

*Why:* Ralph runs on both, and Linux CI alone cannot catch a GNU-only form.

## RULE-005: Scoped ShellCheck disables

Disable a ShellCheck check only on the line that needs it, with the reason on that line:
`# shellcheck disable=SC2016  # $n is a jq variable`.
*Why:* a file-wide or unexplained disable hides the next real warning.

## RULE-006: Command and backend names

Name the function for each top-level command `cmd_<command>`. Define a backend as a
`backend_<name>` function that sets the `BACKEND_*` variables and defines `build_backend_cmd`,
and add the name to `SUPPORTED_BACKENDS`.
*Why:* dispatch and backend resolution find functions by these names.
