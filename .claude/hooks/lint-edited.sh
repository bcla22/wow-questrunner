#!/usr/bin/env bash
# Claude Code PostToolUse hook: luacheck the Lua file Claude just edited, so a lint error shows up
# right after the edit instead of at the end of the turn. The Stop hook still runs every check.
input=$(cat)
file=$(printf '%s' "$input" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("tool_input", {}).get("file_path", ""))' 2>/dev/null)
case "$file" in *.lua) ;; *) exit 0 ;; esac
[ -f "$file" ] || exit 0
command -v "${LUACHECK:-luacheck}" >/dev/null 2>&1 || exit 0
repo=${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel)}
cd "$repo" || exit 0
if ! out=$("${LUACHECK:-luacheck}" -q --no-color "$file" 2>&1); then
    printf 'luacheck found problems in %s:\n%s\n' "$file" "$out" >&2
    exit 2
fi
exit 0
