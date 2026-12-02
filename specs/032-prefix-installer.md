---
id: "032"
created: 2026-12-02
area: [config, sandbox]
amends: ["031"]
---

# Prefix Installer

Corrective follow-up to `031-install-layout.md`. Spec 031 deletes `install.sh` and tells a user to
copy `bin/` and `share/` under a prefix and edit `PATH` by hand, then to clean up an old install
in four manual steps. Until the channels of `034-install-channels.md` exist, that is the only way
to install Ralph, and an existing user's habit, `git pull && ./install.sh`, fails with "No such
file".

This spec brings `install.sh` back as a prefix installer for the 031 layout. With its default
prefix, `~/.local`, the script lands where every existing install keeps it, and the shipped files
land in `~/.local/share/ralph`, where 031 §3.2 already looks. The installer also migrates an old
install, so an upgrade is `git pull && ./install.sh` again.

This spec replaces the `install.sh` bullet and the "No dev install exists" paragraph of 031 §3.8,
the legacy warning text of 031 §3.6, the `sandbox clean` clause of 031 §3.7, and the README
bullets of 031 §4 that describe the manual install and the four-step upgrade. The rest of 031
stands.

## 1. Problem

- **The manual install is three commands and a profile edit.** The README's Quick start makes a
  user create `~/.local/opt/ralph`, copy two directories into it, and prepend it to `PATH` in
  their shell profile. Every upgrade repeats the copy.
- **Existing users lose their upgrade path.** `git pull && ./install.sh` fails, and the README
  asks them to run four manual steps, one of which must use the old binary before they delete it.
- **Old sandboxes become orphans.** The new `ralph sandbox clean` finds a container by the
  `ralph.workspace` label (031 §3.7). A container that the old layout created has no such label,
  so no command removes it.

## 2. Rule

- `install.sh` installs the 031 layout under one prefix: `./install.sh [PREFIX]`, default
  `~/.local`.
- It migrates an install from before 031, removing only what a past `install.sh` wrote.
- `ralph sandbox clean` also removes the workspace's container from the old layout.
- `bin/ralph` never runs `install.sh`, and the two share no code.

## 3. Behaviour

### 3.1 Command

```
./install.sh [PREFIX]
./install.sh --help
```

- `install.sh` sits at the repository root, and in every release archive of
  `033-release-pipeline.md`. It installs the `bin/` and `share/` beside it, from any working
  directory.
- `PREFIX` defaults to `$HOME/.local`. A relative `PREFIX` resolves against the working
  directory.
- `--help` prints the usage and exits 0. Any other option, or a second argument, prints an
  `Error:` line and the usage to stderr and exits 1.
- `install.sh` runs under bash 3.2, so macOS `/bin/bash` can run it before Homebrew's bash is
  installed.
- When `RALPH_BIN_DIR` or `RALPH_CONFIG_DIR` is set, `install.sh` prints a warning that it ignores
  them and that `PREFIX` replaces `RALPH_BIN_DIR`.

### 3.2 What it installs

- `PREFIX/bin/ralph`, executable, replacing a file or a symlink at that path.
- `PREFIX/share/ralph/`, which after the run holds exactly the source's `share/ralph/`. A file the
  new release no longer ships is gone.
- Nothing else under `PREFIX`.

On success it prints two lines, then any warning of §3.3:

```
Installed ralph <version> to <PREFIX>/bin/ralph
Shipped files: <PREFIX>/share/ralph
```

`<version>` is what the installed `ralph version` prints.

When it cannot finish, for example because `PREFIX` is not writable, it prints an `Error:` line
to stderr, exits 1, and leaves the previous install at `PREFIX` working.

### 3.3 Checks

After installing, `install.sh` prints one warning for each of these, and still exits 0:

- `PREFIX/bin` is not on `PATH`. The warning gives the `export PATH=…` line to add to a shell
  profile.
- The first `bash` on `PATH` is older than 4.4, or the first `getopt` is not GNU `getopt`. The
  warning gives the macOS fix of 031 §3.5.
- `yq` is missing or is not mikefarah `yq` v4. The warning says Ralph needs it only with a
  `./ralph.yaml`.
- The `devcontainer` CLI is missing. The warning says `ralph sandbox` needs it.

### 3.4 Migration

A past `install.sh` wrote these paths under `$HOME/.config/ralph/`: `prompts/`, `templates/`,
`container/`, `skills/commit/` and `config.yaml`. On every run, `install.sh`:

- removes `prompts/`, `templates/`, `container/` and `skills/commit/`, and then `skills/` when it
  is empty;
- removes `config.yaml` when its content equals a version of `config.yaml` or
  `templates/config.yaml` on `main` before this spec, because that is a file a past `install.sh`
  wrote and the user never changed;
- keeps any other `config.yaml`, and prints that Ralph no longer reads it and that its settings
  belong in `./ralph.yaml` in each workspace that has none;
- removes `$HOME/.config/ralph/` when it is empty afterwards;
- prints one `Removed: <path>` line for each path it removes;
- keeps every other path, does nothing when `$HOME/.config/ralph/` is absent, and does nothing
  when `HOME` is unset or names a missing directory, as in a package build.

It then counts the containers whose devcontainer config label names
`$HOME/.config/ralph/container/devcontainer.json`. When `docker` is on `PATH` and the count is not
0, it prints:

```
<count> sandbox containers from the old layout remain; run 'ralph sandbox clean' in each workspace.
```

