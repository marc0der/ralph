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
prefix, `~/.local`, the script lands where an install with the default paths keeps it, and the
shipped files land in `~/.local/share/ralph`, where 031 §3.2 already looks. The installer also
migrates an old install, so an upgrade is `git pull && ./install.sh` again.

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

- `install.sh` sits at the repository root. It installs the `bin/` and `share/` beside it, from
  any working directory.
- `PREFIX` defaults to `$HOME/.local`. With no `PREFIX` argument and `HOME` unset or empty,
  `install.sh` prints an `Error:` line that asks for a `PREFIX` and exits 1 before writing
  anything. A relative `PREFIX` resolves against the working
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

`<version>` is the installed copy's version — the text after `ralph ` in what `ralph version`
prints, for example `0.1.0`. The line prints even when the first `bash` on `PATH` is older than
4.4.

When it cannot finish, for example because `PREFIX` is not writable, it prints an `Error:` line
to stderr, exits 1, and leaves `PREFIX/bin/ralph` and every file under `PREFIX/share/ralph/` as
they were before the run.

### 3.3 Checks

After installing, `install.sh` prints one warning for each of these, and still exits 0:

- `PREFIX/bin` is not on `PATH`. The warning gives the `export PATH=…` line to add to a shell
  profile.
- The first `bash` on `PATH` is older than 4.4, or the first `getopt` is not GNU `getopt`. The
  warning gives the macOS fix of 031 §3.5.
- `yq` is missing or is not mikefarah `yq` v4. The warning says Ralph needs it only with a
  `./ralph.yaml`.
- The `devcontainer` CLI is missing. The warning says `ralph sandbox` needs it.
- The first `ralph` on `PATH` is not `PREFIX/bin/ralph`. The warning names that file and says to
  delete it when it is an install from before 031.

### 3.4 Migration

A past `install.sh` wrote these paths under `$HOME/.config/ralph/`: `prompts/`, `templates/`,
`container/`, `skills/commit/` and `config.yaml`.

When `docker` lists a running container whose devcontainer config label names
`$HOME/.config/ralph/container/devcontainer.json`, `install.sh` removes nothing under
`$HOME/.config/ralph/`, prints that an old-layout sandbox is running, and says to run it again once
that sandbox stops.

After a successful install, and only then, `install.sh`:

- removes `prompts/plan.md`, `prompts/build.md`, `prompts/review.md`, `prompts/retro.md`,
  `templates/PROGRESS.md`, `templates/IMPLEMENTATION_PLAN.md`, `container/Dockerfile`,
  `container/devcontainer.json` and `skills/commit/SKILL.md`; then removes each of `prompts/`,
  `templates/`, `container/`, `skills/commit/` and `skills/` that is left empty, and prints
  `Kept: <path>` for any other file in them;
- removes `config.yaml` when its content equals a version of `config.yaml` or
  `templates/config.yaml` on `main` before this spec, because that is a file a past `install.sh`
  wrote and the user never changed;
- keeps any other `config.yaml`, and prints that Ralph no longer reads it and that its settings
  belong in `./ralph.yaml` in each workspace that has none, and that the warning stops once the
  file is deleted;
- removes `$HOME/.config/ralph/` when it is empty afterwards;
- prints one `Removed: <path>` line for each path it removes;
- keeps every other path, does nothing when `$HOME/.config/ralph/` is absent, and does nothing
  when `HOME` is unset or names a missing directory, as in a package build.

A run that exits 1, and a `--help` run, change nothing under `$HOME/.config/ralph/`. When a
removal fails, `install.sh` prints a `Warning:` line naming the path and still exits 0.

It then counts the containers whose devcontainer config label names
`$HOME/.config/ralph/container/devcontainer.json`. When `docker` is on `PATH`, lists containers
successfully, and the count is not 0, it prints:

```
Old sandbox container for <workspace folder>: run 'ralph sandbox clean' there, or 'docker rm -f <container id>' if the folder is gone.
```

When `docker` fails, `install.sh` prints `Warning: could not list sandbox containers` and still
exits 0.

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
Remove them; ./install.sh from a Ralph checkout removes what it once wrote. To keep custom settings, copy config.yaml to ./ralph.yaml where none exists. See the README.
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
  - The environment table is unchanged. The Troubleshooting entry for `ralph: command not found`
    says to add the `export PATH=…` line that install.sh printed to the shell profile. The
    Development section lints `install.sh`.
