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

mkdir -p "$PREFIX/bin" "$PREFIX/share" || fail "could not create $PREFIX/bin and $PREFIX/share"

STAGED_SCRIPT="$(mktemp "$PREFIX/bin/.ralph.XXXXXX")" || fail "could not write to $PREFIX/bin"
cp "$SOURCE_DIR/bin/ralph" "$STAGED_SCRIPT" || fail "could not copy $SOURCE_DIR/bin/ralph"
chmod 755 "$STAGED_SCRIPT" || fail "could not make $STAGED_SCRIPT executable"

STAGE_DIR="$(mktemp -d "$PREFIX/share/.ralph.XXXXXX")" || fail "could not write to $PREFIX/share"
cp -R "$SOURCE_DIR/share/ralph" "$STAGE_DIR/new" || fail "could not copy $SOURCE_DIR/share/ralph"

if [ -e "$PREFIX/share/ralph" ] || [ -L "$PREFIX/share/ralph" ]; then
    mv "$PREFIX/share/ralph" "$STAGE_DIR/old" || fail "could not move $PREFIX/share/ralph aside"
fi
mv "$STAGE_DIR/new" "$PREFIX/share/ralph" || fail "could not write $PREFIX/share/ralph"
# mv moves a file into a symlinked directory instead of replacing the link
if [ -L "$PREFIX/bin/ralph" ] && [ -d "$PREFIX/bin/ralph" ]; then
    rm "$PREFIX/bin/ralph" || fail "could not remove $PREFIX/bin/ralph"
fi
mv -f "$STAGED_SCRIPT" "$PREFIX/bin/ralph" || fail "could not write $PREFIX/bin/ralph"

# The install is complete here, so a leftover must not report a failed run
rm -rf "$STAGE_DIR" || echo "Warning: could not delete $STAGE_DIR" >&2
