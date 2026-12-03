#!/usr/bin/env bash
# Unit tests for the pure parts of dispatch.sh (parsing and overlap). No network.
# Usage: .github/scripts/test_dispatch.sh
set -uo pipefail
cd "$(dirname "$0")"

gh() { echo "gh must not be called by these tests: gh $*" >&2; return 1; }
export -f gh
# shellcheck source=dispatch.sh
DISPATCH_LIB_ONLY=1 PIPELINE_PAUSED=false source ./dispatch.sh
set +e  # dispatch.sh sets -e; the tests below check non-zero returns deliberately

fails=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $(printf %q "$2")"; echo "      actual:   $(printf %q "$3")"; fails=1; fi
}

ARCS=$(cat <<'EOF'
[
  {"number": 1, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","ready"],
   "body": "Scope: x\nTouches: src/noise, `src/sub/`, tests/unit\nBlocked by: none\n"},
  {"number": 2, "created_at": "2026-01-02T00:00:00Z", "labels": ["arc","blocked"],
   "body": "**Touches:** src/noise/sources\n**Blocked by:** #1, #7 and Arc 3\n"},
  {"number": 3, "created_at": "2026-01-03T00:00:00Z", "labels": ["arc","claimed"],
   "body": "No touches line here.\n"},
  {"number": 4, "created_at": "2025-12-31T00:00:00Z", "labels": ["arc","ready"],
   "body": "Touches: docs\n"}
]
EOF
)

check "touches: comma list, backticks, trailing slash" $'src/noise\nsrc/sub\ntests/unit' "$(touches_of 1)"
check "touches: bold markdown" "src/noise/sources" "$(touches_of 2)"
check "touches: missing line is empty" "" "$(touches_of 3)"
check "arcs_with sorts oldest first" $'4\n1' "$(arcs_with ready)"
arc_has 1 ready; check "arc_has present" 0 $?
arc_has 1 blocked; check "arc_has absent" 1 $?

paths_overlap $'src/noise' $'src/noise/sources'; check "overlap: parent vs child" 0 $?
paths_overlap $'src/noise/sources' $'src/noise'; check "overlap: child vs parent" 0 $?
paths_overlap $'src/noise' $'src/noisemaker'; check "overlap: shared prefix is not a directory" 1 $?
paths_overlap $'src/noise\nsrc/sub' $'docs\nsrc/sub/pilot'; check "overlap: any pair" 0 $?
paths_overlap $'docs' $'src/noise'; check "overlap: disjoint" 1 $?
paths_overlap "" $'src/noise'; check "overlap: empty list" 1 $?
paths_overlap $'tests/unit' $'tests/unit'; check "overlap: shared tests/unit twice" 1 $?
paths_overlap $'docs' $'docs'; check "overlap: shared docs twice" 1 $?
paths_overlap $'tests/unit/test_a.gd' $'tests/unit/test_a.gd'; check "overlap: same test file" 0 $?
paths_overlap $'tests/unit/test_a.gd' $'tests/unit/test_b.gd'; check "overlap: different test files" 1 $?
paths_overlap $'tests/unit' $'tests/unit/test_a.gd'; check "overlap: shared dir vs its file" 1 $?
paths_overlap $'docs/process.md' $'docs/process.md'; check "overlap: same docs file" 0 $?
paths_overlap $'src/sub' $'src/sub/foo.gd'; check "overlap: src parent vs file" 0 $?
paths_overlap $'src/sub' $'src/noise'; check "overlap: src siblings" 1 $?

# blockers_of unions the body line with the native dependency API; stub the API call.
gh() { if [[ "$*" == *dependencies/blocked_by* ]]; then echo 9; echo 1; else return 1; fi; }
check "blockers: body numbers ∪ native, de-duplicated, sorted" $'1\n7\n9' "$(blockers_of 2)"
gh() { return 1; }
check "blockers: none and API failure" "" "$(blockers_of 1)"

# load_board on a board too large to pass to jq as one argument (#2125). The old code handed the accumulated list to
# jq with --argjson and failed with "Argument list too long" once it passed the kernel's 128 KiB per-argument limit.
BIG_PAGE=$(jq -nc '{data: {user: {projectV2: {id: "P", field: {id: "F", options: []},
  items: {pageInfo: {hasNextPage: true, endCursor: "c1"},
    nodes: [range(1; 2501) | {id: ("PVTI_lAHOABQ8i84BsPiszh" + (. | tostring)), status: {name: "Done"}, priority: null,
      content: {number: ., state: "CLOSED", repository: {nameWithOwner: "tsebens/silent_water"}}}]}}}}}')
LAST_PAGE=$(jq -nc '{data: {user: {projectV2: {id: "P", field: {id: "F", options: []},
  items: {pageInfo: {hasNextPage: false, endCursor: null},
    nodes: [{id: "PVTI_last", status: {name: "Ready"}, priority: {name: "Critical"},
      content: {number: 9001, state: "OPEN", repository: {nameWithOwner: "tsebens/silent_water"}}},
            {id: "PVTI_other", status: {name: "Ready"}, priority: null,
      content: {number: 9002, state: "OPEN", repository: {nameWithOwner: "someone/else"}}}]}}}}}')
gh() { if [[ "$*" == *after=c1* ]]; then echo "$LAST_PAGE"; else echo "$BIG_PAGE"; fi; }
OWNER=tsebens PROJECT_NUMBER=1 REPO=tsebens/silent_water load_board 2>/dev/null; rc=$?
check "load_board: large board loads" 0 "$rc"
check "load_board: every page, this repo only" 2501 "$(echo "$PROJECT_ITEMS" | jq 'length')"
check "load_board: board is past the per-argument limit" 1 "$([ "${#PROJECT_ITEMS}" -gt 131072 ] && echo 1 || echo 0)"
check "load_board: last page's item kept" "Critical Ready" "$(echo "$PROJECT_ITEMS" | jq -r '.[] | select(.number == 9001) | "\(.priority) \(.status)"')"
gh() { return 1; }

# start_development names the run after the arc: arc number plus the title from the ARCS snapshot.
SAVED_ARCS="$ARCS"
ARCS='[{"number":51,"title":"M9.1 · Say \"hi\" & `go`","created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]}]'
check "arc_title: from the snapshot, quotes kept" 'M9.1 · Say "hi" & `go`' "$(arc_title 51)"
check "arc_title: unknown arc is empty" "" "$(arc_title 52)"
GH_ARGS_FILE=$(mktemp)
gh() { if [ "$1" = workflow ]; then printf '%s\n' "$@" >"$GH_ARGS_FILE"; fi; return 0; }
sleep() { :; }
REPO=o/r DEFAULT_BRANCH=dev DEVELOPMENT_WORKFLOW=role-development.yml start_development 51 >/dev/null
check "start_development: passes arc and title inputs" $'-f\narc=51\n-f\ntitle=M9.1 · Say "hi" & `go`' "$(tail -n 4 "$GH_ARGS_FILE")"
unset -f sleep
rm -f "$GH_ARGS_FILE"
ARCS="$SAVED_ARCS"

check "concept_status: design is Backlog" "Backlog" "$(concept_status $'design')"
check "concept_status: design beats plan-approved" "Backlog" "$(concept_status $'concept\ndesign\nplan-approved')"
check "concept_status: plan-approved is In progress" "In progress" "$(concept_status $'concept\nplan-approved')"
check "concept_status: plain concept is Backlog" "Backlog" "$(concept_status $'concept')"

# closable_concepts: arcs in any state, linked by the "Concept: #n" line.
CONCEPTS_FIX='[{"number":10,"labels":["concept","plan-approved"]},{"number":11,"labels":["concept","plan-approved"]},
  {"number":12,"labels":["concept","plan-approved"]},{"number":13,"labels":["concept","plan-approved","needs-human"]},
  {"number":14,"labels":["concept"]}]'
