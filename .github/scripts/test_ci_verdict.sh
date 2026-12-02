#!/usr/bin/env bash
# Unit tests for ci_verdict.sh. No network: gh is stubbed to record its calls.
# Usage: .github/scripts/test_ci_verdict.sh
set -uo pipefail
cd "$(dirname "$0")"

CALLS=$(mktemp)
gh() { echo "gh $*" >>"$CALLS"; }
export -f gh
CI_VERDICT_LIB_ONLY=1 source ./ci_verdict.sh

fails=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $(printf %q "$2")"; echo "      actual:   $(printf %q "$3")"; fails=1; fi
}
res() { # json, skip_ok -> "<rc>|<output>"
  local out rc
  out=$(NEEDS="$1" SKIP_OK="$2" decide); rc=$?
  echo "$rc|$out"
}
j() { jq -nc --arg a "$1" --arg b "$2" --arg c "$3" '{unit:{result:$a},net:{result:$b},cadkit:{result:$c}}'; }

check "all success"            "0|"                       "$(res "$(j success success success)" cadkit)"
check "gated job skipped ok"   "0|"                       "$(res "$(j success success skipped)" cadkit)"
check "other skipped fails"    "1|net: skipped"           "$(res "$(j success skipped success)" cadkit)"
check "gated skip not allowed" "1|cadkit: skipped"        "$(res "$(j success success skipped)" "")"
check "failure"                "1|unit: failure"          "$(res "$(j failure success success)" cadkit)"
check "cancelled"              "1|net: cancelled"         "$(res "$(j success cancelled success)" cadkit)"
check "timed out (cancelled)"  "1|unit: cancelled"        "$(res "$(j cancelled success skipped)" cadkit)"
check "several failures"       "1|unit: failure
net: cancelled"                                           "$(res "$(j failure cancelled success)" cadkit)"
check "unknown result fails"   "1|unit: weird"            "$(res "$(j weird success success)" cadkit)"
check "empty needs fails"      "1|no jobs reported"       "$(res '{}' cadkit)"
check "missing needs fails"    "1|no jobs reported"       "$(res '' cadkit)"
check "invalid json fails"     "1|needs is not valid JSON" "$(res 'nope' cadkit)"

export PR=7 GITHUB_REPOSITORY=o/r RUN_URL=http://run HEAD_SHA=abc
: >"$CALLS"; NEEDS="$(j success success skipped)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "apply pass: rc"     "0" "$rc"
check "apply pass: labels" "gh pr edit 7 --repo o/r --add-label ci-green" "$(cat "$CALLS")"

: >"$CALLS"; NEEDS="$(j failure success success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "apply arc fail: rc" "1" "$rc"
check "apply arc fail: comment names job" "1" "$(grep -c -- '- `unit`: failure' "$CALLS")"
check "apply arc fail: changes-requested" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"
check "apply arc fail: no ci-green" "0" "$(grep -c -- '--add-label ci-green' "$CALLS")"

: >"$CALLS"; NEEDS="$(j success cancelled success)" SKIP_OK=cadkit HEAD_REF=feature/x apply; rc=$?
check "apply other fail: rc" "1" "$rc"
check "apply other fail: comment posted" "1" "$(grep -c -- 'pr comment' "$CALLS")"
check "apply other fail: no label" "0" "$(grep -c -- '--add-label' "$CALLS")"

: >"$CALLS"; NEEDS="$(j success cancelled success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply >/dev/null; rc=$?
check "apply arc cancelled-only: rc" "1" "$rc"
check "apply arc cancelled-only: no gh calls" "0" "$(wc -l <"$CALLS")"
: >"$CALLS"; NEEDS="$(j failure cancelled success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "apply arc failure+cancelled: changes-requested" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"

# Dev-red handling. DEV_JOBS injects the dev lookup; unset it to exercise the gh path.
: >"$CALLS"; DEV_JOBS="unit" NEEDS="$(j failure success success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "dev-red same job: rc" "1" "$rc"
check "dev-red same job: note" "1" "$(grep -c -- 'same job red on dev' "$CALLS")"
check "dev-red same job: no changes-requested" "0" "$(grep -c -- '--add-label' "$CALLS")"

: >"$CALLS"; DEV_JOBS="unit" NEEDS="$(j success failure success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "green on dev: changes-requested" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"
check "green on dev: no dev note" "0" "$(grep -c -- 'same job red on dev' "$CALLS")"

: >"$CALLS"; DEV_JOBS="unit" NEEDS="$(j failure failure success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "X red on dev, Y not: changes-requested" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"
check "X red on dev, Y not: dev-red noted" "1" "$(grep -c -- 'Also red on dev' "$CALLS")"
check "X red on dev, Y not: no same-job note" "0" "$(grep -c -- 'same job red on dev' "$CALLS")"

# gh lookup path: stub answers run list / run view from DEV_RUNS / DEV_NAMES.
unset DEV_JOBS
gh() {
  echo "gh $*" >>"$CALLS"
  case "$*" in
    "run list"*) [ -n "${GH_FAIL:-}" ] && return 1; printf '%s' "${DEV_RUN:-}" ;;
    "run view"*) printf '%s' "${DEV_NAMES:-}" ;;
  esac
}
: >"$CALLS"; DEV_RUN=99 DEV_NAMES="unit" NEEDS="$(j failure success success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "lookup: same job red on dev" "0" "$(grep -c -- '--add-label' "$CALLS")"
: >"$CALLS"; DEV_RUN="" NEEDS="$(j failure success success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "lookup finds no run: rework" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"
: >"$CALLS"; GH_FAIL=1 NEEDS="$(j failure success success)" SKIP_OK=cadkit HEAD_REF=arc/1-x apply; rc=$?
check "lookup errors: rework" "1" "$(grep -c -- '--add-label changes-requested' "$CALLS")"

rm -f "$CALLS"
[ "$fails" -eq 0 ] && echo "all ci_verdict tests passed" || { echo "ci_verdict tests FAILED"; exit 1; }
