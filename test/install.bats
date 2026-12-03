#!/usr/bin/env bats

load test_helper

# The installer of specs/032-prefix-installer.md.

setup_file() {
    CHECKOUT="$(cd "$BATS_TEST_DIRNAME/.." && pwd -P)"
    INSTALL="$CHECKOUT/install.sh"
    export CHECKOUT INSTALL
}

IGNORE_WARNING="Warning: install.sh ignores RALPH_BIN_DIR and RALPH_CONFIG_DIR; PREFIX replaces RALPH_BIN_DIR."
USAGE=$'Usage: ./install.sh [PREFIX]\n       ./install.sh --help'
YQ_WARNING="Warning: yq is missing or is not mikefarah yq v4 (https://github.com/mikefarah/yq); ralph needs it only with a ./ralph.yaml."
DEVCONTAINER_WARNING="Warning: the devcontainer CLI is not on PATH; ralph sandbox needs it."

# Helper: run install.sh with a stub docker first on PATH, so no test reaches the host's docker.
# INSTALL_BASH names another bash to run it with.
run_install() {
    local run_flag=""
    if [[ "${1:-}" == "--separate-stderr" ]]; then
        run_flag="$1"
        shift
    fi
    mkdir -p "$TEST_DIR/docker-bin"
    cat > "$TEST_DIR/docker-bin/docker" <<STUB
#!/bin/sh
if [ -e "$TEST_DIR/docker-ps" ]; then
    cat "$TEST_DIR/docker-ps"
fi
if [ -e "$TEST_DIR/docker-fails" ]; then
    exit 1
fi
STUB
    chmod +x "$TEST_DIR/docker-bin/docker"
    PATH="$TEST_DIR/docker-bin:$PATH" run ${run_flag:+"$run_flag"} "${INSTALL_BASH:-$BASH}" "$INSTALL" "$@"
}

# Helper: assert that text $2 holds both success lines of an install under prefix $1.
assert_success_lines() {
    local prefix="$1" text="$2" version
    version="$("$prefix/bin/ralph" version)"
    [[ "$version" == "ralph "?* ]]
    grep -qxF "Installed ralph ${version#ralph } to $prefix/bin/ralph" <<< "$text"
    grep -qxF "Shipped files: $prefix/share/ralph" <<< "$text"
}

# Helper: put a bash on PATH whose --version prints the given line.
create_fake_bash() {
    mkdir -p "$TEST_DIR/bin"
    printf '#!/bin/sh\necho "%s"\n' "$1" > "$TEST_DIR/bin/bash"
    chmod +x "$TEST_DIR/bin/bash"
}

create_stub_command() {
    mkdir -p "$TEST_DIR/bin"
    printf '#!/bin/sh\nexit %s\n' "${2:-0}" > "$TEST_DIR/bin/$1"
    chmod +x "$TEST_DIR/bin/$1"
}

# Helper: put an mv on PATH that fails a rename onto $1/bin/ralph and runs the real mv otherwise.
# While $TEST_DIR/mv-fails-old exists, it also fails a rename of a path that ends in /old.
# While $TEST_DIR/mv-fails-share exists, it also fails a rename of a path that ends in /new.
create_failing_mv() {
    local script_target="$1/bin/ralph"
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/mv" <<STUB
#!/bin/sh
for last; do :; done
if [ "\$last" = "$script_target" ]; then
    exit 1
fi
if [ -e "$TEST_DIR/mv-fails-old" ]; then
    case "\$1" in
        */old) exit 1 ;;
    esac
fi
if [ -e "$TEST_DIR/mv-fails-share" ]; then
    case "\$1" in
        */new) exit 1 ;;
    esac
fi
exec "$(command -v mv)" "\$@"
STUB
    chmod +x "$TEST_DIR/bin/mv"
}

# Helper: put a docker on PATH that lists one running container, and logs each call to
# $TEST_DIR/docker-calls as one line with every argument in angle brackets.
create_logging_docker() {
    mkdir -p "$TEST_DIR/bin"
    cat > "$TEST_DIR/bin/docker" <<STUB
#!/bin/sh
printf '<%s>' "\$@" >> "$TEST_DIR/docker-calls"
printf '\n' >> "$TEST_DIR/docker-calls"
printf 'aaa111\trunning\t%s\n' "$TEST_DIR/first"
STUB
    chmod +x "$TEST_DIR/bin/docker"
}