- **`AGENTS.md`.** The map lists `install.sh`, and the verify command lints it.
- **`rules/shell.md`.** A note under the title says `install.sh` is a separate installer that
  runs under bash 3.2 and shares no code with `bin/ralph`, so only RULE-003 and RULE-005 apply to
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
  parent of `PREFIX/share/ralph/` made read-only, the run exits 1, `PREFIX/bin/ralph` and
  `PREFIX/share/ralph/` match the previous install byte for byte, and the previous install still
  passes `ralph version` and `ralph init --prompts`.
- **Checks.** With `PREFIX/bin` off `PATH` the warning names the `export` line, and with it on
  `PATH` there is no such warning. A `getopt` stub whose `-T` exits 0 gives the getopt warning,
  with exit 0. A missing `yq` and a missing `devcontainer` each give their warning. With another
  `ralph` earlier on `PATH`, the warning names it.
- **bash 3.2.** A test runs `/bin/bash install.sh` with a temporary `PREFIX` and expects exit 0.
  It skips with a message when `/bin/bash` is 4.4 or later, so it runs on the macOS job. With
  `/bin` first on `PATH`, the run prints both success lines and the bash warning, and exits 0.
- **Migration.**
  - Each of `prompts/`, `templates/`, `container/` and `skills/commit/` is removed, with a
    `Removed:` line.
  - A `config.yaml` equal to the shipped template on `main` before this spec is removed. A changed
    `config.yaml` stays, and the output says where its settings belong.
  - Another file under `$HOME/.config/ralph/` stays, and so does the directory.
  - With no `$HOME/.config/ralph/`, the output has no `Removed:` line.
  - With `HOME` naming a missing directory, the install still passes.
  - A run that exits 1 and a `--help` run leave `$HOME/.config/ralph/` unchanged.
  - A legacy file that cannot be removed gives a `Warning:` line naming it, and the run exits 0.
  - With a stub `docker` that lists two old-layout containers, the output has one
    `Old sandbox container for` line for each, naming its folder and container id.
    With no `docker` on `PATH`, there is no such line. With a stub `docker` that exits 1, the
    output has the `could not list` warning and the run exits 0.
- **`sandbox clean`.** With a stub `docker`, `ralph sandbox clean` removes both a
  `ralph.workspace` container and an old-layout container for the workspace, and not an old-layout
  container for another workspace.
- **Legacy warning.** The tests of 031 §5 match the text of §3.6.
- **Other behaviours.** `--help` exits 0 with the usage. A relative `PREFIX` installs under the
  working directory. A set `RALPH_BIN_DIR` or `RALPH_CONFIG_DIR` gives its warning. A stub `bash`
  that reports 3.2 gives the bash warning, and a stub `yq` that is not mikefarah gives the `yq`
  warning. With `HOME` unset and a `PREFIX` given, the install passes. A migration that removes
  every file also removes `$HOME/.config/ralph/`. After an install over a symlink,
  `PREFIX/bin/ralph` is a regular file and the old link target is unchanged. Only `bin/ralph` and
  `share/ralph/` exist under `PREFIX`.

## 6. Accepted risks

- **Two scripts.** `install.sh` is shell code outside `bin/ralph`. It is short, it never runs
  inside a Ralph run, and the suite runs it directly, so `ralph_fn` not seeing it costs nothing.
- **A host run during an install.** A `ralph` command that runs on the host while `install.sh`
  replaces `PREFIX/share/ralph/` can find `PREFIX/share/ralph/` absent for a moment. A sandbox
  this layout created is safe, because it mounts the copy of 031 §3.7. A sandbox the old layout
  created mounts `~/.local/bin/ralph` and `~/.config/ralph` themselves.
- **Custom paths.** An install made with `RALPH_CONFIG_DIR` or `RALPH_BIN_DIR` is not migrated,
  and its sandboxes match neither §3.4 nor §3.5. The README gives the
  `docker ps -a --filter label=devcontainer.config_file=…` and `docker rm -f` commands that remove
  them.

## 7. Out of scope

- An uninstall command.
- A `curl | bash` bootstrap that downloads a release.
- Release archives and versions, in `033-release-pipeline.md`.
- Homebrew, SDKMAN and the Nix flake, in `034-install-channels.md`.
