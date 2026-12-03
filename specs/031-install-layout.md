---
id: "031"
created: 2026-11-29
area: [config, sandbox]
amends: ["019", "020"]
---

# Install Layout

Ralph installs through `install.sh`, which copies the script to `~/.local/bin/ralph` and every
shipped file to `~/.config/ralph/`: the prompts, the templates, the container files and
`config.yaml`. At run time Ralph finds all of them through `$CONFIG_DIR`. That directory mixes
files Ralph ships with files a user owns, so no package manager can own it, and every install
overwrites `config.yaml`.

This spec replaces `install.sh` with a layout that any package manager can unpack. Ralph finds its
shipped files relative to its own path, and `~/.config/ralph/` holds nothing Ralph reads. It is
the first of three specs. The next two add the release pipeline and the install channels, and
both build on this layout.

This spec replaces these parts of `019-phase-config.md`: the central row of the file table in §2,
the resolution steps in §2, the `yq` dependency clause in §3, the `init --config` source and
failure clauses, the `(central)` source label, the `install.sh` clauses, and the tests and accepted
risk that name the central copy. It replaces the `install.sh` clause of
`020-config-template-location.md` §1, all of §2, the installation-layout clause of §4, and the
`install.sh` tests under Testing. The rest of both specs stands.

## 1. Problem

- **Nothing can package Ralph.** Homebrew, SDKMAN and Nix install a tool under their own prefix
  and never write to `~/.config`. Ralph reads its prompts and container files only from
  `~/.config/ralph/`, so a packaged Ralph finds none of them.
- **The central config holds no user data.** Every active key in `templates/config.yaml` equals
  its built-in default, and `install.sh` overwrites the central copy on every install. A user
  cannot keep an edit to it. The central tier adds a file to read and a `yq` dependency, and gives
  nothing in return.
- **macOS fails late.** Ralph needs bash 4.4 or later and GNU `getopt`. macOS ships bash 3.2 and BSD
  `getopt`. Ralph checks neither, so a macOS user with the wrong tools first sees an unrelated
  parse error.

## 2. Rule

- The repository layout is the install layout: `bin/ralph` and `share/ralph/`. The test suite runs
  `bin/ralph` from the checkout as it is. No Ralph cycle runs Ralph from a working tree.
- Ralph finds its share directory from its own resolved path, or from `RALPH_SHARE_DIR` when that
  is set. It never writes to the share directory.
- Ralph reads `./ralph.yaml`, else nothing, and then uses the built-in defaults. No central config
  file exists.
- Ralph stops with a clear error when bash is older than 4.4 or `getopt` is not GNU `getopt`.
- `install.sh` is deleted. Ralph warns when it finds files that `install.sh` left behind.

## 3. Behaviour

### 3.1 Layout

The repository moves these paths. Their contents do not change, except the two `mounts` entries
of §3.7 and the `config.yaml` header of §4.

| Old path | New path |
|----------|----------|
| `ralph` | `bin/ralph` |
| `prompts/` | `share/ralph/prompts/` |
| `templates/` | `share/ralph/templates/` |
| `container/` | `share/ralph/container/` |

An install is a copy of `bin/` and `share/` under one prefix. Ralph needs no other file.

### 3.2 Share directory

`SHARE_DIR` replaces `CONFIG_DIR`. Ralph sets it once, at start-up:

1. If `RALPH_SHARE_DIR` is set and not empty, Ralph uses it as it is for every lookup.
2. Otherwise Ralph resolves `${BASH_SOURCE[0]}` through every symlink, takes its directory, and
   uses `<that directory>/../share/ralph`.

Step 2 follows symlinks with a loop over `readlink`, not `readlink -f` or `realpath`, because older
macOS versions have neither. A relative link target resolves against the directory of the link.

Ralph does not check the directory at start-up, so `ralph version` and `ralph --help` work without
it. A command that needs a shipped file and cannot find it prints `Error: ralph cannot find
<path>; set RALPH_SHARE_DIR to the directory that holds prompts/, templates/ and container/.` to
stderr and exits 1. Plain `init` keeps its warning and exit 0 for a missing artifact template, and
the warning names `RALPH_SHARE_DIR`. No hint names `install.sh`.

Ralph only reads the share directory. No command creates, edits or deletes a file in it.

`RALPH_CONFIG_DIR` and `RALPH_BIN_DIR` are gone. Ralph ignores both. §3.6 covers a user who still
sets `RALPH_CONFIG_DIR`.

