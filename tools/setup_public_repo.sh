#!/usr/bin/env bash
# Run once, right after making the GitHub repository public:  tools/setup_public_repo.sh
#
# Applies the settings that GitHub only offers on public repos (or paid plans). Safe to re-run:
# rulesets are updated in place by name, and the other settings are plain on/off switches.
#   - rulesets from .github/rulesets/*.json (main branch, release tags)
#   - secret scanning with push protection, Dependabot alerts, private vulnerability reporting
#   - fork PR workflows need approval for every outside contributor
#   - release immutability, and CodeQL code scanning of the workflow files ("actions" language)
# Each step says whether it worked; a failed step prints where to set it by hand and the rest
# still run. Needs the GitHub CLI (gh), logged in as a repository admin.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner) || exit 1
visibility=$(gh repo view --json visibility -q .visibility) || exit 1
if [ "$visibility" != "PUBLIC" ]; then
    echo "$repo is $visibility. Make it public first (rulesets need a public repo on the Free plan)."
    exit 1
fi
echo "configuring $repo"

failed=0
step() {  # step "description" "where to set it by hand" command...
    local what=$1 manual=$2; shift 2
    if out=$("$@" 2>&1); then
        echo "  ok      $what"
    else
        echo "  FAILED  $what"
        echo "          $(printf '%s' "$out" | tail -1)"
        echo "          set it by hand: $manual"
        failed=1
    fi
}

# shellcheck disable=SC2329  # called through step
apply_ruleset() {  # create the ruleset, or update the one with the same name
    local file=$1 name id
    name=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["name"])' "$file") || return 1
    id=$(gh api "repos/$repo/rulesets" -q ".[] | select(.name == \"$name\") | .id")
    if [ -n "$id" ]; then
        gh api -X PUT "repos/$repo/rulesets/$id" --input "$file" > /dev/null
    else
        gh api -X POST "repos/$repo/rulesets" --input "$file" > /dev/null
    fi
}

for f in .github/rulesets/*.json; do
    step "ruleset $(basename "$f")" "Settings > Rules > Rulesets > New ruleset > Import a ruleset ($f)" \
        apply_ruleset "$f"
done

step "secret scanning and push protection" "Settings > Advanced Security > Secret Protection" \
    gh api -X PATCH "repos/$repo" --input - <<'JSON'
{"security_and_analysis": {"secret_scanning": {"status": "enabled"},
                           "secret_scanning_push_protection": {"status": "enabled"}}}
JSON

step "Dependabot alerts" "Settings > Advanced Security > Dependabot alerts" \
    gh api -X PUT "repos/$repo/vulnerability-alerts"

step "private vulnerability reporting" "Settings > Advanced Security > Private vulnerability reporting" \
    gh api -X PUT "repos/$repo/private-vulnerability-reporting"

step "fork PR workflows need approval for all outside contributors" \
    "Settings > Actions > General > Approval for running fork pull request workflows" \
    gh api -X PUT "repos/$repo/actions/permissions/fork-pr-contributor-approval" \
        -f approval_policy=all_external_contributors

step "release immutability" "Settings > General > Releases > Enable release immutability" \
    gh api -X PUT "repos/$repo/immutable-releases"

step "CodeQL scanning of the workflow files" \
    "Settings > Advanced Security > Code scanning > CodeQL analysis > Set up > Default" \
    gh api -X PATCH "repos/$repo/code-scanning/default-setup" --input - <<'JSON'
{"state": "configured", "languages": ["actions"], "query_suite": "default"}
JSON

if [ "$failed" = 0 ]; then echo "done"; else echo "done, with steps to finish by hand (above)"; fi
exit "$failed"