# Helper: write every path a past install.sh wrote under $HOME/.config/ralph, with a shipped
# config.yaml.
seed_legacy() {
    local legacy_dir="$HOME/.config/ralph" name
    for name in prompts/plan.md prompts/build.md prompts/review.md prompts/retro.md \
        templates/PROGRESS.md templates/IMPLEMENTATION_PLAN.md \
        container/Dockerfile container/devcontainer.json skills/commit/SKILL.md; do
        mkdir -p "$legacy_dir/${name%/*}"
        echo "shipped" > "$legacy_dir/$name"
    done
    cp "$CHECKOUT/test/fixtures/legacy-config.yaml" "$legacy_dir/config.yaml"
}

@test "a fresh install creates an executable bin/ralph that runs init --prompts --config" {
    unset RALPH_SHARE_DIR
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
    run "$TEST_DIR/prefix/bin/ralph" init --prompts --config
    [[ "$status" -eq 0 ]]
    cmp PROMPT_plan.md "$CHECKOUT/share/ralph/prompts/plan.md"
    cmp ralph.yaml "$CHECKOUT/share/ralph/templates/config.yaml"
}

@test "install detail: bin/ralph gets mode 755" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$(ls -l "$TEST_DIR/prefix/bin/ralph")" == "-rwxr-xr-x"* ]]
}

@test "with no argument install.sh installs to HOME/.local" {
    run_install
    [[ "$status" -eq 0 ]]
    [[ -x "$HOME/.local/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$HOME/.local/share/ralph"
}

@test "a reinstall deletes an extra share file and replaces a bin/ralph symlink, not its target" {
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "stale" > "$prefix/share/ralph/prompts/stale.md"
    echo "link target" > "$TEST_DIR/target"
    ln -sf "$TEST_DIR/target" "$prefix/bin/ralph"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$prefix/share/ralph/prompts/stale.md" ]]
    [[ ! -L "$prefix/bin/ralph" ]]
    cmp "$prefix/bin/ralph" "$CHECKOUT/bin/ralph"
    [[ "$(cat "$TEST_DIR/target")" == "link target" ]]
}

@test "install.sh run from another directory installs the tree beside itself" {
    mkdir -p "$TEST_DIR/other/bin" "$TEST_DIR/other/share/ralph"
    echo "decoy" > "$TEST_DIR/other/bin/ralph"
    echo "decoy" > "$TEST_DIR/other/share/ralph/decoy"
    cd "$TEST_DIR/other"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    cmp "$TEST_DIR/prefix/bin/ralph" "$CHECKOUT/bin/ralph"
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
}

@test "the success lines name the installed ralph version and both paths" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    assert_success_lines "$TEST_DIR/prefix" "$output"
}

@test "an install writes only bin/ralph and share/ralph under the prefix" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    local listing
    listing="$(cd "$TEST_DIR/prefix" && find . -mindepth 1 -maxdepth 2 | LC_ALL=C sort)"
    [[ "$listing" == "$(printf '%s\n' ./bin ./bin/ralph ./share ./share/ralph)" ]]
}

@test "an unknown option exits 1 with an Error line and the usage on stderr" {
    run_install --separate-stderr --bogus
    [[ "$status" -eq 1 ]]
    [[ -z "$output" ]]
    [[ "$stderr" == "Error: unknown option: --bogus"$'\n'"$USAGE" ]]
    [[ ! -e "$TEST_DIR/--bogus" ]]
}

@test "option parsing rejects a second argument with an Error line and installs nothing" {
    run_install --separate-stderr "$TEST_DIR/first" "$TEST_DIR/second"
    [[ "$status" -eq 1 ]]
    [[ -z "$output" ]]
    [[ "$stderr" == "Error: unexpected argument: $TEST_DIR/second"$'\n'"$USAGE" ]]
    [[ ! -e "$TEST_DIR/first" ]]
    [[ ! -e "$TEST_DIR/second" ]]
}

@test "option --help prints the usage and exits 0" {
    run_install --separate-stderr --help
    [[ "$status" -eq 0 ]]
    [[ "$output" == "$USAGE" ]]
    [[ -z "$stderr" ]]
}