### 3.3 Config resolution

`resolve_config` returns `./ralph.yaml` when it exists, else nothing. The central step is gone.

- With no `./ralph.yaml`, a run uses the built-in defaults and needs no `yq`.
- The run card's config row reads `./ralph.yaml (local)` or `built-in (no config file)`. The
  `(central)` label is gone.
- The shipped template is `share/ralph/templates/config.yaml`. Ralph never reads it as config.

### 3.4 `ralph init`

- `init` scaffolds `PROGRESS.md` and `IMPLEMENTATION_PLAN.md` from `$SHARE_DIR/templates/`.
- `init --prompts` copies from `$SHARE_DIR/prompts/`.
- `init --config` copies `$SHARE_DIR/templates/config.yaml` to `./ralph.yaml`. It still refuses to
  overwrite an existing file. When the template is missing, it fails as `--prompts` does.
- Each file `init` creates is writable by its owner, whatever the template's mode: `scaffold`
  writes it with `cat "$source" > "$target"`, not `cp`.

### 3.5 Preflight checks

- **Bash.** Before any other statement after `set -euo pipefail`, Ralph checks `BASH_VERSINFO`.
  When the version is below 4.4 (major below 4, or major 4 with minor below 4), it prints this and
  exits 1:

  ```
  Error: ralph needs bash 4.4 or later; this is bash <version>.
  On macOS: brew install bash, then put Homebrew's bin first on PATH.
  ```

  The check uses only syntax that bash 3.2 runs.
- **getopt.** Before its first `getopt` call, Ralph runs `getopt -T`. When the exit code is not 4,
  it prints this and exits 1:

  ```
  Error: ralph needs GNU getopt (util-linux); <path> is not.
  On macOS: brew install gnu-getopt, then put "$(brew --prefix gnu-getopt)/bin" first on PATH.
  ```

  `<path>` is `command -v getopt`, or `none` when no `getopt` is on `PATH`.

Neither check searches for another bash or `getopt`. A package that ships Ralph sets `PATH` for
it.

### 3.6 Legacy install warning

Ralph prints one warning to stderr when any of these is true:

- `$HOME/.config/ralph/prompts`, `$HOME/.config/ralph/container` or
  `$HOME/.config/ralph/config.yaml` exists.
- `RALPH_CONFIG_DIR` is set and not empty.

```
Warning: ralph no longer reads ~/.config/ralph or RALPH_CONFIG_DIR, which install.sh set up.
Remove them; to keep custom settings, copy config.yaml to ./ralph.yaml where none exists. See the README.
```

- The warning does not change the exit code or any other output.
- `ralph version` and `ralph --help` do not print it.
- `auto` prints it once. A child process that `auto` starts does not print it.
- Ralph never deletes or edits the legacy files.

### 3.7 Sandbox

- The devcontainer config is `$SHARE_DIR/container/devcontainer.json`.
- Ralph passes `--id-label ralph.workspace=<workspace path>` to `devcontainer up` and
  `devcontainer exec`, so a container's identity does not depend on the share directory.
  `sandbox clean` filters on that label and removes every match.
- The sources are the script path from §3.2 step 2, which Ralph computes whether or not
  `RALPH_SHARE_DIR` is set, and the share directory made absolute against the working directory.
  Ralph no longer mounts `command -v ralph`, which a package may make a wrapper script.
- On every `ralph sandbox` start, Ralph copies both sources to
  `$HOME/.cache/ralph/sandbox/bin/ralph` and `$HOME/.cache/ralph/sandbox/share/ralph/`. The copy has one path for every release and every
  install channel, for two reasons. A container keeps the mount sources it was created with, and
  an upgrade moves a versioned install path (Homebrew's Cellar, the Nix store, SDKMAN's
  `candidates/ralph/<version>`), so a mount of the install itself goes stale. And Lima-based
  runtimes share only `$HOME` (docs/sandbox.md).
- The refresh writes a file only when its content differs, and writes it in place: it never
  replaces the directory, the script or any file by deleting or renaming it. A bind mount holds the
  inode, so a running container sees an in-place write and misses a replacement. The refresh
  deletes the files the new release no longer ships.
- Ralph passes the copy to `devcontainer up` in `RALPH_MOUNT_BIN` and `RALPH_MOUNT_SHARE`.
  `devcontainer.json` mounts them `readonly` at `/usr/local/bin/ralph` and `/usr/local/share/ralph`
  through `${localEnv:…}`, because `--mount` accepts no `readonly` key.