ARCS_FIX='[{"number":20,"state":"closed","body":"Touches: x\nConcept: #10\n"},
  {"number":21,"state":"closed","body":"**Concept:** #10\n"},
  {"number":22,"state":"closed","body":"Concept: #11\n"},
  {"number":23,"state":"open","body":"Concept: #11\n"},
  {"number":24,"state":"closed","body":"Concept: #13\n"},
  {"number":25,"state":"closed","body":"Concept: #14\n"},
  {"number":26,"state":"closed","body":"Mentions #12 in Scope\nConcept: #99\n"}]'
check "closable: all arcs closed closes; open arc, no arcs, needs-human, unapproved stay" "10" "$(closable_concepts "$CONCEPTS_FIX" "$ARCS_FIX")"
check "closable: already-closed concepts are not in the open list (idempotent)" "" "$(closable_concepts '[]' "$ARCS_FIX")"

# The pass itself: closes with reason completed, logs the line; dry run logs without closing.
CALLS=$(mktemp)
gh() { if [[ "$*" == "api repos/$REPO/issues/10 --jq .state" ]]; then echo open; else echo "gh $*" >>"$CALLS"; fi; }
out=$(close_finished_concepts "$CONCEPTS_FIX" "$ARCS_FIX")
check "close pass: closes only #10 with reason completed" "gh issue close 10 -R $REPO --reason completed" "$(cat "$CALLS")"
check "close pass: log line" "  closing concept #10: all arcs closed" "$out"
: >"$CALLS"
DRY_RUN=true
out=$(close_finished_concepts "$CONCEPTS_FIX" "$ARCS_FIX")
check "dry run: nothing closed" "" "$(cat "$CALLS")"
check "dry run: would-close line logged" $'  closing concept #10: all arcs closed\n    (dry) gh issue close 10 -R '"$REPO"' --reason completed' "$out"
DRY_RUN=false

# Concept already closed since the snapshot: no close call, logged, returns 0.
: >"$CALLS"
gh() { if [[ "$*" == *"issues/10 --jq .state" ]]; then echo closed; else echo "gh $*" >>"$CALLS"; fi; }
out=$(close_finished_concepts "$CONCEPTS_FIX" "$ARCS_FIX"); rc=$?
check "already closed: no close call" "" "$(cat "$CALLS")"
check "already closed: logged" "  concept #10 already closed" "$out"
check "already closed: returns 0" 0 $rc

# The close call itself fails: logged and swallowed.
gh() { if [[ "$*" == *"issues/10 --jq .state" ]]; then echo open; else return 1; fi; }
out=$(close_finished_concepts "$CONCEPTS_FIX" "$ARCS_FIX"); rc=$?
check "close failure: logged" $'  closing concept #10: all arcs closed\n    closing concept #10 failed; continuing' "$out"
check "close failure: returns 0" 0 $rc
rm -f "$CALLS"

# closable_milestones: title `M<n> · …`, all sub-issues closed, past the quiet period. The sub-issue lookup is stubbed.
NOW=$(date -u -d 2026-01-10T00:00:00Z +%s)
MILESTONES_FIX='[{"number":50,"title":"M1 · done long ago","labels":[],"sub_issues_summary":{"total":3,"completed":3}},
  {"number":51,"title":"M2 · one still open","labels":[],"sub_issues_summary":{"total":3,"completed":2}},
  {"number":52,"title":"M3 · no sub-issues yet","labels":[],"sub_issues_summary":{"total":0,"completed":0}},
  {"number":53,"title":"M4 · finished an hour ago","labels":[],"sub_issues_summary":{"total":1,"completed":1}},
  {"number":54,"title":"M5 · needs a human","labels":["needs-human"],"sub_issues_summary":{"total":1,"completed":1}},
  {"number":55,"title":"M6.1 · an arc, not a milestone","labels":["arc"],"sub_issues_summary":{"total":1,"completed":1}},
  {"number":56,"title":"Concept: not a milestone","labels":["concept"],"sub_issues_summary":{"total":2,"completed":2}},
  {"number":57,"title":"M7 · summary missing","labels":[]}]'
gh() {
  case "$*" in
    *issues/50/sub_issues*) printf '2026-01-01T00:00:00Z\n2025-12-30T00:00:00Z\n' ;;
    *issues/53/sub_issues*) echo 2026-01-09T23:00:00Z ;;
    *) echo "gh must not be called here: gh $*" >&2; return 1 ;;
  esac
}
check "milestones: only finished, quiet, unlabelled parents close" "50" "$(closable_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null)"
check "milestones: a young finish is logged (stderr), not closed" "  milestone #53 finished 1h ago; closing after 24h" "$(closable_milestones "$MILESTONES_FIX" "$NOW" 2>&1 >/dev/null)"
MILESTONE_QUIET_HOURS=0
check "milestones: quiet period 0 closes the young one too" $'50\n53' "$(closable_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null)"
MILESTONE_QUIET_HOURS=24
is_milestone_title "M10 · Asset Studio"; check "milestone title: M<n> · name" 0 $?
is_milestone_title "M10.3 · Arc"; check "milestone title: arc is not one" 1 $?

