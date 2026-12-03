#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

# shellcheck disable=SC2034  # no step reads it yet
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