`install.sh` never removes a container.

### 3.5 `ralph sandbox clean`

This replaces the `sandbox clean` clause of 031 §3.7. `ralph sandbox clean` removes every
container with the `ralph.workspace` label for the workspace, and also every container whose
labels name the workspace folder and `$HOME/.config/ralph/container/devcontainer.json`. It prints
`Removed sandbox container for <workspace>` when it removed at least one, and
`No sandbox container found for <workspace>` otherwise.

### 3.6 Legacy warning

This replaces the warning text of 031 §3.6. The conditions and the rest of 031 §3.6 stand.

```
Warning: ralph no longer reads ~/.config/ralph or RALPH_CONFIG_DIR, which an older install set up.
Run ./install.sh from a Ralph checkout to clean up, or see the README.
```

### 3.7 Installs from a checkout

This replaces the "No dev install exists" paragraph of 031 §3.8. `install.sh` copies the tree, so
an install from a checkout is a snapshot, and nothing runs from the working tree. A cycle on
Ralph's own checkout still runs an installed copy, never the files it edits, and 014 §14
("Dogfooding is one cycle behind") still holds.

## 4. Documentation

- **`README.md`.**
  - The Quick start installs with `git clone git@github.com:marc0der/ralph.git && cd ralph &&
    ./install.sh`. It no longer mentions `~/.local/opt` or editing `PATH`, except through the
    warning of §3.3.
  - The "Upgrading from install.sh" section becomes "Upgrading": `git pull && ./install.sh`. It
    lists what §3.4 migrates, says to run `ralph sandbox clean` in each workspace that §3.4 counts,
    and keeps the 031 advice to upgrade while no Ralph run is active.
  - The environment table names the `PREFIX` argument where it named `RALPH_BIN_DIR`.
- **`AGENTS.md`.** The map lists `install.sh`, and the verify command lints it.
- **`rules/shell.md`.** A note under the title says `install.sh` is a separate installer that
  runs under bash 3.2 and shares no code with `bin/ralph`, so RULE-001 and RULE-004 do not cover
  it.
- **`.github/workflows/ci.yml`.** ShellCheck runs on `install.sh` too.

## 5. Testing

Every test runs `install.sh` with a temporary `PREFIX` and the empty `HOME` of 031 §5.

- **Install.**
  - A fresh install creates an executable `PREFIX/bin/ralph` and `PREFIX/share/ralph/`, and
    `PREFIX/bin/ralph init --prompts --config` in a temporary workspace passes with
    `RALPH_SHARE_DIR` unset.
  - With no argument, the prefix is `$HOME/.local`.
  - A second install over an existing one, and over a symlink at `PREFIX/bin/ralph`, passes. A
    file under `PREFIX/share/ralph/` that the source lacks is gone afterwards.
  - Run from another working directory, `install.sh` installs the tree beside itself.
  - The output names the version that the installed `ralph version` prints.
- **Errors.** An unknown option and a second argument each exit 1 with an `Error:` line. With the
  parent of `PREFIX/share/ralph/` made read-only, the run exits 1 and the previous install still
  passes `ralph version` and `ralph init --prompts`.
- **Checks.** With `PREFIX/bin` off `PATH` the warning names the `export` line, and with it on
  `PATH` there is no such warning. A `getopt` stub whose `-T` exits 0 gives the getopt warning,
  with exit 0. A missing `yq` and a missing `devcontainer` each give their warning.
- **bash 3.2.** A test runs `/bin/bash install.sh` with a temporary `PREFIX` and expects exit 0.
  It skips with a message when `/bin/bash` is 4.4 or later, so it runs on the macOS job.
- **Migration.**
  - Each of `prompts/`, `templates/`, `container/` and `skills/commit/` is removed, with a
    `Removed:` line.
  - A `config.yaml` equal to the shipped template on `main` before this spec is removed. A changed
    `config.yaml` stays, and the output says where its settings belong.
  - Another file under `$HOME/.config/ralph/` stays, and so does the directory.
  - With no `$HOME/.config/ralph/`, the output has no `Removed:` line.
  - With `HOME` naming a missing directory, the install still passes.
  - With a stub `docker` that lists two old-layout containers, the output gives the count of 2.
    With no `docker` on `PATH`, there is no such line.
- **`sandbox clean`.** With a stub `docker`, `ralph sandbox clean` removes both a
  `ralph.workspace` container and an old-layout container for the workspace, and not an old-layout
  container for another workspace.
- **Legacy warning.** The tests of 031 §5 match the text of §3.6.

## 6. Accepted risks

- **Two scripts.** `install.sh` is shell code outside `bin/ralph`. It is short, it never runs
  inside a Ralph run, and the suite runs it directly, so `ralph_fn` not seeing it costs nothing.
- **A whole legacy directory goes.** §3.4 removes `prompts/`, `templates/` and `container/`
  whole. A past install overwrote every file there on each run, so an edit there never survived an
  upgrade anyway.
- **A host run during an install.** A `ralph` command that runs on the host while `install.sh`
  replaces `PREFIX/share/ralph/` can read a half-written directory. A sandbox is safe, because it
  mounts the copy of 031 §3.7.

## 7. Out of scope

- An uninstall command.
- A `curl | bash` bootstrap that downloads a release.
- Release archives and versions, in `033-release-pipeline.md`.
- Homebrew, SDKMAN and the Nix flake, in `034-install-channels.md`.