@test "option PREFIX as a relative path installs under the working directory" {
    mkdir "$TEST_DIR/work"
    cd "$TEST_DIR/work"
    run_install relative/prefix
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/work/relative/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/work/relative/prefix/share/ralph"
    grep -qxF "Shipped files: $PWD/relative/prefix/share/ralph" <<< "$output"
}

@test "install detail: a PREFIX with a trailing slash names paths without a double slash" {
    run_install "$TEST_DIR/prefix/"
    [[ "$status" -eq 0 ]]
    assert_success_lines "$TEST_DIR/prefix" "$output"
}

@test "option variable RALPH_BIN_DIR is ignored with a warning" {
    unset RALPH_CONFIG_DIR
    RALPH_BIN_DIR="$TEST_DIR/old-bin" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$IGNORE_WARNING" <<< "$stderr"
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    [[ ! -e "$TEST_DIR/old-bin" ]]
}

@test "option variable RALPH_CONFIG_DIR is ignored with a warning" {
    unset RALPH_BIN_DIR
    RALPH_CONFIG_DIR="$TEST_DIR/old-config" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$IGNORE_WARNING" <<< "$stderr"
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    [[ ! -e "$TEST_DIR/old-config" ]]
}

@test "option variables that are empty give no ignore warning" {
    RALPH_BIN_DIR="" RALPH_CONFIG_DIR="" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"$IGNORE_WARNING"* ]]
}

@test "option PREFIX omitted with HOME unset or empty exits 1 and asks for it" {
    unset HOME
    run_install --separate-stderr
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == "Error: "*"pass a PREFIX"* ]]
    HOME="" run_install --separate-stderr
    [[ "$status" -eq 1 ]]
    [[ "$stderr" == "Error: "*"pass a PREFIX"* ]]
}

@test "option PREFIX given with HOME unset installs" {
    unset HOME
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
}

@test "a failed install keeps the old install" {
    [[ "$(id -u)" -ne 0 ]] || skip "root writes into a read-only directory"
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "# marker" >> "$prefix/bin/ralph"
    cp -R "$prefix" "$TEST_DIR/snapshot"
    chmod a-w "$prefix/share"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -q '^Error: ' <<< "$stderr"
    diff -r "$TEST_DIR/snapshot" "$prefix"
    unset RALPH_SHARE_DIR
    run "$prefix/bin/ralph" version
    [[ "$status" -eq 0 ]]
    run "$prefix/bin/ralph" init --prompts
    [[ "$status" -eq 0 ]]
}

@test "restore after a failed script rename leaves the previous install unchanged" {
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "previous" > "$prefix/share/ralph/marker"
    cp -R "$prefix" "$TEST_DIR/snapshot"
    create_failing_mv "$prefix"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not write $prefix/bin/ralph" <<< "$stderr"
    diff -r "$TEST_DIR/snapshot" "$prefix"
}

@test "a failed restore keeps the previous share in staging and says where" {
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "previous" > "$prefix/share/ralph/marker"
    create_failing_mv "$prefix"
    touch "$TEST_DIR/mv-fails-old"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    local kept=("$prefix"/share/.ralph.*/old)
    grep -qxF "Error: could not restore $prefix/share/ralph; the previous files are in ${kept[0]}" <<< "$stderr"
    [[ "$(cat "${kept[0]}/marker")" == "previous" ]]
}

@test "an install failure keeps every legacy file under HOME/.config/ralph" {
    [[ "$(id -u)" -ne 0 ]] || skip "root writes into a read-only directory"
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    seed_legacy
    cp -R "$HOME/.config/ralph" "$TEST_DIR/legacy-snapshot"
    chmod a-w "$prefix/share"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    diff -r "$TEST_DIR/legacy-snapshot" "$HOME/.config/ralph"
}

@test "a share rename failure keeps the previous install unchanged" {
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    echo "previous" > "$prefix/share/ralph/marker"
    cp -R "$prefix" "$TEST_DIR/snapshot"
    create_failing_mv "$prefix"
    touch "$TEST_DIR/mv-fails-share"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not write $prefix/share/ralph" <<< "$stderr"
    diff -r "$TEST_DIR/snapshot" "$prefix"
}

