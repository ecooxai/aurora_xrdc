#!/bin/sh
# Build and run the portable release using the production launcher.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WATCH=no
if [ "${1:-}" = --watch ]; then
    WATCH=yes
    shift
fi
case "${1:-}" in
    -h|--help)
        printf '%s\n' 'Usage: ./dev.sh [--watch] [Aurora options]' \
            'Builds a portable release, then runs it. Default port: 9990.' \
            '--watch rebuilds after source edits and restarts the desktop after a successful build.' \
            'AURORA_DEV_PORT overrides the default; an explicit --port wins.' \
            'AURORA_DEV_SKIP_BUILD=1 reuses an existing release on startup.' ''
        exec "$ROOT/run.sh" --help ;;
    --version) exec "$ROOT/run.sh" --version ;;
esac
DEFAULT_PORT=${AURORA_DEV_PORT:-9990}
case "$DEFAULT_PORT" in
    ''|*[!0-9]*) printf '%s\n' 'dev.sh: AURORA_DEV_PORT must be decimal 1..65535' >&2; exit 2 ;;
esac
if ! [ "$DEFAULT_PORT" -ge 1 ] 2>/dev/null || ! [ "$DEFAULT_PORT" -le 65535 ] 2>/dev/null; then
    printf '%s\n' 'dev.sh: AURORA_DEV_PORT must be decimal 1..65535' >&2
    exit 2
fi
case "${AURORA_DEV_SKIP_BUILD:-0}" in
    0|1) ;;
    *) printf '%s\n' 'dev.sh: AURORA_DEV_SKIP_BUILD must be 0 or 1' >&2; exit 2 ;;
esac
if [ "$WATCH" = yes ]; then
    exec python3 "$ROOT/tools/portable/watch-dev.py" --port "$DEFAULT_PORT" "$@"
fi
if [ "${AURORA_DEV_SKIP_BUILD:-0}" = 0 ]; then
    printf '%s\n' '[dev] building portable release...' >&2
    "$ROOT/build-dist.sh"
fi
# Last CLI value wins in Rust, so user arguments override this default without shell re-parsing.
exec "$ROOT/run.sh" --port "$DEFAULT_PORT" "$@"
