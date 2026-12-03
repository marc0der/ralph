#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

SOURCE_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
    cat <<'EOF'
Usage: ./install.sh [PREFIX]
       ./install.sh --help
EOF
}

usage_error() {
    echo "Error: $1" >&2
    usage >&2
    exit 1
}

fail() {
    echo "Error: $1" >&2
    exit 1
}

# -e alone misses a dangling link
path_present() {
    [ -e "$1" ] || [ -L "$1" ]
}

delete_or_warn() {
    if [ -n "$1" ]; then
        rm -rf "$1" || echo "Warning: could not delete $1" >&2
    fi
}

restore_old_share() {
    if path_present "$PREFIX/share/ralph"; then
        mv "$PREFIX/share/ralph" "$STAGE_DIR/new" || return 1
    fi
    mv "$STAGE_DIR/old" "$PREFIX/share/ralph"
}

roll_back() {
    if [ -n "$INSTALL_DONE" ]; then
        return 0
    fi
    if [ -n "$STAGE_DIR" ] && path_present "$STAGE_DIR/old" && ! restore_old_share; then
        echo "Error: could not restore $PREFIX/share/ralph; the previous files are in $STAGE_DIR/old" >&2
        STAGE_DIR="" # keeps the only copy of the previous files
    fi
    if [ -n "$FIRST_SHARE" ]; then
        delete_or_warn "$PREFIX/share/ralph"
    fi
    if [ -n "$REMOVED_LINK" ] && ! path_present "$PREFIX/bin/ralph"; then
        ln -s "$REMOVED_LINK" "$PREFIX/bin/ralph" ||
            echo "Error: could not restore the link $PREFIX/bin/ralph to $REMOVED_LINK" >&2
    fi
    delete_or_warn "$STAGED_SCRIPT"
    delete_or_warn "$STAGE_DIR"
}

refuse_own_checkout() {
    local dir="$SOURCE_DIR"
    while :; do
        if [ "$dir" -ef "$PREFIX/share/ralph" ]; then
            fail "$PREFIX/share/ralph holds $SOURCE_DIR, the checkout install.sh runs from; run install.sh from a checkout outside it"
        fi
        if [ "$dir" = / ]; then
            return 0
        fi
        dir="$(dirname "$dir")"
    done
}

refuse_linked_bin() {
    local bin_parent
    if [ -d "$PREFIX/bin" ] && ! [ "$PREFIX/bin/.." -ef "$PREFIX" ]; then
        bin_parent="$(cd -P "$PREFIX/bin/.." && pwd)" || fail "could not resolve $PREFIX/bin/.."
        fail "$PREFIX/bin links into $bin_parent, so ralph could not find its shipped files; pass $bin_parent as PREFIX"
    fi
}

warn_off_path() {
    local entry rest="$PATH:"
    while [ -n "$rest" ]; do
        entry="${rest%%:*}"
        rest="${rest#*:}"
        if [ "$entry" -ef "$PREFIX/bin" ]; then
            return 0
        fi
    done
    echo "Warning: $PREFIX/bin is not on PATH; add this line to your shell profile:" >&2
    echo "export PATH=\"$PREFIX/bin:\$PATH\"" >&2
}

warn_old_bash() {
    local found major minor
    # C locale, because bash translates its version line
    found="$(LC_ALL=C bash --version 2>/dev/null | sed -n '1s/.*version \([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')" || found=""
    major="${found%.*}"
    minor="${found#*.}"
    if [ -z "$found" ] || [ "$major" -lt 4 ] || { [ "$major" -eq 4 ] && [ "$minor" -lt 4 ]; }; then
        echo "Warning: ralph needs bash 4.4 or later; the first bash on PATH is ${found:-of unknown version}." >&2
        echo "On macOS: brew install bash, then put Homebrew's bin first on PATH." >&2
    fi
}

warn_non_gnu_getopt() {
    local getopt_status=0 getopt_path
    getopt -T >/dev/null 2>&1 || getopt_status=$?
    if [ "$getopt_status" -ne 4 ]; then
        getopt_path="$(command -v getopt)" || getopt_path=none
        echo "Warning: ralph needs GNU getopt (util-linux); $getopt_path is not." >&2
        echo "On macOS: brew install gnu-getopt, then put \"\$(brew --prefix gnu-getopt)/bin\" first on PATH." >&2
    fi
}