@test "undo of a failed script rename in a fresh PREFIX leaves no share/ralph" {
    local prefix="$TEST_DIR/prefix"
    create_failing_mv "$prefix"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not write $prefix/bin/ralph" <<< "$stderr"
    [[ ! -e "$prefix/share/ralph" ]]
}

@test "undo of a failed script rename keeps a bin/ralph link to a directory" {
    local prefix="$TEST_DIR/prefix"
    mkdir -p "$prefix/bin" "$TEST_DIR/linked"
    ln -s ../../linked "$prefix/bin/ralph"
    create_failing_mv "$prefix"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not write $prefix/bin/ralph" <<< "$stderr"
    [[ -L "$prefix/bin/ralph" ]]
    [[ "$(readlink "$prefix/bin/ralph")" == "../../linked" ]]
}

@test "a failed removal of a bin/ralph directory link adds nothing to that directory" {
    local prefix="$TEST_DIR/prefix"
    mkdir -p "$prefix/bin" "$TEST_DIR/linked"
    ln -s ../../linked "$prefix/bin/ralph"
    create_stub_command rm 1
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not remove $prefix/bin/ralph" <<< "$stderr"
    [[ -z "$(ls -A "$TEST_DIR/linked")" ]]
}

@test "a bin/ralph link that cannot be recreated is named, and the staging files still go" {
    local prefix="$TEST_DIR/prefix"
    mkdir -p "$prefix/bin" "$TEST_DIR/linked"
    ln -s ../../linked "$prefix/bin/ralph"
    create_failing_mv "$prefix"
    create_stub_command ln 1
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: could not restore the link $prefix/bin/ralph to ../../linked" <<< "$stderr"
    [[ -z "$(find "$prefix" -name '.ralph.*')" ]]
}

@test "copy edge case of a directory at bin/ralph exits 1 and creates no share" {
    local prefix="$TEST_DIR/prefix"
    mkdir -p "$prefix/bin/ralph"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: $prefix/bin/ralph is a directory" <<< "$stderr"
    [[ ! -e "$prefix/share" ]]
}

@test "copy edge case of a bin/ralph link to a directory leaves a file and an empty directory" {
    local prefix="$TEST_DIR/prefix"
    mkdir -p "$prefix/bin" "$TEST_DIR/linked"
    ln -s "$TEST_DIR/linked" "$prefix/bin/ralph"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    [[ -f "$prefix/bin/ralph" && ! -L "$prefix/bin/ralph" ]]
    cmp "$prefix/bin/ralph" "$CHECKOUT/bin/ralph"
    [[ -d "$TEST_DIR/linked" ]]
    [[ -z "$(ls -A "$TEST_DIR/linked")" ]]
}

@test "copy edge case of an old share that cannot be deleted warns and exits 0" {
    [[ "$(id -u)" -ne 0 ]] || skip "root deletes files from a read-only directory"
    local prefix="$TEST_DIR/prefix"
    run_install "$prefix"
    [[ "$status" -eq 0 ]]
    chmod a-w "$prefix/share/ralph/prompts"
    run_install --separate-stderr "$prefix"
    chmod -R u+w "$prefix/share"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" == *"Warning: could not delete $prefix/share/.ralph."* ]]
    assert_success_lines "$prefix" "$output"
    diff -r "$CHECKOUT/share/ralph" "$prefix/share/ralph"
}

@test "install.sh run from its own checkout at HOME/.local/share/ralph exits 1 and keeps it" {
    local copy="$HOME/.local/share/ralph" source_dir
    mkdir -p "$copy"
    cp -R "$CHECKOUT/bin" "$CHECKOUT/share" "$CHECKOUT/install.sh" "$copy/"
    echo "mine" > "$copy/notes"
    source_dir="$(cd -P "$copy" && pwd)"
    INSTALL="$copy/install.sh" run_install --separate-stderr
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: $copy holds $source_dir, the checkout install.sh runs from; run install.sh from a checkout outside it" <<< "$stderr"
    [[ -f "$copy/notes" && -f "$copy/install.sh" ]]
    [[ ! -e "$HOME/.local/bin" ]]
}

