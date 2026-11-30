#!/usr/bin/env bash
# Unit tests for ci_recovery.sh. No network: gh is stubbed to record its calls.
set -uo pipefail
cd "$(dirname "$0")"
CALLS=$(mktemp)
gh() { echo "gh $*" >>"$CALLS"; }
export -f gh
CI_RECOVERY_LIB_ONLY=1 source ./ci_recovery.sh

fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $2"; echo "      actual:   $3"; fails=1; fi; }
run() { # attempt conclusion jobs-json [head_ref] [head_repo] [pr]
  : >"$CALLS"
  RUN_ID=99 RUN_ATTEMPT="$1" CONCLUSION="$2" JOBS="$3" HEAD_REF="${4:-arc/1-x}" HEAD_REPO="${5:-o/r}" PR="${6-7}" \
    GITHUB_REPOSITORY=o/r RUN_URL=http://run recover
  cat "$CALLS" | tr '\n' ' ' | sed 's/ *$//'
}
CANC='[{"name":"unit (0)","conclusion":"cancelled"},{"name":"cadkit","conclusion":"success"},{"name":"verdict","conclusion":"failure"}]'
FAIL='[{"name":"unit (0)","conclusion":"failure"},{"name":"cadkit","conclusion":"cancelled"},{"name":"verdict","conclusion":"failure"}]'
OK='[{"name":"unit (0)","conclusion":"success"},{"name":"verdict","conclusion":"success"}]'
OTHER='[{"name":"unit (0)","conclusion":"success"},{"name":"world-shot","conclusion":"cancelled"},{"name":"verdict","conclusion":"success"}]'

check "attempt 1 cancelled: rerun" "gh run rerun 99 --repo o/r --failed" "$(run 1 failure "$CANC")"
a=$(run 2 failure "$CANC")
check "attempt 2 cancelled: comment" "1" "$(grep -c 'pr comment 7' <<<"$a")"
check "attempt 2 cancelled: needs-human + assignee" "1" "$(grep -c -- '--add-label needs-human --add-assignee tsebens' <<<"$a")"
check "attempt 2 cancelled: no rerun" "0" "$(grep -c 'run rerun' <<<"$a")"
check "failure: nothing"   "" "$(run 1 failure "$FAIL")"
check "failure attempt 2: nothing" "" "$(run 2 failure "$FAIL")"
check "success: nothing"   "" "$(run 1 success "$OK")"
check "outside-verdict job cancelled: nothing" "" "$(run 1 failure "$OTHER")"
check "non-arc PR: nothing" "" "$(run 1 failure "$CANC" feature/x)"
check "fork PR: nothing"   "" "$(run 1 failure "$CANC" arc/1-x someone/r)"
check "no PR (push): nothing" "" "$(run 1 failure "$CANC" arc/1-x o/r "")"

rm -f "$CALLS"
[ "$fails" -eq 0 ] && echo "all ci_recovery tests passed" || { echo "ci_recovery tests FAILED"; exit 1; }