warn_no_mikefarah_yq() {
    local version_line
    version_line="$(yq --version 2>/dev/null || true)"
    if ! [[ "$version_line" == *mikefarah* && "$version_line" =~ version\ v?4\. ]]; then
        echo "Warning: yq is missing or is not mikefarah yq v4 (https://github.com/mikefarah/yq); ralph needs it only with a ./ralph.yaml." >&2
    fi
}

warn_no_devcontainer() {
    if ! command -v devcontainer >/dev/null 2>&1; then
        echo "Warning: the devcontainer CLI is not on PATH; ralph sandbox needs it." >&2
    fi
}

warn_other_ralph() {
    local found
    # -ef, because PATH and PREFIX can spell the installed file differently
    if found="$(command -v ralph)" && ! [ "$found" -ef "$PREFIX/bin/ralph" ]; then
        echo "Warning: the first ralph on PATH is $found, not $PREFIX/bin/ralph; delete it if it is an old install." >&2
    fi
}

report_removal() {
    local path="$1"
    shift
    if "$@" "$path"; then
        echo "Removed: $path"
    else
        echo "Warning: could not remove $path" >&2
    fi
}

remove_if_empty() {
    if [ -d "$1" ] && [ -z "$(ls -A "$1")" ]; then
        if [ -L "$1" ]; then
            report_removal "$1" rm
        else
            report_removal "$1" rmdir
        fi
    fi
}

is_shipped_config() {
    case "$(cksum < "$1")" in
        "2305593592 3000" | "3104724794 5252" | "3522450086 5252" | \
            "308117053 6007" | "3319235984 6250" | "2987500999 6361" | "3666981991 6357")
            return 0
            ;;
    esac
    return 1
}

migrate_legacy_config() {
    if ! path_present "$1"; then
        return 0
    fi
    if is_shipped_config "$1"; then
        report_removal "$1" rm -f
    else
        echo "Kept: $1"
        echo "ralph no longer reads this file. Put its settings in ./ralph.yaml in each workspace that has none."
        echo "ralph warns about the file until you delete it."
    fi
}

list_old_sandboxes() {
    local listing
    if [ ! -d "${HOME:-}" ] || ! command -v docker >/dev/null 2>&1; then
        return 0
    fi
    if listing="$(docker ps -a --filter "label=devcontainer.config_file=$HOME/.config/ralph/container/devcontainer.json" \
        --format '{{.ID}}\t{{.State}}\t{{.Label "devcontainer.local_folder"}}')"; then
        echo "$listing"
    else
        echo "Warning: could not list sandbox containers" >&2
    fi
}

has_running_sandbox() {
    local state
    while IFS=$'\t' read -r _ state _; do
        if [ "$state" = running ]; then
            return 0
        fi
    done <<< "$1"
    return 1
}

report_old_sandboxes() {
    local id folder
    while IFS=$'\t' read -r id _ folder; do
        if [ -n "$id" ]; then
            echo "Old sandbox container for $folder: run 'ralph sandbox clean' there, or 'docker rm -f $id' if the folder is gone."
        fi
    done <<< "$1"
}

migrate_legacy() {
    if [ -z "${HOME:-}" ] || [ ! -d "$HOME/.config/ralph" ]; then
        return 0
    fi
    local legacy_dir="$HOME/.config/ralph" name
    for name in prompts/plan.md prompts/build.md prompts/review.md prompts/retro.md \
        templates/PROGRESS.md templates/IMPLEMENTATION_PLAN.md \
        container/Dockerfile container/devcontainer.json skills/commit/SKILL.md; do
        if path_present "$legacy_dir/$name"; then
            report_removal "$legacy_dir/$name" rm -f
        fi
    done
    for name in prompts templates container skills/commit skills; do
        remove_if_empty "$legacy_dir/$name"
    done
    for name in prompts templates container skills; do
        if [ -d "$legacy_dir/$name" ]; then
            # -H, because a user can link one of these directories elsewhere
            find -H "$legacy_dir/$name" ! -type d -exec printf 'Kept: %s\n' {} \; ||
                echo "Warning: could not list $legacy_dir/$name" >&2
        fi
    done
    migrate_legacy_config "$legacy_dir/config.yaml"
    remove_if_empty "$legacy_dir"
}