@test "install.sh into a PREFIX with a linked bin exits 1 and names the link target" {
    local prefix="$TEST_DIR/prefix" dotfiles
    mkdir -p "$TEST_DIR/dotfiles/bin" "$prefix"
    ln -s "$TEST_DIR/dotfiles/bin" "$prefix/bin"
    dotfiles="$(cd -P "$TEST_DIR/dotfiles" && pwd)"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 1 ]]
    grep -qxF "Error: $prefix/bin links into $dotfiles, so ralph could not find its shipped files; pass $dotfiles as PREFIX" <<< "$stderr"
    [[ ! -e "$prefix/share" ]]
    [[ -z "$(ls -A "$TEST_DIR/dotfiles/bin")" ]]
}

@test "a PREFIX/bin off PATH gives the export PATH warning" {
    local prefix="$TEST_DIR/prefix"
    run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: $prefix/bin is not on PATH; add this line to your shell profile:" <<< "$stderr"
    grep -qxF "export PATH=\"$prefix/bin:\$PATH\"" <<< "$stderr"
}

@test "a PREFIX/bin that ends PATH gives no export PATH warning" {
    local prefix="$TEST_DIR/prefix"
    PATH="$PATH:$prefix/bin" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"is not on PATH; add this line"* ]]
    [[ "$stderr" != *"export PATH="* ]]
}

@test "a PATH entry with a trailing slash that names PREFIX/bin gives no export PATH warning" {
    local prefix="$TEST_DIR/prefix"
    PATH="$prefix/bin/:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"is not on PATH"* ]]
}

@test "a getopt whose -T exits 0 gives the getopt warning and exit 0" {
    create_bsd_getopt
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: ralph needs GNU getopt (util-linux); $TEST_DIR/bin/getopt is not." <<< "$stderr"
    grep -qxF "On macOS: brew install gnu-getopt, then put \"\$(brew --prefix gnu-getopt)/bin\" first on PATH." <<< "$stderr"
}

@test "a getopt whose -T exits 4 gives no getopt warning" {
    create_stub_command getopt 4
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"ralph needs GNU getopt"* ]]
}

@test "no getopt on PATH names none in the getopt warning" {
    local no_getopt_path
    no_getopt_path=$(path_hiding getopt)
    PATH="${no_getopt_path%:}" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: ralph needs GNU getopt (util-linux); none is not." <<< "$stderr"
}

@test "a bash that reports 3.2 gives the bash warning after both success lines" {
    local prefix="$TEST_DIR/prefix"
    create_fake_bash "GNU bash, version 3.2.57(1)-release"
    PATH="$TEST_DIR/bin:$PATH" run_install "$prefix"
    [[ "$status" -eq 0 ]]
    assert_success_lines "$prefix" "$output"
    local warning="Warning: ralph needs bash 4.4 or later; the first bash on PATH is 3.2."
    grep -qxF "$warning" <<< "$output"
    grep -qxF "On macOS: brew install bash, then put Homebrew's bin first on PATH." <<< "$output"
    local shipped_line warning_line
    shipped_line="$(grep -nxF "Shipped files: $prefix/share/ralph" <<< "$output" | cut -d: -f1)"
    warning_line="$(grep -nxF "$warning" <<< "$output" | cut -d: -f1)"
    [[ "$warning_line" -gt "$shipped_line" ]]
}

@test "the bash warning covers 4.3 and an unreadable version, and not 4.4 or 5.0" {
    local version
    for version in 4.4 5.0; do
        create_fake_bash "GNU bash, version $version.0(1)-release"
        PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
        [[ "$status" -eq 0 ]]
        [[ "$stderr" != *"ralph needs bash"* ]]
    done
    create_fake_bash "GNU bash, version 4.3.48(1)-release"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: ralph needs bash 4.4 or later; the first bash on PATH is 4.3." <<< "$stderr"
    create_fake_bash "not a version line"
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: ralph needs bash 4.4 or later; the first bash on PATH is of unknown version." <<< "$stderr"
}

@test "/bin/bash older than 4.4 installs, and first on PATH gets the bash warning" {
    require_old_bin_bash_or_skip
    local prefix="$TEST_DIR/prefix"
    INSTALL_BASH=/bin/bash run_install "$prefix"
    [[ "$status" -eq 0 ]]
    PATH="/bin:$PATH" INSTALL_BASH=/bin/bash run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    assert_success_lines "$prefix" "$output"
    grep -qxF "Warning: ralph needs bash 4.4 or later; the first bash on PATH is $BIN_BASH_RELEASE." <<< "$stderr"
}

