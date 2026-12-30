#!/bin/bash
# Waits for the newest CI run of the current branch and prints a short result: jobs, failed tests, compile errors.
# Usage: scripts/ci.sh [job name part]   With a name it waits only for the matching jobs.
# Screenshots of the simulator jobs land in sim-out/<job>/shots.
set -uo pipefail
cd "$(dirname "$0")/.."
SHA=$(git rev-parse HEAD)
RUN=
until [ -n "$RUN" ]; do RUN=$(gh run list --commit "$SHA" --limit 1 --json databaseId --jq '.[0].databaseId // empty'); [ -n "$RUN" ] || sleep 3; done
PICK=".jobs[] | select(.name | contains(\"${1:-}\"))"
# right after a push the job list is still empty, which is not "all done"
until [ "$(gh run view "$RUN" --json jobs --jq "[$PICK] | length > 0 and all(.status == \"completed\")")" = true ]; do sleep 10; done
gh run view "$RUN" --json jobs --jq "$PICK | [.databaseId, .conclusion, .name] | @tsv" | while IFS=$'\t' read -r id result name; do
  echo "== $name: $result"
  gh api "repos/{owner}/{repo}/actions/jobs/$id/logs" 2>/dev/null | cut -c30- | grep -E "error:|SPEED|^KEYBOARD |^SETUP |Executed [0-9]+ tests" | sort -u | head -25
  case $name in sim*) d=sim-out/${name#sim }; rm -rf "$d"; gh run download "$RUN" -n "sim-${name#sim }" -D "$d" 2>/dev/null; ls "$d/shots" 2>/dev/null | tr '\n' ' '; echo;; esac
done
