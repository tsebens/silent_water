#!/usr/bin/env bash
# Unit tests for ci_dev_recovery.sh. No network: gh is stubbed from the S_* variables and records its calls.
set -uo pipefail
cd "$(dirname "$0")"
CALLS=$(mktemp)
gh() {
  case "$1 $2" in
    "run list")
      if [[ " $* " == *" --branch dev "* ]]; then
        [ -n "${S_FAIL_DEVLIST:-}" ] && return 1
        printf '%s\n' $S_DEV_RUNS
      else echo "$S_PR_RUN"; fi ;;
    "run view") [ -n "${S_FAIL_VIEW:-}" ] && return 1; if [ "$3" = 200 ]; then printf '%s\n' "$S_NOW"; else printf '%s\n' "$S_PREV"; fi ;;
    "pr list") echo "$S_PRS" ;;
    *) echo "gh $*" >>"$CALLS" ;;
  esac
}
export -f gh
CI_DEV_RECOVERY_LIB_ONLY=1 source ./ci_dev_recovery.sh

fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $2"; echo "      actual:   $3"; fails=1; fi; }
jobs() { # name:conclusion ... -> run_jobs input lines
  local o="" j; for j in "$@"; do o+="${j#*:}"$'\t'"${j%%:*}"$'\n'; done; printf '%s' "$o"
}
note() { # run-id header-line job...
  local id=$1 hdr=$2; shift 2; local l="" j; for j in "$@"; do l+="- \`$j\`: failure"$'\n'; done
  printf '## CI failed\n\nRun: https://github.com/o/r/actions/runs/%s (head abc).\n\n%s\n%s\nEvery failed job is also failing.\n' "$id" "$hdr" "$l"
}
prs() { jq -nc --arg b "$1" '[{number:7,headRefName:"arc/1-x",comments:[{body:"hi"},{body:$b}]}]'; }
run() { : >"$CALLS"; GITHUB_REPOSITORY=o/r RUN_ID=200 recover >/dev/null; tr '\n' ' ' <"$CALLS" | sed 's/ *$//'; }

SAME="Failed jobs, same job red on dev:"
export S_DEV_RUNS="200 150 100"
export S_NOW; S_NOW=$(jobs "unit (0):success" "cadkit:success")
export S_PREV; S_PREV=$(jobs "unit (0):failure" "cadkit:success")
export S_PR_RUN="300 1 failure"

# The stub for `run view` ignores --jq, so it returns "conclusion<TAB>name" lines; run_jobs' own filter is bypassed
# by overriding it here to read those lines directly.
run_jobs() { local s; if [ "$1" = 200 ]; then s=$S_NOW; else s=$S_PREV; fi
  [ -n "${S_FAIL_VIEW:-}" ] && return 1
  awk -F'\t' -v re="$2" '$1 ~ re { sub(/^[^\t]*\t/, ""); print }' <<<"$s"; }

S_PRS=$(prs "$(note 300 "$SAME" "unit (0)")")
check "recovered job X, PR waiting on X: rerun --failed" "gh run rerun 300 --repo o/r --failed" "$(run)"

S_PRS=$(prs "$(note 300 "$SAME" "cadkit")")
check "PR waiting on job still red / not recovered: nothing" "" "$(run)"

S_PRS=$(prs "$(note 300 "$SAME" "cadkit" "unit (0)")")
check "waiting on several incl. recovered: rerun" "gh run rerun 300 --repo o/r --failed" "$(run)"

S_PRS=$(prs "$(note 300 "Failed jobs:" "unit (0)")")
check "later note without 'same job red on dev': nothing" "" "$(run)"

S_PRS=$(prs "$(printf '## CI failed\n\nRun: https://github.com/o/r/actions/runs/300 (head abc).\n\nFailed jobs:\n- `cadkit`: failure\n\nAlso red on dev (not caused by this PR):\n- `unit (0)`: failure\n')")
check "job only in the 'also red on dev' list: nothing" "" "$(run)"

S_PRS=$(prs "$(note 300 "$SAME" "unit (0)")")
S_PR_RUN="300 1 success"; check "run already green: nothing" "" "$(run)"
S_PR_RUN="300 2 failure"; check "already re-run (attempt 2): nothing, idempotent" "" "$(run)"
S_PR_RUN="400 1 failure"; check "note is about an older run: nothing" "" "$(run)"
S_PR_RUN="300 1 failure"

S_PRS='[{"number":7,"headRefName":"arc/1-x","comments":[{"body":"hello"}]}]'
check "no CI failed note: nothing" "" "$(run)"

S_PRS=$(prs "$(note 300 "$SAME" "unit (0)")")
check "job lookup fails: nothing" "" "$(S_FAIL_VIEW=1 run)"
check "previous dev run lookup fails: nothing" "" "$(S_FAIL_DEVLIST=1 run)"
S_DEV_RUNS="200"; check "no previous dev run: nothing" "" "$(run)"
S_DEV_RUNS="200 150"; S_PREV=$(jobs "unit (0):success")
check "nothing was red on dev: nothing" "" "$(run)"

rm -f "$CALLS"
[ "$fails" -eq 0 ] && echo "all ci_dev_recovery tests passed" || { echo "ci_dev_recovery tests FAILED"; exit 1; }
