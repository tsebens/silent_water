#!/usr/bin/env bash
# Dev recovery: when a push run of ci.yml on dev finishes, compare its jobs with the previous completed dev push run.
# A job that went red to success unblocks the PRs that ci_verdict.sh parked with "same job red on dev": for each, the
# failed jobs of the PR's latest CI run are re-run once (`gh run rerun --failed`). Spec: docs/process.md, "CI".
# Runs from ci-recovery.yml (workflow_run, completed), from the default branch, never on PR code.
#
# Env: RUN_ID (the dev run), GITHUB_REPOSITORY. Any lookup that fails ends the script cleanly with no re-run.
# A PR run is re-run only if: its latest `## CI failed` comment names that run, says "same job red on dev" and lists a
# recovered job in that section, the run is not green, and it is on attempt 1 (a re-run bumps the attempt, so a second
# green dev run finds attempt 2 and leaves it alone).
set -uo pipefail

# Job names with a given conclusion for a run, one per line. Returns 1 if the lookup fails.
run_jobs() { # run_id conclusion-regex
  local out
  out=$(gh run view "$1" --repo "$GITHUB_REPOSITORY" --json jobs \
    --jq '.jobs[] | "\(.conclusion)\t\(.name)"') || return 1
  awk -F'\t' -v re="$2" '$1 ~ re { sub(/^[^\t]*\t/, ""); print }' <<<"$out"
}

recover() {
  [ -n "${RUN_ID:-}" ] || return 0
  local runs prev
  runs=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yml --branch dev --event push --status completed \
    --limit 10 --json databaseId --jq '.[].databaseId') || return 0
  prev=$(awk -v cur="$RUN_ID" '$1 + 0 < cur + 0 { print $1; exit }' <<<"$runs")   # newest older than this run
  [ -n "$prev" ] || return 0

  local now_ok before_red recovered="" job
  now_ok=$(run_jobs "$RUN_ID" '^success$') || return 0
  before_red=$(run_jobs "$prev" '^(failure|cancelled|timed_out)$') || return 0
  while IFS= read -r job; do
    [ -n "$job" ] && grep -qxF -- "$job" <<<"$now_ok" && recovered+="${job}"$'\n'
  done <<<"$before_red"
  [ -n "$recovered" ] || { echo "no job recovered on dev"; return 0; }

  local prs row pr head note waiting runid latest attempt concl
  prs=$(gh pr list --repo "$GITHUB_REPOSITORY" --base dev --state open --limit 100 \
    --json number,headRefName,comments) || return 0
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    pr=$(jq -r .number <<<"$row"); head=$(jq -r .head <<<"$row"); note=$(jq -r .note <<<"$row")
    # The jobs the note lists under "same job red on dev" (that section ends at the first blank line).
    waiting=$(awk '/^Failed jobs, same job red on dev:/ {on=1; next} on && /^$/ {exit} on {print}' <<<"$note" \
      | sed -n 's/^- `\(.*\)`: .*/\1/p')
    [ -n "$waiting" ] || continue
    while IFS= read -r job; do
      [ -n "$job" ] && grep -qxF -- "$job" <<<"$recovered" && break
      job=""
    done <<<"$waiting"
    [ -n "$job" ] || continue
    runid=$(sed -n 's|^Run: .*/actions/runs/\([0-9]*\).*|\1|p' <<<"$note" | head -n1)
    [ -n "$runid" ] || continue
    latest=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yml --branch "$head" --event pull_request \
      --limit 1 --json databaseId,attempt,conclusion --jq '.[0] // empty | "\(.databaseId) \(.attempt) \(.conclusion)"') || continue
    read -r latest attempt concl <<<"$latest"
    [ "$latest" = "$runid" ] || continue         # the note is about an older run
    [ "$concl" = "success" ] && continue
    [ "$attempt" = "1" ] || continue             # already re-run once
    echo "PR #$pr: re-running failed jobs of run $runid (dev recovered: ${job})"
    gh run rerun "$runid" --repo "$GITHUB_REPOSITORY" --failed || true
  done < <(jq -c '.[] | {number, head: .headRefName,
      note: ([.comments[].body | select(startswith("## CI failed"))] | last // "")}' <<<"$prs")
  return 0
}

if [ -z "${CI_DEV_RECOVERY_LIB_ONLY:-}" ]; then recover; fi
