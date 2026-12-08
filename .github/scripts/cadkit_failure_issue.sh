#!/usr/bin/env bash
# Keeps one issue describing the state of the full cadkit suite on dev (push runs and the nightly).
#   cadkit_failure_issue.sh fail   open the issue, or comment on it if one is open
#   cadkit_failure_issue.sh ok     if one is open, comment that the suite recovered and close it
# Env: GITHUB_REPOSITORY, GH_TOKEN, RUN_URL, SOURCE (e.g. "push to dev", "nightly"), SHA (optional).
# No labels: the pipeline's labels are never created or applied here.
set -uo pipefail

TITLE="cadkit full suite failing on dev"

open_issue() {
  gh issue list --repo "$GITHUB_REPOSITORY" --state open --search "\"$TITLE\" in:title" --json number,title \
    --jq "[.[] | select(.title == \"$TITLE\")] | .[0].number // empty"
}

report() {
  local mode=${1:-} n body
  n=$(open_issue) || return 1
  local what="${SOURCE:-run}${SHA:+ (${SHA:0:8})}"
  case "$mode" in
    fail)
      body="The full cadkit suite failed on ${what}: ${RUN_URL:-no run link}"
      if [ -n "$n" ]; then
        gh issue comment "$n" --repo "$GITHUB_REPOSITORY" --body "Still failing: $body"
      else
        gh issue create --repo "$GITHUB_REPOSITORY" --title "$TITLE" \
          --body "$body"$'\n\n'"The PR job only runs the tests a change selects; the full suite runs on pushes to dev and nightly (docs/asset_process.md). This issue is updated on each failing run and closed when a full run passes."
      fi ;;
    ok)
      [ -n "$n" ] || return 0
      gh issue comment "$n" --repo "$GITHUB_REPOSITORY" --body "Recovered: the full cadkit suite passed on ${what}: ${RUN_URL:-no run link}"
      gh issue close "$n" --repo "$GITHUB_REPOSITORY" ;;
    *) echo "usage: $0 fail|ok" >&2; return 2 ;;
  esac
}

[ -n "${CADKIT_ISSUE_LIB_ONLY:-}" ] || report "${1:-}"
