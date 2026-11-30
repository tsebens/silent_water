#!/usr/bin/env bash
# CI verdict: the one place CI decides pass or fail and applies labels. Spec: docs/process.md, "CI".
#
# Usage: ci_verdict.sh decide   reads NEEDS (the `needs` context as JSON) and SKIP_OK (space-separated job ids whose
#                               `skipped` result is acceptable, e.g. the path-gated cadkit job). Prints one line per
#                               failed job ("<job>: <result>") and exits 1 if there are any; exits 0 on a pass.
#                               A job passes only with result `success`; `failure`, `cancelled`, `skipped` (unless in
#                               SKIP_OK), or any unknown result is a failure. An empty `needs` is a failure.
#        ci_verdict.sh apply    decide, then label the PR through gh (GH_TOKEN is the PAT): on pass add `ci-green`; on
#                               failure comment `## CI failed` naming the jobs and, if HEAD_REF is `arc/*`, add
#                               `changes-requested`. Needs PR, GITHUB_REPOSITORY, RUN_URL, HEAD_SHA, HEAD_REF.
#                               Exception: on an arc PR where every failed job is `cancelled`, it only returns 1; the
#                               recovery workflow (ci_recovery.sh) re-runs once, then escalates.
#        ci_verdict.sh clear    remove `ci-green` (start of a PR run).
set -uo pipefail

decide() {
  local needs="${NEEDS:-}" skip_ok="${SKIP_OK:-}" out
  [ -n "$needs" ] || { echo "no jobs reported"; return 1; }
  out=$(jq -r --arg skip "$skip_ok" '
      ($skip | split(" ") | map(select(. != ""))) as $ok
      | if (type != "object") or (length == 0) then "no jobs reported"
        else to_entries[]
          | select(.value.result != "success" and ((.value.result == "skipped") and (.key as $k | $ok | index($k)) | not))
          | "\(.key): \(.value.result)" end' <<<"$needs" 2>/dev/null) || { echo "needs is not valid JSON"; return 1; }
  if [ -n "$out" ]; then printf '%s\n' "$out"; return 1; fi
  return 0
}

apply() {
  local failed rc
  failed=$(decide); rc=$?
  if [ "$rc" -eq 0 ]; then
    gh pr edit "$PR" --repo "$GITHUB_REPOSITORY" --add-label ci-green
    return
  fi
  # Only cancellations (timeout, runner loss) on an arc PR: ci_recovery.sh re-runs once, then escalates. Rework
  # cannot fix those, so neither comment nor changes-requested here.
  case "${HEAD_REF:-}" in
    arc/*) if ! grep -qv ': cancelled$' <<<"$failed"; then echo "cancelled only: left to ci_recovery.sh"; return 1; fi ;;
  esac
  local list
  list=$(printf '%s\n' "$failed" | sed 's/^/- `/; s/: /`: /')
  gh pr comment "$PR" --repo "$GITHUB_REPOSITORY" --body "## CI failed

Run: ${RUN_URL} (head ${HEAD_SHA}).

Failed jobs:
${list}

Logs are in each job's output; Godot output is in the run's \`godot-logs-*\` artifacts. On an arc PR the development role takes it from here in rework mode." || return 1
  case "${HEAD_REF:-}" in
    arc/*) gh pr edit "$PR" --repo "$GITHUB_REPOSITORY" --add-label changes-requested || return 1 ;;
  esac
  return 1
}

clear_label() { gh pr edit "$PR" --repo "$GITHUB_REPOSITORY" --remove-label ci-green || true; }

if [ -z "${CI_VERDICT_LIB_ONLY:-}" ]; then
  case "${1:-}" in
    decide) decide ;;
    apply) apply ;;
    clear) clear_label ;;
    *) echo "usage: $0 decide|apply|clear" >&2; exit 2 ;;
  esac
fi