if [ "$#" -gt 1 ]; then
    usage_error "unexpected argument: $2"
fi

case "${1:-}" in
    --help)
        usage
        exit 0
        ;;
    -*)
        usage_error "unknown option: $1"
        ;;
esac

PREFIX="${1:-}"
if [ -z "$PREFIX" ]; then
    if [ -z "${HOME:-}" ]; then
        fail "HOME is unset or empty; pass a PREFIX: ./install.sh PREFIX"
    fi
    PREFIX="$HOME/.local"
fi

case "$PREFIX" in
    /*) ;;
    *) PREFIX="$PWD/$PREFIX" ;;
esac
PREFIX="${PREFIX%/}"

if [ -n "${RALPH_BIN_DIR:-}" ] || [ -n "${RALPH_CONFIG_DIR:-}" ]; then
    echo "Warning: install.sh ignores RALPH_BIN_DIR and RALPH_CONFIG_DIR; PREFIX replaces RALPH_BIN_DIR." >&2
fi

if [ -d "$PREFIX/bin/ralph" ] && [ ! -L "$PREFIX/bin/ralph" ]; then
    fail "$PREFIX/bin/ralph is a directory"
fi

refuse_own_checkout
refuse_linked_bin

mkdir -p "$PREFIX/bin" "$PREFIX/share" || fail "could not create $PREFIX/bin and $PREFIX/share"

INSTALL_DONE=""
STAGED_SCRIPT=""
STAGE_DIR=""
FIRST_SHARE=""
REMOVED_LINK=""
trap roll_back EXIT

STAGED_SCRIPT="$(mktemp "$PREFIX/bin/.ralph.XXXXXX")" || fail "could not write to $PREFIX/bin"
cp "$SOURCE_DIR/bin/ralph" "$STAGED_SCRIPT" || fail "could not copy $SOURCE_DIR/bin/ralph"
chmod 755 "$STAGED_SCRIPT" || fail "could not make $STAGED_SCRIPT executable"

STAGE_DIR="$(mktemp -d "$PREFIX/share/.ralph.XXXXXX")" || fail "could not write to $PREFIX/share"
cp -R "$SOURCE_DIR/share/ralph" "$STAGE_DIR/new" || fail "could not copy $SOURCE_DIR/share/ralph"

if path_present "$PREFIX/share/ralph"; then
    mv "$PREFIX/share/ralph" "$STAGE_DIR/old" || fail "could not move $PREFIX/share/ralph aside"
fi
mv "$STAGE_DIR/new" "$PREFIX/share/ralph" || fail "could not write $PREFIX/share/ralph"
if ! path_present "$STAGE_DIR/old"; then
    FIRST_SHARE=1
fi
# mv moves a file into a symlinked directory instead of replacing the link
if [ -L "$PREFIX/bin/ralph" ] && [ -d "$PREFIX/bin/ralph" ]; then
    REMOVED_LINK="$(readlink "$PREFIX/bin/ralph")" || fail "could not read the link $PREFIX/bin/ralph"
    rm "$PREFIX/bin/ralph" || fail "could not remove $PREFIX/bin/ralph"
fi
mv -f "$STAGED_SCRIPT" "$PREFIX/bin/ralph" || fail "could not write $PREFIX/bin/ralph"
INSTALL_DONE=1

# The install is complete here, so a leftover must not report a failed run
delete_or_warn "$STAGE_DIR"

# Read, not run: the first bash on PATH may be too old for ralph
VERSION="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$PREFIX/bin/ralph")"
echo "Installed ralph $VERSION to $PREFIX/bin/ralph"
echo "Shipped files: $PREFIX/share/ralph"

warn_off_path
warn_old_bash
warn_non_gnu_getopt
warn_no_mikefarah_yq
warn_no_devcontainer
warn_other_ralph

OLD_SANDBOXES="$(list_old_sandboxes)"
if has_running_sandbox "$OLD_SANDBOXES"; then
    echo "An old-layout sandbox is running, so nothing under $HOME/.config/ralph was removed."
    echo "Run install.sh again once that sandbox stops."
else
    migrate_legacy
fi
report_old_sandboxes "$OLD_SANDBOXES"
