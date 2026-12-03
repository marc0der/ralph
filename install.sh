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