@test "a missing yq warns that ralph needs it only with a ralph.yaml" {
    local no_yq_path
    no_yq_path=$(path_hiding yq)
    PATH="${no_yq_path%:}" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$YQ_WARNING" <<< "$stderr"
}

@test "a yq that is not mikefarah v4 warns, and mikefarah v4 does not" {
    local version_line
    for version_line in "yq 3.4.3" "yq version 4.0.0" "yq (https://github.com/mikefarah/yq/) version v3.4.1"; do
        create_fake_yq "$version_line"
        PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
        [[ "$status" -eq 0 ]]
        grep -qxF "$YQ_WARNING" <<< "$stderr"
    done
    for version_line in "yq (https://github.com/mikefarah/yq/) version v4.44.3" \
        "yq (https://github.com/mikefarah/yq/) version 4.30.8"; do
        create_fake_yq "$version_line"
        PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
        [[ "$status" -eq 0 ]]
        [[ "$stderr" != *"$YQ_WARNING"* ]]
    done
}

@test "a missing devcontainer CLI warns that ralph sandbox needs it" {
    local no_devcontainer_path
    no_devcontainer_path=$(path_hiding devcontainer)
    PATH="${no_devcontainer_path%:}" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "$DEVCONTAINER_WARNING" <<< "$stderr"
}

@test "a devcontainer CLI on PATH warns nothing about it" {
    create_stub_command devcontainer
    PATH="$TEST_DIR/bin:$PATH" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"$DEVCONTAINER_WARNING"* ]]
}

@test "another ralph earlier on PATH than PREFIX/bin warns and names it" {
    local prefix="$TEST_DIR/prefix"
    create_stub_command ralph
    PATH="$TEST_DIR/bin:$prefix/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: the first ralph on PATH is $TEST_DIR/bin/ralph, not $prefix/bin/ralph; delete it if it is an old install." <<< "$stderr"
}

@test "no ralph on PATH exits 0 and warns of no other ralph" {
    local no_ralph_path
    no_ralph_path=$(path_hiding ralph)
    PATH="${no_ralph_path%:}" run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"the first ralph on PATH is"* ]]
}

@test "the install's own ralph first on PATH gets no warning of another ralph" {
    local prefix="$TEST_DIR/prefix"
    PATH="$prefix/bin:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"the first ralph on PATH is"* ]]
}

@test "a link on PATH to the install's own ralph gets no warning of another ralph" {
    local prefix="$TEST_DIR/prefix"
    mkdir "$TEST_DIR/link"
    ln -s "$prefix/bin/ralph" "$TEST_DIR/link/ralph"
    PATH="$TEST_DIR/link:$PATH" run_install --separate-stderr "$prefix"
    [[ "$status" -eq 0 ]]
    [[ "$stderr" != *"the first ralph on PATH is"* ]]
}

@test "a seeded legacy install loses HOME/.config/ralph, with a Removed line per directory" {
    local legacy_dir="$HOME/.config/ralph" name
    seed_legacy
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$legacy_dir" ]]
    for name in prompts templates container skills/commit skills config.yaml; do
        grep -qxF "Removed: $legacy_dir/$name" <<< "$output"
    done
    grep -qxF "Removed: $legacy_dir" <<< "$output"
}

@test "an edited legacy config.yaml stays, and the output names ./ralph.yaml" {
    local config="$HOME/.config/ralph/config.yaml"
    seed_legacy
    echo "# edited" >> "$config"
    cp "$config" "$TEST_DIR/edited-config.yaml"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    cmp "$TEST_DIR/edited-config.yaml" "$config"
    grep -qxF "Kept: $config" <<< "$output"
    grep -qxF "ralph no longer reads this file. Put its settings in ./ralph.yaml in each workspace that has none." <<< "$output"
    grep -qxF "ralph warns about the file until you delete it." <<< "$output"
}

