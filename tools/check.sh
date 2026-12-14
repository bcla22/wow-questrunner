#!/usr/bin/env bash
# The same checks CI runs (.github/workflows/ci.yml): luacheck, tools/check_api.py, then make test,
# then make book (skipped when mdBook isn't installed: tools/get_mdbook.sh).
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

# This checkout's mdBook, else the main checkout's (as for .venv), else the one on PATH.
if [ -z "${MDBOOK:-}" ]; then
    common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
    for cand in "$REPO/build/mdbook/mdbook" "${common:+$(dirname "$common")/build/mdbook/mdbook}"; do
        if [ -n "$cand" ] && [ -x "$cand" ]; then MDBOOK=$cand; break; fi
    done
    MDBOOK=${MDBOOK:-mdbook}
fi

status=0
echo "== luacheck ."
(cd "$dir" && "$LUACHECK" -q --no-color .) || status=1
echo "== the client's API"
(cd "$dir" && "$PYTHON" tools/check_api.py) || status=1
echo "== make test"
make -s -C "$dir" test PYTHON="$PYTHON" || status=1
echo "== make book"
if command -v "$MDBOOK" >/dev/null 2>&1; then
    make -s -C "$dir" book PYTHON="$PYTHON" MDBOOK="$MDBOOK" || status=1
else
    echo "skipped: no mdbook (tools/get_mdbook.sh); CI builds it"
fi

if [ $status -eq 0 ]; then echo "check: all passed"; else echo "check: FAILED"; fi
exit $status