- The `~/.config/ralph` mount is gone.
- Ralph does not forward `RALPH_SHARE_DIR`. Inside the container, §3.2 step 2 resolves
  `/usr/local/bin/ralph` to `/usr/local/share/ralph`.

### 3.8 Removed

- `install.sh`, and every hint that tells a user to run it.
- `RALPH_BIN_DIR` and `RALPH_CONFIG_DIR`.
- The central config tier and its `(central)` label.

No dev install exists. Ralph never runs from a working tree. A cycle on Ralph's own checkout runs
an installed release, so it never runs the files it edits, and 014 §14 ("Dogfooding is one cycle
behind") still holds. Until the first release exists, that cycle runs the copy `install.sh`
installed, which still reads `~/.config/ralph`.

## 4. Documentation

- **`CLAUDE.md` and `AGENTS.md`.** Change both files the same way:
  - **Commands.** Lint is `shellcheck bin/ralph` and `shellcheck test/*.bats test/test_helper.bash`.
  - **Architecture.** Ralph is the single Bash script `bin/ralph`.
  - **Core loop step 2.** `resolve_config` returns `./ralph.yaml`, else the built-in defaults.
  - **Core loop step 4.** The installed default prompt is `$SHARE_DIR/prompts/`.
  - **`init` row.** `--config` copies the shipped template to `./ralph.yaml`.
  - **Sandbox mounts.** List the script and the share directory, both read-only, in place of
    `ralph binary, ralph config dir`.
  - **Installation layout.** Replace the section. Name the `bin/` and `share/ralph/` layout, the
    lookup of §3.2, `RALPH_SHARE_DIR`, and the rule of §3.8 that a cycle on Ralph's own checkout
    runs an installed release, never the working tree. Drop `install.sh`,
    `RALPH_BIN_DIR`, `RALPH_CONFIG_DIR` and `config.yaml` under `~/.config/ralph/`.
  - **Testing conventions.** The mock directory is `RALPH_SHARE_DIR`.
  - **Shell scripting conventions.** All code lives in the single `bin/ralph` script.
  - **Implementation plan contract.** The prompt and template paths are under `share/ralph/`.
- **`README.md`.**
  - Until the channels of the third spec exist, an install is a copy of `bin/` and `share/` under
    one prefix (§3.1), with `bin/ralph` on `PATH`.
  - `yq` is needed only with a `./ralph.yaml`.
  - Rewrite the config file paragraph for two tiers.
  - Replace `RALPH_BIN_DIR` and `RALPH_CONFIG_DIR` in the environment table with
    `RALPH_SHARE_DIR`.
  - Add an "Upgrading from install.sh" section. Its first step runs `ralph sandbox clean` in each
    workspace with a sandbox, before the old binary is removed. Its second step is
    `rm ~/.local/bin/ralph`, because an old copy there can come before a new install on `PATH`. Its
    third step copies a customised `~/.config/ralph/config.yaml` to `./ralph.yaml` in each
    workspace that has none; a workspace with its own `./ralph.yaml` never read the central copy.
    Its fourth step is `rm -rf ~/.config/ralph`.
  - Say to upgrade Ralph while no Ralph run is active in any sandbox (§6).
  - Update the lint command.
- **`docs/sandbox.md`.** The container builds from `share/ralph/container/`. The mount table lists
  the two read-only mounts of §3.7, names their source as the copy under
  `$HOME/.cache/ralph/sandbox/`, and drops `~/.config/ralph`.
- **`docs/meta-repositories.md`.** Replace "Re-run `install.sh`" with "Update Ralph".
- **`share/ralph/templates/config.yaml`.** Replace lines 3 and 8-9. The new comment says Ralph
  reads `./ralph.yaml`, else the built-in defaults, and that `ralph init --config` copies this
  template.
- **`.github/workflows/ci.yml`.** ShellCheck runs on `bin/ralph` and the test files. It no longer
  names `install.sh`.
- **`ralph --help`.** `init --config` copies the shipped template.

## 5. Testing

- **Harness.** `test/test_helper.bash` sets `RALPH` to `bin/ralph` and exports `RALPH_SHARE_DIR`
  in place of `RALPH_CONFIG_DIR`. `ralph_fn` evals the script, so `BASH_SOURCE` does not name the
  script there. The override of §3.2 step 1 keeps those tests independent of the lookup. `setup`
  exports `HOME=$TEST_DIR/home`, created empty, and unsets `RALPH_CONFIG_DIR`. The legacy-warning
  and central-config tests create their paths under that `HOME`.
- **Lookup.**
  - With `RALPH_SHARE_DIR` unset, `bin/ralph` from the checkout finds `share/ralph/prompts/`.
  - Through an absolute symlink, a relative symlink, and a chain of two symlinks in another
    directory, Ralph finds the same share directory.
  - A non-empty `RALPH_SHARE_DIR` beats the lookup.
  - A copy of `bin/` and `share/` under a temporary prefix runs `ralph init --prompts --config`.
- **Read-only.** With the share directory and its contents made read-only, `init`,
  `init --prompts`, `init --config` and a `--dry-run` plan pass, and every file they create is
  writable by its owner.
- **Config.**
  - With no `./ralph.yaml`, the run card says `built-in (no config file)`, and a run with no `yq`
    on `PATH` passes.
  - A file at `$HOME/.config/ralph/config.yaml` changes no setting.
  - `init --config` copies the shipped template, and fails with the share-directory hint when the
    template is missing.
  - The `install.sh` tests in `test/config.bats` and `test/retro.bats`, the `./install.sh` hint
    assertion in `test/init.bats`, and the `(central)` assertions in `test/cards.bats` and
    `test/config.bats` are removed.
  - The drift test of 019 §13 and the shipped-file validation test copy
    `share/ralph/templates/config.yaml` to `./ralph.yaml` in place of the central copy, and assert
    that the run card names `./ralph.yaml (local)`.
- **Preflight.**
  - A stub `getopt` whose `-T` exits 0 stops Ralph with the getopt error and exit 1.
  - With no `getopt` on `PATH`, the error names `none`.
  - A test runs `/bin/bash "$RALPH" version` and expects the bash error and exit 1. It skips with a
    message when `/bin/bash` is 4.4 or later, so it runs on the macOS job.
- **Legacy warning.**
  - Each of the three legacy paths, and a set `RALPH_CONFIG_DIR`, prints the warning once to
    stderr.
  - `version` and `--help` do not print it.
  - A child of `auto` does not print it.
- **Sandbox.**
  - `devcontainer.json` holds both `readonly` mounts of §3.7.
  - With a stub `devcontainer`, the stub records `RALPH_MOUNT_BIN` and `RALPH_MOUNT_SHARE` naming
    the copy under `$HOME/.cache/ralph/sandbox/`, and no `--mount` targets `.config/ralph`.
  - With `ralph` on `PATH` as a wrapper script, the copied script is the real script, not the
    wrapper.
  - A second `ralph sandbox` start from an install at another path leaves the copy equal to the new
    install. The copied script and an unchanged file keep their inode numbers (`ls -i`), and a file
    the new install lacks is gone.
  - A start with an unchanged install writes no file in the copy.

## 6. Accepted risks

- **An upgrade rewrites the script under a running sandbox.** Every sandbox of the user mounts the
  one copy of §3.7, so the first `ralph sandbox` start after an upgrade rewrites the script that
  another workspace's container may be running. Bash reads a script as it runs, so that run can
  fail. `install.sh` had the same risk on every install. The refresh writes only changed files, so
  this happens once per upgrade, and the README tells users to upgrade with no Ralph run active.

- **A customised central config is no longer read.** Ralph has always overwritten the file on
  install, so few users can have kept an edit. §3.6 warns while the file exists, and the README
  says how to move it.
- **An old `~/.local/bin/ralph` can shadow a new install.** The old binary does not know this
  spec, so it cannot warn. The README's upgrade section removes it first.
- **The warning nags until the user deletes the legacy files.** That is the intent. Ralph never
  deletes files it did not create in the current run.
- **Paths in older specs go stale.** Specs are a chronological record. Earlier specs keep naming
  `ralph`, `prompts/` and `install.sh`, and this spec maps the old paths in §3.1.

## 7. Out of scope

- A user-level or XDG config file. A global tier can return later as an additive change.
- Release versioning, archives and the `VERSION` placeholder. The release pipeline spec covers
  them.
- Homebrew, SDKMAN and the Nix flake, and the replacement of `shell.nix`. The channels spec covers
  them.
- Any other change to the contents of a prompt, template or container file than the two `mounts`
  entries of §3.7 and the `config.yaml` header of §4.