@test "an extra legacy file stays with a Kept line, and HOME/.config/ralph stays" {
    local legacy_dir="$HOME/.config/ralph"
    seed_legacy
    echo "mine" > "$legacy_dir/prompts/mine.md"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$(cat "$legacy_dir/prompts/mine.md")" == "mine" ]]
    [[ ! -e "$legacy_dir/prompts/plan.md" ]]
    grep -qxF "Kept: $legacy_dir/prompts/mine.md" <<< "$output"
}

@test "install detail: extra files in templates, container and skills each get a Kept line" {
    local legacy_dir="$HOME/.config/ralph" name
    seed_legacy
    mkdir -p "$legacy_dir/skills/other"
    for name in templates/mine.md container/mine.json skills/other/SKILL.md; do
        echo "mine" > "$legacy_dir/$name"
    done
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    for name in templates/mine.md container/mine.json skills/other/SKILL.md; do
        grep -qxF "Kept: $legacy_dir/$name" <<< "$output"
    done
}

@test "a config.yaml from each older past install is removed" {
    local legacy_dir="$HOME/.config/ralph" commit
    for commit in ef37077 40fcb65 12c1292 8a5bbba 601b0a6 16dc0c1; do
        mkdir -p "$legacy_dir"
        cp "$CHECKOUT/test/fixtures/config-$commit.yaml" "$legacy_dir/config.yaml"
        run_install "$TEST_DIR/prefix"
        [[ "$status" -eq 0 ]]
        grep -qxF "Removed: $legacy_dir/config.yaml" <<< "$output"
        [[ ! -e "$legacy_dir" ]]
    done
}

@test "a past install prompts directory linked elsewhere loses plan.md and keeps mine.md" {
    local legacy_dir="$HOME/.config/ralph" linked="$TEST_DIR/my-prompts"
    mkdir -p "$legacy_dir" "$linked"
    echo "shipped" > "$linked/plan.md"
    echo "mine" > "$linked/mine.md"
    ln -s "$linked" "$legacy_dir/prompts"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$linked/plan.md" ]]
    [[ "$(cat "$linked/mine.md")" == "mine" ]]
    grep -qxF "Kept: $legacy_dir/prompts/mine.md" <<< "$output"
}

@test "a past install with a linked empty prompts directory loses the link and keeps the target" {
    local legacy_dir="$HOME/.config/ralph" linked="$TEST_DIR/my-prompts"
    mkdir -p "$legacy_dir" "$linked"
    echo "shipped" > "$linked/plan.md"
    ln -s "$linked" "$legacy_dir/prompts"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Removed: $legacy_dir/prompts" <<< "$output"
    [[ "$output" != *"could not remove"* ]]
    [[ ! -L "$legacy_dir/prompts" ]]
    [[ -d "$linked" ]]
    [[ ! -e "$legacy_dir" ]]
}

@test "a partial tree with only prompts/plan.md gets Removed lines for its three paths alone" {
    local legacy_dir="$HOME/.config/ralph"
    mkdir -p "$legacy_dir/prompts"
    echo "shipped" > "$legacy_dir/prompts/plan.md"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$legacy_dir" ]]
    [[ "$(grep '^Removed: ' <<< "$output")" == "Removed: $legacy_dir/prompts/plan.md
Removed: $legacy_dir/prompts
Removed: $legacy_dir" ]]
}

@test "migration without HOME/.config/ralph prints no Removed line" {
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Removed: "* ]]
    [[ ! -e "$HOME/.config/ralph" ]]
}

@test "migration with HOME naming a missing directory still installs" {
    HOME="$TEST_DIR/missing-home" run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ -x "$TEST_DIR/prefix/bin/ralph" ]]
    diff -r "$CHECKOUT/share/ralph" "$TEST_DIR/prefix/share/ralph"
    [[ "$output" != *"Removed: "* ]]
    [[ ! -e "$TEST_DIR/missing-home" ]]
}

@test "migration leaves HOME/.config/ralph unchanged on a --bogus run" {
    seed_legacy
    cp -R "$HOME/.config/ralph" "$TEST_DIR/legacy-snapshot"
    run_install --bogus
    [[ "$status" -eq 1 ]]
    diff -r "$TEST_DIR/legacy-snapshot" "$HOME/.config/ralph"
}

@test "migration leaves HOME/.config/ralph unchanged on a --help run" {
    seed_legacy
    cp -R "$HOME/.config/ralph" "$TEST_DIR/legacy-snapshot"
    run_install --help
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/legacy-snapshot" "$HOME/.config/ralph"
}

