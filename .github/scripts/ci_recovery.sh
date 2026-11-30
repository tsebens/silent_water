#!/usr/bin/env bash
# CI recovery: a PR run whose checks were cancelled (job timeout, runner cancellation) is re-run once; a second
# cancellation goes to a human. A genuine failure is NOT handled here: ci_verdict.sh sends it to rework. Spec:
# docs/process.md, "CI". Runs from ci-recovery.yml (workflow_run, completed), never on PR code.
#
# Env: RUN_ID, RUN_ATTEMPT, CONCLUSION (the run's), PR (number, may be empty), HEAD_REF, HEAD_REPO (owner/name),
#      GITHUB_REPOSITORY, RUN_URL. JOBS (optional): JSON array of {name, conclusion}; fetched with gh when unset.
# Cancelled-only means: at least one counted job is `cancelled` and none is `failure`. The verdict job and the
# jobs outside the verdict (world-shot, docker-cleanup, windows-paths) are not counted, except a cancelled verdict.
set -uo pipefail

IGNORED='^(world-shot|docker-cleanup|windows-paths)'

recover() {
  [ "${CONCLUSION:-}" = "success" ] && return 0
  [ -n "${PR:-}" ] || return 0
  [ "${HEAD_REPO:-}" = "${GITHUB_REPOSITORY:-}" ] || return 0
  case "${HEAD_REF:-}" in arc/*) ;; *) return 0 ;; esac

  local jobs="${JOBS:-}"
  [ -n "$jobs" ] || jobs=$(gh run view "$RUN_ID" --repo "$GITHUB_REPOSITORY" --json jobs --jq '.jobs | map({name, conclusion})') || return 1

  local cancelled failed
  cancelled=$(jq -r --arg ig "$IGNORED" '[.[] | select((.name | test($ig) | not) and (.conclusion == "cancelled"))] | map(.name) | join(", ")' <<<"$jobs") || return 1
  failed=$(jq -r --arg ig "$IGNORED" '[.[] | select((.name | test($ig) | not) and (.name != "verdict") and (.conclusion == "failure"))] | length' <<<"$jobs") || return 1
  [ "$failed" = "0" ] || return 0        # a genuine failure: the verdict job owns it
  [ -n "$cancelled" ] || return 0

  if [ "${RUN_ATTEMPT:-1}" = "1" ]; then
    gh run rerun "$RUN_ID" --repo "$GITHUB_REPOSITORY" --failed
    return
  fi
  gh pr comment "$PR" --repo "$GITHUB_REPOSITORY" --body "## CI cancelled twice

Run: ${RUN_URL} (attempt ${RUN_ATTEMPT}). Cancelled (job timeout or runner cancellation): ${cancelled}.

The failed jobs were already re-run once and were cancelled again, so this is not a test failure and rework cannot fix it. Escalating." || return 1
  gh pr edit "$PR" --repo "$GITHUB_REPOSITORY" --add-label needs-human --add-assignee tsebens
}

if [ -z "${CI_RECOVERY_LIB_ONLY:-}" ]; then recover; fi
