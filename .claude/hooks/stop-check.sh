#!/usr/bin/env bash
# Claude Code Stop hook: runs the CI checks (tools/check.sh) when Claude finishes a turn. If they
# fail, it blocks the stop and hands the output back, so Claude keeps fixing until they pass.
# After MAX_ATTEMPTS blocked stops in a row it lets Claude stop, so a check it can't fix doesn't
# loop forever. Missing tools are reported to the user but never block. A tree identical to the
# last one that passed (same HEAD, same changes, same untracked files) isn't checked again, so a
# turn that changed nothing costs nothing.
MAX_ATTEMPTS=6

input=$(cat)
repo=${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel)}
cd "$repo" || exit 0

json_str() { python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'; }
field() { printf '%s' "$input" | python3 -c "import json,sys; print(json.load(sys.stdin).get('$1', ''))" 2>/dev/null; }

session=$(field session_id)
counter="$(git rev-parse --git-dir)/claude-stop-check-${session:-default}"
# A stop that isn't a retry after this hook blocked starts a new count.
[ "$(field stop_hook_active)" = "True" ] || rm -f "$counter"

passed="$(git rev-parse --git-dir)/claude-stop-check-passed"
tree=$( { git rev-parse HEAD; git diff HEAD --binary
          git ls-files --others --exclude-standard -z | xargs -0 -r sha1sum; } 2>/dev/null | sha1sum)
if [ -f "$passed" ] && [ "$(cat "$passed")" = "$tree" ]; then
    rm -f "$counter"
    exit 0
fi

out=$(tools/check.sh 2>&1)
status=$?

if [ $status -eq 0 ]; then
    rm -f "$counter"
    echo "$tree" > "$passed"
    exit 0
fi
if [ $status -eq 3 ]; then
    printf '{"systemMessage": %s}\n' "$(printf 'CI checks skipped: %s' "$out" | json_str)"
    exit 0
fi

n=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
if [ $n -gt $MAX_ATTEMPTS ]; then
    rm -f "$counter"
    printf '{"systemMessage": %s}\n' \
        "$(printf 'CI checks still fail after %s attempts; stopping anyway. Run make check.' "$MAX_ATTEMPTS" | json_str)"
    exit 0
fi
echo "$n" > "$counter"
printf '{"decision": "block", "reason": %s}\n' "$(printf 'The CI checks (luacheck, make test) fail (attempt %s of %s). Fix them before finishing, or tell the user why they cannot pass.\n\n%s' \
    "$n" "$MAX_ATTEMPTS" "$(printf '%s' "$out" | tail -n 80)" | json_str)"