@test "migration warns about a prompt it cannot remove, removes the rest and exits 0" {
    [[ "$(id -u)" -ne 0 ]] || skip "root removes files from a read-only directory"
    local legacy_dir="$HOME/.config/ralph"
    seed_legacy
    chmod a-w "$legacy_dir/prompts"
    run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: could not remove $legacy_dir/prompts/plan.md" <<< "$stderr"
    [[ "$output" != *"Removed: $legacy_dir/prompts/plan.md"* ]]
    [[ ! -e "$legacy_dir/templates" ]]
    [[ ! -e "$legacy_dir/config.yaml" ]]
}

@test "two exited docker containers give an Old sandbox line each and let the migration run" {
    seed_legacy
    printf '%s\texited\t%s\n' aaa111 "$TEST_DIR/first" bbb222 "$TEST_DIR/second folder" > "$TEST_DIR/docker-ps"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$(grep -c '^Old sandbox container for ' <<< "$output")" -eq 2 ]]
    grep -qxF "Old sandbox container for $TEST_DIR/first: run 'ralph sandbox clean' there, or 'docker rm -f aaa111' if the folder is gone." <<< "$output"
    grep -qxF "Old sandbox container for $TEST_DIR/second folder: run 'ralph sandbox clean' there, or 'docker rm -f bbb222' if the folder is gone." <<< "$output"
    [[ ! -e "$HOME/.config/ralph" ]]
}

@test "no docker on PATH gives no Old sandbox line and no listing warning" {
    local no_docker_path
    no_docker_path=$(path_hiding docker)
    PATH="${no_docker_path%:}" run --separate-stderr "$BASH" "$INSTALL" "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ "$output" != *"Old sandbox container for"* ]]
    [[ "$stderr" != *"could not list sandbox containers"* ]]
}

@test "a failing docker gives the listing warning, no Old sandbox line and exit 0" {
    printf 'aaa111\texited\t%s\n' "$TEST_DIR/first" > "$TEST_DIR/docker-ps"
    touch "$TEST_DIR/docker-fails"
    run_install --separate-stderr "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    grep -qxF "Warning: could not list sandbox containers" <<< "$stderr"
    [[ "$output" != *"Old sandbox container for"* ]]
}

@test "a running docker container keeps every legacy file and prints no Removed line" {
    seed_legacy
    cp -R "$HOME/.config/ralph" "$TEST_DIR/legacy-snapshot"
    printf '%s\t%s\t%s\n' aaa111 exited "$TEST_DIR/first" bbb222 running "$TEST_DIR/second" > "$TEST_DIR/docker-ps"
    run_install "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    diff -r "$TEST_DIR/legacy-snapshot" "$HOME/.config/ralph"
    [[ "$output" != *"Removed: "* ]]
    grep -qxF "An old-layout sandbox is running, so nothing under $HOME/.config/ralph was removed." <<< "$output"
    grep -qxF "Run install.sh again once that sandbox stops." <<< "$output"
}

@test "the ps call lists every container with the legacy config label and the report fields" {
    create_logging_docker
    PATH="$TEST_DIR/bin:$PATH" run "$BASH" "$INSTALL" "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    local filter="<--filter><label=devcontainer.config_file=$HOME/.config/ralph/container/devcontainer.json>"
    local format='<--format><{{.ID}}\t{{.State}}\t{{.Label "devcontainer.local_folder"}}>'
    [[ "$(cat "$TEST_DIR/docker-calls")" == "<ps><-a>$filter$format" ]]
    grep -qxF "An old-layout sandbox is running, so nothing under $HOME/.config/ralph was removed." <<< "$output"
    grep -qxF "Old sandbox container for $TEST_DIR/first: run 'ralph sandbox clean' there, or 'docker rm -f aaa111' if the folder is gone." <<< "$output"
}

@test "the ps call is skipped when HOME names a missing directory" {
    create_logging_docker
    HOME="$TEST_DIR/missing-home" PATH="$TEST_DIR/bin:$PATH" run "$BASH" "$INSTALL" "$TEST_DIR/prefix"
    [[ "$status" -eq 0 ]]
    [[ ! -e "$TEST_DIR/docker-calls" ]]
}