# The pass: closes with reason completed; dry run logs; already closed and failures are logged and swallowed.
CALLS=$(mktemp)
gh() {
  case "$*" in
    *issues/50/sub_issues*) echo 2026-01-01T00:00:00Z ;;
    *issues/53/sub_issues*) echo 2026-01-09T23:00:00Z ;;
    *"issues/50 --jq .state") echo open ;;
    *) echo "gh $*" >>"$CALLS" ;;
  esac
}
out=$(close_finished_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null)
check "milestone pass: closes only #50 with reason completed" "gh issue close 50 -R $REPO --reason completed" "$(cat "$CALLS")"
check "milestone pass: log line" 1 "$(grep -c '^  closing milestone #50: all sub-issues closed$' <<<"$out")"
: >"$CALLS"
DRY_RUN=true
out=$(close_finished_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null)
check "milestone dry run: nothing closed" "" "$(cat "$CALLS")"
check "milestone dry run: would-close logged" 1 "$(grep -c "(dry) gh issue close 50 -R $REPO --reason completed" <<<"$out")"
DRY_RUN=false
: >"$CALLS"
gh() { case "$*" in *issues/50/sub_issues*) echo 2026-01-01T00:00:00Z ;; *sub_issues*) echo 2026-01-09T23:00:00Z ;; *"issues/50 --jq .state") echo closed ;; *) echo "gh $*" >>"$CALLS" ;; esac; }
out=$(close_finished_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null); rc=$?
check "milestone already closed: no close call" "" "$(cat "$CALLS")"
check "milestone already closed: logged" 1 "$(grep -c '^  milestone #50 already closed$' <<<"$out")"
check "milestone already closed: returns 0" 0 $rc
gh() { case "$*" in *issues/50/sub_issues*) echo 2026-01-01T00:00:00Z ;; *sub_issues*) echo 2026-01-09T23:00:00Z ;; *"issues/50 --jq .state") echo open ;; *) return 1 ;; esac; }
out=$(close_finished_milestones "$MILESTONES_FIX" "$NOW" 2>/dev/null); rc=$?
check "milestone close failure: logged" 1 "$(grep -c '^    closing milestone #50 failed; continuing$' <<<"$out")"
check "milestone close failure: returns 0" 0 $rc
# A sub-issue lookup that fails (or finds nothing closed) never closes.
gh() { case "$*" in *sub_issues*) return 1 ;; *) echo "gh $*" >>"$CALLS" ;; esac; }
: >"$CALLS"
check "milestones: failed sub-issue lookup closes nothing" "" "$(closable_milestones "$MILESTONES_FIX" "$NOW")"
rm -f "$CALLS"

# Stray ready: an arc with ready + claimed (or in-review) loses ready and is not claimed again.
ARCS='[{"number":30,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","ready","claimed"]},
  {"number":31,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","ready","in-review"]},
  {"number":32,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","ready"]}]'
CALLS=$(mktemp)
gh() { echo "gh $*" >>"$CALLS"; }
out=$(drop_stray_ready 30); rc=$?
check "stray ready: claimed arc returns 0 (not claimed again)" 0 $rc
check "stray ready: log line" $'  #30 already in flight; dropping stray ready\n    #30 -ready' "$out"
check "stray ready: only ready removed" "gh issue edit 30 -R $REPO --remove-label ready" "$(cat "$CALLS")"
: >"$CALLS"
drop_stray_ready 31 >/dev/null; check "stray ready: in-review arc dropped" 0 $?
drop_stray_ready 32 >/dev/null; check "stray ready: plain ready arc is left alone" 1 $?
check "stray ready: plain ready arc untouched" "gh issue edit 31 -R $REPO --remove-label ready" "$(cat "$CALLS")"
rm -f "$CALLS"

# Orphan recovery. gh is stubbed by endpoint; comment lookups return the already-jq-filtered "<created_at> <run id>".
ARCS='[{"number":40,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]},
  {"number":41,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]},
  {"number":42,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]},
  {"number":43,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]},
  {"number":44,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed"]},
  {"number":45,"created_at":"2026-01-01T00:00:00Z","body":"","labels":["arc","claimed","needs-human"]}]'
OLD=2026-01-01T00:00:00Z
FUTURE=2099-01-01T00:00:00Z
CALLS=$(mktemp)
gh() {
  case "$*" in
    *"--jq .[].body"*) if [[ "$*" == *issues/44/comments* ]]; then echo "x $ORPHAN_MARKER"; fi ;;
    *issues/40/comments*) echo "$OLD 900" ;;    # cancelled run
    *issues/41/comments*) echo "$OLD 901" ;;    # in-progress run
    *issues/42/comments*) echo "$OLD 902" ;;    # open PR, dead run
    *issues/43/comments*) echo "$FUTURE 903" ;; # young claim
    *issues/44/comments*) echo "$OLD 904" ;;    # dead run, already reverted once
    *actions/runs/901*) echo in_progress ;;
    *actions/runs/90[0234]*) echo completed ;;
    *) echo "gh $*" >>"$CALLS" ;;
  esac
}
out=$(recover_orphans "42")
check "orphan: dead run is logged" 1 "$(grep -c '#40 is an orphan' <<<"$out")"
check "orphan: claimed -> ready in one edit" 1 "$(grep -c 'gh issue edit 40 -R '"$REPO"' --remove-label claimed --add-label ready' "$CALLS")"
check "orphan: comment carries marker" 1 "$(grep -zc 'gh issue comment 40.*dispatcher:orphan-reverted' "$CALLS")"
check "orphan: live run left alone" 0 "$(grep -c 'issue [a-z]* 41 ' "$CALLS")"
check "orphan: open PR left alone" 0 "$(grep -c 'issue [a-z]* 42 ' "$CALLS")"
check "orphan: young claim left alone" 0 "$(grep -c 'issue [a-z]* 43 ' "$CALLS")"
check "orphan: second orphaning escalates" 1 "$(grep -c 'gh issue edit 44 -R '"$REPO"' --add-label needs-human --add-assignee tsebens' "$CALLS")"
check "orphan: second orphaning not reverted" 0 "$(grep -c 'edit 44 .*--add-label ready' "$CALLS")"
check "orphan: needs-human arc skipped" 0 "$(grep -c 'issue [a-z]* 45 ' "$CALLS")"
check "orphan: only existing labels used" 0 "$(grep -- '--add-label' "$CALLS" | grep -cvE -- '--add-label (ready|needs-human)')"
: >"$CALLS"
DRY_RUN=true
out=$(recover_orphans "42")
check "orphan dry run: nothing mutated" "" "$(cat "$CALLS")"
check "orphan dry run: plans revert and comment" 1 "$(grep -c '^    #40 comment: orphan notice' <<<"$out")"
check "orphan dry run: plans revert to ready" 1 "$(grep -c '^    #40 -claimed +ready' <<<"$out")"
DRY_RUN=false
rm -f "$CALLS"

