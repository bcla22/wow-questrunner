#!/usr/bin/env bash
# The same checks CI runs (.github/workflows/ci.yml): `luacheck .`, the client API check
# (tools/check_api.py, skipped until tests/forever_api.txt exists), then `make test`.
# Used by `make check`, the git pre-commit hook (.githooks/pre-commit) and Claude Code's Stop
# hook (.claude/hooks/stop-check.sh). Keep it in step with ci.yml.
#
# Usage: tools/check.sh [--staged]
#   --staged   check what is staged for commit (a copy of the git index), not the working tree
#
# Exit codes: 0 all passed, 1 a check failed, 3 luacheck or lupa is not installed.
set -u

REPO=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO" || exit 1

# Python with lupa: this checkout's .venv, else the main checkout's .venv (git worktrees share
# it), else python3. PYTHON in the environment wins.
if [ -z "${PYTHON:-}" ]; then
    common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
    for cand in "$REPO/.venv/bin/python" "${common:+$(dirname "$common")/.venv/bin/python}"; do
        if [ -n "$cand" ] && [ -x "$cand" ]; then PYTHON=$cand; break; fi
    done
    PYTHON=${PYTHON:-python3}
fi
LUACHECK=${LUACHECK:-luacheck}

missing=""
command -v "$LUACHECK" >/dev/null 2>&1 \
    || missing="$missing luacheck (sudo apt-get install lua-check, or luarocks install luacheck);"
"$PYTHON" -c "import lupa" >/dev/null 2>&1 \
    || missing="$missing lupa for $PYTHON (python3 -m venv .venv && .venv/bin/pip install lupa);"
if [ -n "$missing" ]; then
    echo "check: missing tools:$missing"
    exit 3
fi

dir=$REPO
if [ "${1:-}" = "--staged" ]; then
    dir=$(mktemp -d)
    trap 'rm -rf "$dir"' EXIT
    git checkout-index -a --prefix="$dir/"
    # Drop the hook's GIT_INDEX_FILE etc., so git run by the tests can't reach this repository.
    unset $(git rev-parse --local-env-vars)
fi

status=0
echo "== luacheck ."
(cd "$dir" && "$LUACHECK" -q --no-color .) || status=1
echo "== the client's API"
(cd "$dir" && "$PYTHON" tools/check_api.py) || status=1
echo "== make test"
make -s -C "$dir" test PYTHON="$PYTHON" || status=1

if [ $status -eq 0 ]; then echo "check: all passed"; else echo "check: FAILED"; fi
exit $status
