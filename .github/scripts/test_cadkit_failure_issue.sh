#!/usr/bin/env bash
# Unit tests for cadkit_failure_issue.sh. No network: gh is stubbed (S_OPEN = number of an open issue, or empty).
set -uo pipefail
cd "$(dirname "$0")"
CALLS=$(mktemp)
gh() {
  if [ "$1 $2" = "issue list" ]; then echo "${S_OPEN:-}"; else case "$3" in [0-9]*) echo "gh $1 $2 $3" >>"$CALLS" ;; *) echo "gh $1 $2" >>"$CALLS" ;; esac; fi
}
export -f gh
CADKIT_ISSUE_LIB_ONLY=1 source ./cadkit_failure_issue.sh
export GITHUB_REPOSITORY=o/r RUN_URL=http://run SOURCE=nightly

fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $2"; echo "      actual:   $3"; fails=1; fi; }
run() { : >"$CALLS"; report "$1"; tr '\n' '|' <"$CALLS"; }

S_OPEN=""; check "fail, none open: create" "gh issue create|" "$(run fail)"
S_OPEN=5; check "fail, one open: comment" "gh issue comment 5|" "$(run fail)"
S_OPEN=5; check "ok, one open: comment and close" "gh issue comment 5|gh issue close 5|" "$(run ok)"
S_OPEN=""; check "ok, none open: nothing" "" "$(run ok)"
exit $fails