# ---------------------------------------------------------------------------
# Never promote an arc with open blockers (#575; incident #564: #560 and #561 were promoted while blocked).
# A stateful stub: ISSUES maps number -> state; BODY_OF maps arc -> body; DEPS_OF maps arc -> native blockers.
# ---------------------------------------------------------------------------
CALLS=$(mktemp)
declare -A ISSUE_STATE BODY_OF DEPS_OF
FAIL_BODY="" FAIL_DEPS="" FAIL_ISSUE=""
gh() {
  case "$*" in
    api\ repos/*/issues/*/dependencies/blocked_by*)
      n=${2##*issues/}; n=${n%%/*}
      [ "$n" = "$FAIL_DEPS" ] && return 1
      [ -n "${DEPS_OF[$n]:-}" ] && tr ' ' '\n' <<<"${DEPS_OF[$n]}"; return 0 ;;
    api\ repos/*/issues/*)
      n=${2##*issues/}
      if [[ "$*" == *--jq\ .state* ]]; then
        [ "$n" = "$FAIL_ISSUE" ] && return 1
        echo "${ISSUE_STATE[$n]:-open}"
      else
        [ "$n" = "$FAIL_BODY" ] && return 1
        printf '%s\n' "${BODY_OF[$n]:-}"
      fi ;;
    *) echo "gh $*" >>"$CALLS" ;;
  esac
}
reset_incident() {
  : >"$CALLS"; FAIL_BODY="" FAIL_DEPS="" FAIL_ISSUE=""
  ISSUE_STATE=([557]=open [558]=open [560]=open [9]=closed); BODY_OF=(); DEPS_OF=()
  BODY_OF[560]=$'Touches: x\nBlocked by: #557\n'
  BODY_OF[561]=$'Blocked by: #558, #560\n'
  BODY_OF[570]=$'Blocked by: none\n'
  BODY_OF[571]=$'Blocked by: #9\n'
  PROJECT_ITEMS='[{"item_id":"I560","number":560,"state":"OPEN","status":"Ready"},{"item_id":"I570","number":570,"state":"OPEN","status":"Ready"}]'
  STATUS_OPTIONS='[{"id":"OPT_READY","name":"Ready"},{"id":"OPT_BACKLOG","name":"Backlog"}]'
  PROJECT_ID=P; STATUS_FIELD_ID=F
}
promoted() { grep -c -- "--add-label \(ready\|claimed\)" "$CALLS"; }

# 1. The incident: blocked arc, open blocker, board Status Ready -> neither ready nor claimed.
reset_incident
ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I560","number":560,"state":"OPEN","status":"Ready"}]'
out=$(mirror_board_ready)
check "incident: open blocker + board Ready is not promoted" 0 "$(promoted)"
check "incident: blocked label kept" 0 "$(grep -c -- '--remove-label blocked' "$CALLS")"
check "incident: skip is logged" 1 "$(grep -c '#560 is Ready on the board but has open blockers (#557)' <<<"$out")"
# Same arc with no `blocked` label (automation put it in Ready): it gets `blocked`, never `ready`.
ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc"],"body":""}]'
: >"$CALLS"; mirror_board_ready >/dev/null
check "incident: unlabelled arc gets blocked, not ready" "gh issue edit 560 -R $REPO --add-label blocked" "$(cat "$CALLS")"

# 2. No open blockers + board Ready: still promoted.
reset_incident
ARCS='[{"number":570,"created_at":"2026-11-26T04:13:13Z","labels":["arc"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I570","number":570,"state":"OPEN","status":"Ready"}]'
mirror_board_ready >/dev/null
check "promote: no open blockers, board Ready -> ready" "gh issue edit 570 -R $REPO --add-label ready" "$(cat "$CALLS")"
reset_incident
ARCS='[{"number":571,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I571","number":571,"state":"OPEN","status":"Ready"}]'
mirror_board_ready >/dev/null
check "promote: closed blockers, blocked arc on board Ready -> blocked off, ready on" $'gh issue edit 571 -R '"$REPO"' --remove-label blocked --add-label ready' "$(cat "$CALLS")"

# 3. A failed or untrustworthy blocker read is an open blocker, in both steps.
for case in "body:560" "deps:560" "issue:557"; do
  reset_incident
  ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
  PROJECT_ITEMS='[{"item_id":"I560","number":560,"state":"OPEN","status":"Ready"}]'
  case "${case%%:*}" in
    body) FAIL_BODY=560 ;;
    deps) FAIL_DEPS=560; ISSUE_STATE[557]=closed ;;
    issue) FAIL_ISSUE=557 ;;
  esac
  mirror_board_ready >/dev/null; unblock_arcs >/dev/null
  check "failed read (${case%%:*}): neither step promotes" 0 "$(promoted)"
done
for pair in "empty body|" "no Blocked by line|Scope: only" "blank Blocked by line|Blocked by:" "blank bold line|**Blocked by:** "; do
  reset_incident; BODY_OF[560]="${pair#*|}"; ISSUE_STATE[557]=closed
  ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
  PROJECT_ITEMS='[{"item_id":"I560","number":560,"state":"OPEN","status":"Ready"}]'
  mirror_board_ready >/dev/null; unblock_arcs >/dev/null
  check "untrustworthy read (${pair%%|*}): neither step promotes" 0 "$(promoted)"
done
# The snapshot body in ARCS is never trusted: a stale empty snapshot with a fresh open blocker stays blocked.
reset_incident
ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":"Blocked by: none"}]'
unblock_arcs >/dev/null
check "step 2 reads the body fresh, not from the snapshot" 0 "$(promoted)"

# 4. A blocked arc left by step 1 is promoted by the Unblock step once its blockers close.
reset_incident
ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I560","number":560,"state":"OPEN","status":"Ready"}]'
mirror_board_ready >/dev/null; unblock_arcs >/dev/null
check "left blocked: still not promoted while open" 0 "$(promoted)"
ISSUE_STATE[557]=closed; : >"$CALLS"
out=$(unblock_arcs)
check "unblock: once blockers close, blocked -> ready and board Ready" \
  $'gh issue edit 560 -R '"$REPO"$' --remove-label blocked --add-label ready\ngh api graphql -f project=P -f item=I560 -f field=F -f option=OPT_READY -f query=\n    mutation($project: ID!, $item: ID!, $field: ID!, $option: String!) {\n      updateProjectV2ItemFieldValue(input: {projectId: $project, itemId: $item, fieldId: $field,\n        value: {singleSelectOptionId: $option}}) { projectV2Item { id } }\n    }' "$(cat "$CALLS")"
# Native dependencies count too.
reset_incident; DEPS_OF[560]="558"
ARCS='[{"number":560,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
ISSUE_STATE[557]=closed; unblock_arcs >/dev/null
check "native open dependency blocks" 0 "$(promoted)"

# 5. A malformed `Blocked by:` line blocks: not promoted, not claimed, escalated to needs-human.
malformed_case() { # name body
  reset_incident; BODY_OF[580]="$2"
  ARCS='[{"number":580,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
  PROJECT_ITEMS='[{"item_id":"I580","number":580,"state":"OPEN","status":"Ready"}]'
  unblock_arcs >/dev/null
  check "malformed ($1): not promoted by Unblock" 0 "$(promoted)"
  : >"$CALLS"; mirror_board_ready >/dev/null
  check "malformed ($1): not promoted by Ready mirror" 0 "$(promoted)"
  check "malformed ($1): needs-human added" 1 "$(grep -c -- '--add-label needs-human' "$CALLS")"
  check "malformed ($1): tsebens assigned" 1 "$(grep -c -- '--add-assignee tsebens' "$CALLS")"
}
malformed_case "bare hashes" $'Blocked by: #, #\n'
malformed_case "Arc N" $'Blocked by: #5, Arc 2\n'
malformed_case "stray words" $'Blocked by: #1, #7 and Arc 3\n'
reset_incident; BODY_OF[581]=$'Blocked by: #5, Arc 2\n'; ISSUE_STATE[5]=closed
check "open_blockers_of prints the malformed token" "?malformed-blocked-by-line" "$(open_blockers_of 581)"
# Claim step: a ready arc with a malformed line is neither claimed nor left unescalated.
reset_incident; BODY_OF[582]=$'Blocked by: #\n'
out=$(escalate_if_malformed 582 "$(open_blockers_of 582)"); rc=$?
check "escalate_if_malformed: returns 0 for a malformed line" 0 $rc
check "escalate_if_malformed: needs-human and assignee" 2 "$(grep -c 'needs-human\|add-assignee tsebens' "$CALLS")"
# The escalation comment suggests the concept's other arcs.
reset_incident; BODY_OF[590]=$'Blocked by: Arc 2\nConcept: #936\n'
ARCS='[{"number":590,"title":"A","labels":["arc"],"body":"Blocked by: Arc 2\nConcept: #936\n"},{"number":591,"title":"M1.2 · Sibling","labels":["arc"],"body":"Concept: #936\n"},{"number":592,"title":"Other","labels":["arc"],"body":"Concept: #9360\n"}]'
escalate_if_malformed 590 "$(open_blockers_of 590)" >/dev/null
check "escalation comment suggests sibling arcs only" "1:0:0" "$(grep -c -- '- #591 M1.2 · Sibling' "$CALLS"):$(grep -c -- '- #592' "$CALLS"):$(grep -c -- '- #590' "$CALLS")"
# Well-formed lines still promote.
for pair in "none|Blocked by: none" "closed|Blocked by: #5" "bold|**Blocked by:** #5, #9"; do
  reset_incident; ISSUE_STATE[5]=closed; BODY_OF[583]="${pair#*|}"
  ARCS='[{"number":583,"created_at":"2026-11-26T04:13:13Z","labels":["arc","blocked"],"body":""}]'
  unblock_arcs >/dev/null
  check "well-formed (${pair%%|*}): still promotes" 1 "$(grep -c -- '--add-label ready' "$CALLS")"
done

# ---------------------------------------------------------------------------
# #643: an open status is never written onto a closed issue; step 5 logs reopen and merged-close anomalies.
# ---------------------------------------------------------------------------
writes() { grep -c '^gh api graphql -f project' "$CALLS"; }
PR_LABELS='[]'
ALL_OPTIONS='[{"id":"OPT_INPROG","name":"In progress"},{"id":"OPT_REVIEW","name":"In review"},{"id":"OPT_DONE","name":"Done"}]'

# Closed item (snapshot) with a stale in-review label: no open-status write.
reset_incident
ARCS='[{"number":600,"created_at":"2026-11-26T04:13:13Z","labels":["arc","in-review"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I600","number":600,"state":"CLOSED","status":"Done"}]'
ISSUE_STATE[600]=closed; STATUS_OPTIONS="$ALL_OPTIONS"
out=$(project_arc_labels)
check "closed + stale in-review: no board write" 0 "$(writes)"
check "closed + stale in-review: skip logged" 1 "$(grep -c "#600 is closed" <<<"$out")"
# Even if Status somehow reads differently, the snapshot guard holds.
PROJECT_ITEMS='[{"item_id":"I600","number":600,"state":"CLOSED","status":"In progress"}]'
: >"$CALLS"; project_arc_labels >/dev/null
check "closed (snapshot) with another status: no board write" 0 "$(writes)"

# Snapshot says open, fresh REST read says closed: no write.
reset_incident
ARCS='[{"number":601,"created_at":"2026-11-26T04:13:13Z","labels":["arc","in-review"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I601","number":601,"state":"OPEN","status":"In progress"}]'
ISSUE_STATE[601]=closed; STATUS_OPTIONS="$ALL_OPTIONS"
out=$(project_arc_labels)
check "fresh read closed, snapshot open: no write" 0 "$(writes)"
check "fresh read closed: skip logged" 1 "$(grep -c "#601 is closed (fresh read)" <<<"$out")"
# A failed fresh read skips too; an open one writes.
reset_incident; FAIL_ISSUE=601; STATUS_OPTIONS="$ALL_OPTIONS"
ARCS='[{"number":601,"created_at":"2026-11-26T04:13:13Z","labels":["arc","in-review"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I601","number":601,"state":"OPEN","status":"In progress"}]'
project_arc_labels >/dev/null
check "fresh read fails: no write" 0 "$(writes)"
reset_incident; STATUS_OPTIONS="$ALL_OPTIONS"
ARCS='[{"number":601,"created_at":"2026-11-26T04:13:13Z","labels":["arc","in-review"],"body":""}]'
PROJECT_ITEMS='[{"item_id":"I601","number":601,"state":"OPEN","status":"In progress"}]'
project_arc_labels >/dev/null
check "fresh read open: write happens" 1 "$(writes)"
# Done is still written for a closed issue.
reset_incident; STATUS_OPTIONS="$ALL_OPTIONS"
PROJECT_ITEMS='[{"item_id":"I602","number":602,"state":"CLOSED","status":"In progress"}]'
ISSUE_STATE[602]=closed
set_board_status 602 Done >/dev/null
check "Done is written to a closed issue" 1 "$(writes)"

# Step 5 anomalies.
T_REOPEN='[{"event":"closed","created_at":"2026-11-26T10:00:00Z"},{"event":"reopened","created_at":"2026-11-26T10:00:30Z"}]'
T_SLOW='[{"event":"closed","created_at":"2026-11-26T10:00:00Z"},{"event":"reopened","created_at":"2026-11-26T11:00:00Z"}]'
T_MERGED='[{"event":"cross-referenced","created_at":"2026-11-26T10:00:00Z","merged_at":"2026-11-26T10:00:00Z","body":"Closes #650\n"}]'
T_MENTION='[{"event":"cross-referenced","created_at":"2026-11-26T10:00:00Z","merged_at":"2026-11-26T10:00:00Z","body":"Refs #650\n"},{"event":"cross-referenced","created_at":"2026-11-26T10:00:00Z","merged_at":null,"body":"Closes #650"}]'
check "anomaly: closed then reopened within a minute" "  anomaly: open arc #650 was closed then reopened within a minute" "$(log_arc_anomalies 650 "$T_REOPEN")"
check "anomaly: slow reopen is normal" "" "$(log_arc_anomalies 650 "$T_SLOW")"
check "anomaly: merged PR with Closes" "  anomaly: open arc #650 has a PR merged at 2026-11-26T10:00:00Z with Closes #650" "$(log_arc_anomalies 650 "$T_MERGED")"
check "anomaly: Refs or unmerged PR is not one" "" "$(log_arc_anomalies 650 "$T_MENTION")"
check "anomaly: Closes #65 does not match #650" "" "$(log_arc_anomalies 65 "$T_MERGED")"

# swap_label: exactly one gh call, carrying both flags.
CALLS=$(mktemp)
gh() { echo "gh $*" >>"$CALLS"; }
: >"$CALLS"; swap_label 7 blocked ready >/dev/null
check "swap_label: one gh call" 1 "$(grep -c . "$CALLS")"
check "swap_label: remove and add in one edit" "gh issue edit 7 -R $REPO --remove-label blocked --add-label ready" "$(cat "$CALLS")"
DRY_RUN=true; : >"$CALLS"; swap_label 7 blocked ready >/dev/null; DRY_RUN=false
check "swap_label: dry run makes no call" "" "$(cat "$CALLS")"

# Stranded arcs: arc but no state label. needs-human arcs are left alone.
SAVED_ARCS="$ARCS"
ARCS='[
  {"number": 30, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc"], "body": ""},
  {"number": 31, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","needs-human"], "body": ""},
  {"number": 34, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 35, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","claimed"], "body": ""}
]'
: >"$CALLS"
gh() { if [[ "$*" == *"/comments"* ]]; then return 0; else echo "gh $*" >>"$CALLS"; fi; }
recover_stranded >/dev/null
check "stranded: only the bare arc is put back on blocked, with the marker" \
  $'gh issue edit 30 -R '"$REPO"$' --add-label blocked\ngh issue comment 30 -R '"$REPO"' --body Dispatcher: this open arc carried none of `blocked`, `ready`, `claimed` or `in-review` (a label swap was probably interrupted); putting it back on `blocked`. Unblock promotes it if its blockers are closed. A second stranding escalates to `needs-human`.
'"$STRANDED_MARKER" "$(cat "$CALLS")"
: >"$CALLS"
gh() { if [[ "$*" == *"/comments"* ]]; then echo "$STRANDED_MARKER"; else echo "gh $*" >>"$CALLS"; fi; }
recover_stranded >/dev/null
check "stranded twice: escalates to needs-human, never blocked/ready/claimed" \
  $'gh issue comment 30 -R '"$REPO"$' --body Dispatcher: this arc lost its state label again (it was already put back on `blocked` once), so it needs a human.\ngh issue edit 30 -R '"$REPO"' --add-label needs-human --add-assignee tsebens' "$(cat "$CALLS")"
ARCS="$SAVED_ARCS"


# Stalled reviews: an in-review arc, PR with no pipeline label, dead CI run older than the threshold.
SAVED_ARCS="$ARCS"; STALL_MINUTES=45
ARCS='[
  {"number": 40, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 41, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 42, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 43, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 44, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
  {"number": 45, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""}
]'
NOW=$(date -u -d 2026-11-30T12:00:00Z +%s)
OLD=2026-11-30T10:00:00Z; YOUNG=2026-11-30T11:40:00Z
mkprs() { # arc sha labels-json updated
  printf '{"number":%s,"arc":%s,"sha":"s%s","labels":%s,"updated_at":"%s"}' "$1$1" "$1" "$1" "$3" "$4"; }
# run lines by sha: "<id> <status> <conclusion> <attempt> <updated_at>"
declare -A RUNLINE
gh() {
  if [[ "$*" == "api repos/"*"actions/runs?head_sha="* ]]; then
    local sha=${2##*head_sha=}; sha=${sha%%&*}; [ -n "${RUNLINE[$sha]:-}" ] && echo "${RUNLINE[$sha]}"; return 0
  fi
  echo "gh $*" >>"$CALLS"
}
RUNLINE[s40]="900 completed cancelled 1 $OLD"
RUNLINE[s41]="901 completed cancelled 2 $OLD"
RUNLINE[s42]="902 completed cancelled 1 $OLD"
RUNLINE[s43]="903 in_progress - 1 $OLD"
RUNLINE[s44]="904 completed failure 1 $YOUNG"
PRS="[$(mkprs 40 x '["x"]' $OLD),$(mkprs 41 x '[]' $OLD),$(mkprs 42 x '["ci-green"]' $OLD),$(mkprs 43 x '[]' $OLD),$(mkprs 44 x '[]' $YOUNG),$(mkprs 45 x '[]' $OLD)]"
: >"$CALLS"
recover_stalled_reviews "$PRS" "$NOW" >/dev/null
EXPECT=$'gh run rerun 900 --repo '"$REPO"$' --failed\ngh pr comment 4141 --repo '"$REPO"' --body Dispatcher: this PR has had no pipeline label for more than 45 minutes and its CI run 901 (cancelled, attempt 2) was already re-run once without result, so it needs a human.
'"$STALL_MARKER"$'\ngh pr edit 4141 --repo '"$REPO"$' --add-label needs-human --add-assignee tsebens\ngh pr comment 4545 --repo '"$REPO"' --body Dispatcher: this PR has had no pipeline label for more than 45 minutes and its CI has produced no run, so it needs a human.
'"$STALL_MARKER"$'\ngh pr edit 4545 --repo '"$REPO"' --add-label needs-human --add-assignee tsebens'
EXPECT=${EXPECT//\\n/$'\n'}
check "stalled: rerun once; second stall and no run escalate; labelled, running and young PRs untouched" "$EXPECT" "$(cat "$CALLS")"
# Idempotent: the escalated PRs now carry needs-human and the rerun one is running again.
RUNLINE[s40]="900 in_progress - 2 $OLD"
PRS="[$(mkprs 40 x '["x"]' $OLD),$(mkprs 41 x '["needs-human"]' $OLD),$(mkprs 45 x '["needs-human"]' $OLD)]"
: >"$CALLS"
recover_stalled_reviews "$PRS" "$NOW" >/dev/null
check "stalled: a second pass makes no calls" "" "$(cat "$CALLS")"
ARCS="$SAVED_ARCS"

# Parked arcs: needs-human on the arc or on its PR frees the worker slot.
SAVED_ARCS="$ARCS"
ARCS='[{"number": 50, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
       {"number": 51, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review","needs-human"], "body": ""},
       {"number": 52, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","in-review"], "body": ""},
       {"number": 53, "created_at": "2026-01-01T00:00:00Z", "labels": ["arc","claimed"], "body": ""}]'
PARK_PRS='[{"number": 900, "arc": 52, "labels": ["changes-requested","needs-human"]}, {"number": 901, "arc": 50, "labels": ["ci-green"]}]'
check "parked: needs-human on the arc or on its PR parks it; others still hold a slot" "51 52 " "$(parked_arcs "50 51 52 53" "$PARK_PRS" | tr '\n' ' ')"
check "parked: no PR list still finds the arc label" "51 " "$(parked_arcs "50 51 52 53" "" | tr '\n' ' ')"
ARCS="$SAVED_ARCS"

# Priority: claims are ordered by effective priority (own, concept, milestone, lifted through blockers), then age.
SAVED_ARCS="$ARCS"; SAVED_ITEMS="${PROJECT_ITEMS:-}"
pa() { # number created labels body
  printf '{"number": %s, "created_at": "%s", "labels": %s, "body": "%s"}' "$1" "$2" "$3" "$4"
}
mkarcs() { local IFS=,; echo "[$*]"; }
pitems() { # "n:Priority" ...
  local out="" x; for x in "$@"; do out="$out,{\"number\":${x%%:*},\"priority\":\"${x#*:}\"}"; done; echo "[${out#,}]"
}
# Stubs: parent from PARENT[n], blockers from BLK[n] (space separated), closed non-arc issues from CLOSED_SET.
declare -A PARENT BLK
parent_of() { echo "${PARENT[$1]:-}"; }
blockers_of() { tr ' ' '\n' <<<"${BLK[$1]:-}" | grep -v '^$' || true; }
issue_is_closed() { grep -qw "$1" <<<"${CLOSED_SET:-}"; }
open_blockers_of() { for b in ${OPEN_BLK[$1]:-}; do echo "#$b"; done; }
declare -A OPEN_BLK
swap_label() { echo "swap $1 $2 $3" >>"$CALLS"; }
comment() { echo "comment $1 $2" >>"$CALLS"; }
start_development() { echo "start $1" >>"$CALLS"; echo "http://run/$1"; }
CALLS=$(mktemp)
claims() { # run compute + claim; prints the arc numbers claimed, in order
  : >"$CALLS"; in_flight_count=0; in_flight_touches=""; WORKER_CAP=${CAP:-1}; DRY_RUN=false
  compute_priorities >"$CALLS.log" 2>&1; claim_ready_arcs >>"$CALLS.log" 2>&1
  grep '^start' "$CALLS" | sed 's/start //' | tr '\n' ' '
}
R='["arc","ready"]'; B='["arc","blocked"]'
CAP=1

ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nBlocked by: none')")
PROJECT_ITEMS=$(pitems 2:Critical)
check "priority: a Critical arc newer than a Standard arc is claimed first" "2 " "$(claims)"
check "priority: claim comment and log name the priority and source" "comment 2 Dispatcher: claimed (priority: Critical, own) and started a development run: http://run/2" "$(grep '^comment' "$CALLS")"
grep -q 'claiming #2 (Critical, own)' "$CALLS.log"; check "priority: claim log line names priority and source" 0 $?
PROJECT_ITEMS=$(pitems 1:Standard 2:Standard)
check "priority: equal priorities fall back to age, oldest first" "1 " "$(claims)"
PROJECT_ITEMS=$(pitems 2:Low)
check "priority: unset arc (all unset) counts as Standard and outranks a Low arc" "1 " "$(claims)"
PROJECT_ITEMS=$(pitems 1:Low)
check "priority: all-unset newer arc outranks an older Low arc" "2 " "$(claims)"
grep -q 'claiming #2 (Standard, default)' "$CALLS.log"; check "priority: default named only when nothing is set" 0 $?

# Table: arc 2 / its concept #50 / its milestone #60 -> effective priority and source in the claim log (CAP=2 claims
# both arcs; arc 1 is all unset).
tbl() { # name arc concept milestone expected
  ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nConcept: #50\nBlocked by: none')")
  PARENT[2]=60; local it=""
  [ "$2" != - ] && it="$it 2:$2"; [ "$3" != - ] && it="$it 50:$3"; [ "$4" != - ] && it="$it 60:$4"
  PROJECT_ITEMS=$(pitems $it 99:Standard)
  CAP=2; claims >/dev/null; CAP=1
  check "priority table: $1" "$5" "$(grep -o 'claiming #2 ([^)]*)' "$CALLS.log")"
  PARENT[2]=""
}
tbl "unset/Low/unset -> Low from concept" - Low - "claiming #2 (Low, from concept #50)"
tbl "unset/unset/Low -> Low from milestone" - - Low "claiming #2 (Low, from milestone #60)"
tbl "unset/Low/Important -> Important from milestone" - Low Important "claiming #2 (Important, from milestone #60)"
tbl "Critical/Low/unset -> Critical own" Critical Low - "claiming #2 (Critical, own)"
tbl "Low/unset/unset -> Low own" Low - - "claiming #2 (Low, own)"
tbl "all unset -> Standard default" - - - "claiming #2 (Standard, default)"


ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nConcept: #50\nBlocked by: none')")
PROJECT_ITEMS=$(pitems 50:Important)
check "priority: an arc inherits its concept's Priority" "2 " "$(claims)"
grep -q 'claiming #2 (Important, from concept #50)' "$CALLS.log"; check "priority: source names the concept" 0 $?
PROJECT_ITEMS=$(pitems 50:Low 2:Low)
check "priority: a lower value on the arc than its concept has no effect" "1 " "$(claims)"

ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nBlocked by: none')")
PARENT[2]=60
PROJECT_ITEMS=$(pitems 60:Critical)
check "priority: an arc inherits its milestone's Priority" "2 " "$(claims)"
grep -q 'claiming #2 (Critical, from milestone #60)' "$CALLS.log"; check "priority: source names the milestone" 0 $?

ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nConcept: #50\nBlocked by: none')" "$(pa 3 2026-01-06T00:00:00Z "$R" 'Touches: c\nBlocked by: none')")
PARENT[2]=60; PARENT[3]=60
PROJECT_ITEMS=$(pitems 3:Important 50:Low 60:Standard 2:Low)
check "priority: highest of own, concept and milestone wins" "3 " "$(claims)"
PROJECT_ITEMS=$(pitems 3:Important 50:Critical 60:Important 2:Low)
check "priority: concept Critical beats own and milestone" "2 " "$(claims)"
PARENT[2]=""; PARENT[3]=""

# Lifting through blockers.
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nBlocked by: none')" "$(pa 3 2026-01-06T00:00:00Z "$B" 'Touches: c\nBlocked by: #2')")
BLK[3]="2"
PROJECT_ITEMS=$(pitems 3:Critical)
check "priority: a Standard arc blocking a Critical arc is claimed before an older Standard arc" "2 " "$(claims)"
grep -q 'claiming #2 (Critical, from blocking #3)' "$CALLS.log"; check "priority: source names the lifted arc" 0 $?
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nBlocked by: none')" "$(pa 3 2026-01-06T00:00:00Z "$B" 'Touches: c\nBlocked by: #2')" "$(pa 4 2026-01-07T00:00:00Z "$B" 'Touches: d\nBlocked by: #3')")
BLK[3]="2"; BLK[4]="3"
PROJECT_ITEMS=$(pitems 4:Critical)
check "priority: a chain lifts through more than one Blocked by hop (and a native dependency)" "2 " "$(claims)"
BLK[3]="2"; BLK[4]="3"
unset 'BLK[3]'; BLK[4]="3"; BLK[3]=""   # arc 3 depends on 2 only natively: blockers_of unions both, same result
BLK[3]="2"
check "priority: native dependency lifts the same way" "2 " "$(claims)"
BLK[3]=""; BLK[4]=""

# A Critical chain waiting on a non-arc issue logs once per run.
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 3 2026-01-06T00:00:00Z "$B" 'Touches: c\nBlocked by: #99')")
BLK[3]="99"; CLOSED_SET=""
PROJECT_ITEMS=$(pitems 3:Critical)
claims >/dev/null
check "priority: Critical chain waiting on a non-arc issue logs once" "1" "$(grep -c '#3 (Critical) waits on non-arc #99' "$CALLS.log")"
CLOSED_SET="99"; claims >/dev/null
check "priority: a closed non-arc blocker is not logged" "0" "$(grep -c 'waits on non-arc' "$CALLS.log")"
BLK[3]=""; CLOSED_SET=""

# Overlap, open blockers and the cap are unchanged by priority.
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: src/a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: src/a/x\nBlocked by: none')")
PROJECT_ITEMS=$(pitems 2:Critical)
CAP=2
check "priority: a Critical arc that overlaps in-flight work is skipped this run" "2 " "$(claims)"
CAP=2
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: src/a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: src/a/x\nBlocked by: none')")
check "priority: overlapping arcs are not both claimed in one run" "2 " "$(claims)"
ARCS=$(mkarcs "$(pa 1 2026-01-01T00:00:00Z "$R" 'Touches: a\nBlocked by: none')" "$(pa 2 2026-01-05T00:00:00Z "$R" 'Touches: b\nBlocked by: #7')")
OPEN_BLK[2]="7"; CAP=1
PROJECT_ITEMS=$(pitems 2:Critical)
check "priority: a Critical arc with open blockers is still not claimed (the next arc is)" "1 " "$(claims)"
OPEN_BLK=()
CAP=1

# The dispatcher only reads Priority: no mutation names it, and the one field write is the Status field.
check "priority: the only board field write is Status" "1" "$(grep -c 'updateProjectV2ItemFieldValue' dispatch.sh)"
check "priority: that write uses the Status field id" "1" "$(grep -c 'field="\$STATUS_FIELD_ID"' dispatch.sh)"
check "priority: no write mentions the Priority field id" "0" "$(grep -v '^ *#' dispatch.sh | grep -c '446599904')"
check "priority: no mutation contains Priority" "0" "$(grep -E 'mutation' dispatch.sh | grep -ci priority)"
ARCS="$SAVED_ARCS"; PROJECT_ITEMS="$SAVED_ITEMS"
unset -f parent_of blockers_of issue_is_closed open_blockers_of swap_label comment start_development
rm -f "$CALLS" "$CALLS.log"

# Step 5b: backstop CI verdicts.
NOW=$(date -u -d 2026-11-30T12:00:00Z +%s)
OLD=2026-11-30T10:00:00Z; YOUNG=2026-11-30T11:50:00Z
mkbp() { # number labels-json draft updated texts-json
  printf '{"number":%s,"sha":"abcdef%s0","labels":%s,"draft":%s,"updated_at":"%s","texts":%s}' "$1" "$1" "$2" "$3" "$4" "$5"; }
declare -A RUNLINE
gh() {
  if [[ "$*" == "api repos/"*"actions/runs?head_sha="* ]]; then
    local sha=${2##*head_sha=}; sha=${sha%%&*}; [ -n "${RUNLINE[$sha]:-}" ] && echo "${RUNLINE[$sha]}"; return 0
  fi
  echo "gh $*" >>"$CALLS"
}
RUNLINE[abcdef100]="1 completed success"          # passed, no review: re-add
RUNLINE[abcdef200]="2 completed success"          # passed, review names head: leave
RUNLINE[abcdef300]="3 completed success"          # draft
RUNLINE[abcdef400]="4 completed success"          # needs-human
RUNLINE[abcdef500]="5 completed success"          # changes-requested
RUNLINE[abcdef600]="6 in_progress -"              # running
RUNLINE[abcdef700]="7 completed failure"          # failed: verdict owns it
RUNLINE[abcdef800]="8 completed success"          # young
BPRS="[$(mkbp 10 '["ci-green"]' false $OLD '["hi"]'),$(mkbp 11 '[]' false $OLD '[]'),$(mkbp 20 '[]' false $OLD '["## Review: accepted\nhead abcdef2"]'),$(mkbp 30 '[]' true $OLD '[]'),$(mkbp 40 '["needs-human"]' false $OLD '[]'),$(mkbp 50 '["changes-requested"]' false $OLD '[]'),$(mkbp 60 '[]' false $OLD '[]'),$(mkbp 70 '[]' false $OLD '[]'),$(mkbp 80 '[]' false $YOUNG '[]')]"
: >"$CALLS"
out=$(backstop_ci_verdicts "$BPRS" "$NOW")
EXPECT="gh pr edit 10 --repo $REPO --remove-label ci-green
gh pr edit 10 --repo $REPO --add-label ci-green
gh pr close 11 --repo $REPO
gh pr reopen 11 --repo $REPO"
check "backstop: re-add ci-green once, restart CI once; draft/needs-human/changes-requested/running/failed/reviewed/young left alone" "$EXPECT" "$(cat "$CALLS")"
check "backstop: anomaly lines logged" 2 "$(grep -c '^  anomaly: PR #' <<<"$out")"
RUNLINE[abcdef110]="9 queued -"
BPRS="[$(mkbp 10 '["ci-green"]' false $OLD '["## Review: accepted abcdef1"]'),$(mkbp 11 '[]' false $OLD '[]')]"
: >"$CALLS"
backstop_ci_verdicts "$BPRS" "$NOW" >/dev/null
check "backstop: second pass (review now names head, run exists after restart) makes no calls" "" "$(cat "$CALLS")"

# Retry: the real wrapper against a stub gh binary that fails with HTTP 504 a set number of times.
BIN=$(mktemp -d); COUNT="$BIN/count"
cat >"$BIN/gh" <<'STUB'
#!/usr/bin/env bash
n=$(cat "$GH_STUB_COUNT" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" >"$GH_STUB_COUNT"
if [ "$n" -le "$GH_STUB_FAILS" ]; then echo "gh: HTTP 504: Gateway Timeout" >&2; exit 1; fi
echo ok
STUB
chmod +x "$BIN/gh"
unset -f gh
DISPATCH_LIB_ONLY=1 PIPELINE_PAUSED=false source ./dispatch.sh
set +e
export GH_STUB_COUNT="$COUNT" GH_RETRY_SLEEP=0
export GH_STUB_FAILS=1; rm -f "$COUNT"
out=$(PATH="$BIN:$PATH" gh api x 2>/dev/null); rc=$?
check "retry: 504 then 200 succeeds" "0 ok 2" "$rc $out $(cat "$COUNT")"
GH_STUB_FAILS=3; rm -f "$COUNT"
out=$(PATH="$BIN:$PATH" gh api x 2>/dev/null); rc=$?
check "retry: three 504s fail after three tries" "1  3" "$rc $out $(cat "$COUNT")"
rm -rf "$BIN"
rm -f "$CALLS"

exit $fails
