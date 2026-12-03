#!/usr/bin/env bash
# Pipeline dispatcher: deterministic shell, no Claude. Spec: docs/process.md, "Dispatcher".
#
# Each run:
#   0. exit if PIPELINE_PAUSED=true
#   1. mirror board Status=Ready onto the `ready` label (so Tristan can promote from the board), unless the arc has open blockers
#   1b. recover stranded arcs: an open arc with `arc` but no state label (a transient API error between a remove and an
#      add left it so) goes back to `blocked`, once; stranded again, it gets `needs-human`. Unblock then promotes it
#   2. unblock: `blocked` arcs whose blockers are all closed become `ready`
#   2b. recover: a `claimed` arc whose build run died (no live run, no open arc PR, past the grace period) goes back to
#      `ready` once; orphaned again, it gets `needs-human`
#   2c. recover stalled reviews: an `in-review` arc whose PR carries no pipeline label (ci-green, changes-requested,
#      needs-human) and whose latest CI run was cancelled/failed (or never appeared) more than STALL_MINUTES ago has
#      that run re-run once; already retried (or no run to retry), the PR gets a comment and `needs-human`
#   3. claim: drop a stray `ready` from arcs already claimed/in-review; while in-flight arcs < WORKER_CAP, claim the `ready` arc of highest effective Priority (oldest first among equals) whose
#      Touches: do not overlap an in-flight arc, and start a development run
#      Priority (board field, read only) orders claims: highest set value of own/concept/milestone (Standard if none), lifted through blockers
#   3b. close approved concepts whose arcs are all closed (backstop for the review agent)
#   3c. close milestones (`M<n> · …`) whose sub-issues are all closed, once the last one has been closed for
#      MILESTONE_QUIET_HOURS (a milestone still receiving arcs is not closed between two of them)
#   4. project labels onto the board (agents touch labels only; this is the one writer of Status)
#   5. log anomalies (stale changes-requested PRs; open arcs closed-then-reopened or closed by a merged PR)
#   5b. backstop CI verdicts: an open, non-draft PR into dev with none of changes-requested/needs-human, quiet for
#      BACKSTOP_MINUTES, whose head has no CI run gets CI started once (close and reopen); whose head passed CI with no
#      `## Review:` naming the head gets `ci-green` re-added (remove, then add). A running or failed run is left alone.
#      Each recovery is logged as an anomaly.
#   Board writes for any status but Done re-read the issue state fresh and skip a closed issue.
#
# Runs on label changes and closes (the primary clock) and a 30-minute cron (recovery).
#
# Env:  GH_TOKEN (PAT with repo + project scope), WORKER_CAP (default 2), PIPELINE_PAUSED,
#       PROJECT_NUMBER (default 1), STALE_MINUTES (default 30), ORPHAN_GRACE_MINUTES (default 15),
#       DEVELOPMENT_WORKFLOW (default role-development.yml), MILESTONE_QUIET_HOURS (default 24),
#       DRY_RUN=true to log mutations instead of doing them.
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-tsebens/silent_water}"
OWNER="${REPO%%/*}"
PROJECT_NUMBER="${PROJECT_NUMBER:-1}"
WORKER_CAP="${WORKER_CAP:-2}"
STALE_MINUTES="${STALE_MINUTES:-30}"
ORPHAN_GRACE_MINUTES="${ORPHAN_GRACE_MINUTES:-15}"
DEVELOPMENT_WORKFLOW="${DEVELOPMENT_WORKFLOW:-role-development.yml}"
MILESTONE_QUIET_HOURS="${MILESTONE_QUIET_HOURS:-24}"
STALL_MINUTES="${STALL_MINUTES:-45}"
BACKSTOP_MINUTES="${BACKSTOP_MINUTES:-60}"
DRY_RUN="${DRY_RUN:-false}"

# Shared-but-safe prefixes. Arcs routinely add a new test file or docs page, so naming the whole directory in
# Touches: would serialise arcs that only ever edit different files. A path in this list is compared by EXACT path
# only: `tests/unit` vs `tests/unit` does not overlap, `tests/unit/test_a.gd` vs `tests/unit/test_a.gd` does.
# Everything else, including all of src/, keeps the prefix-directory rule.
SHARED_PREFIXES=("docs" "tests" "tests/unit" "Silent Water — Design Doc.md")

if [ "${PIPELINE_PAUSED:-false}" = "true" ]; then
  echo "PIPELINE_PAUSED=true; nothing dispatched."
  exit 0
fi

log() { echo "$*"; }

# Every `gh` call in this script goes through this wrapper: an HTTP 5xx is retried (GH_RETRY_ATTEMPTS tries in all,
# default 3, sleeping GH_RETRY_SLEEP seconds times the attempt number, default 2) for reads and writes alike. Any
# other failure, and a 5xx that outlasts the retries, returns gh's own exit status with its output, so callers still
# fail loudly. Tests that stub `gh` replace this function.
gh() {
  local attempt=1 max="${GH_RETRY_ATTEMPTS:-3}" out err rc
  out=$(mktemp); err=$(mktemp)
  while :; do
    rc=0
    command gh "$@" >"$out" 2>"$err" || rc=$?
    if [ "$rc" -ne 0 ] && [ "$attempt" -lt "$max" ] && grep -qE 'HTTP 5[0-9][0-9]' "$err"; then
      echo "    gh $1: $(grep -m1 -oE 'HTTP 5[0-9][0-9]' "$err"), retrying (attempt $attempt of $max)" >&2
      sleep $(( ${GH_RETRY_SLEEP:-2} * attempt ))
      attempt=$((attempt + 1))
      continue
    fi
    break
  done
  cat "$out"; cat "$err" >&2
  rm -f "$out" "$err"
  return "$rc"
}
act() { if [ "$DRY_RUN" = "true" ]; then log "    (dry) $*"; else "$@"; fi; }

# ---------------------------------------------------------------------------
# Issue helpers. ARCS is refreshed after every mutation that changes labels.
# ---------------------------------------------------------------------------

load_arcs() {
  ARCS=$(gh api --paginate "repos/$REPO/issues?state=open&labels=arc&per_page=100" \
    --jq '[.[] | select(.pull_request == null)
            | {number, title, created_at, body: (.body // ""), labels: [.labels[].name]}]' \
    | jq -s 'add // []')
}

arcs_with() { # label -> numbers, oldest first
  echo "$ARCS" | jq -r --arg l "$1" '[.[] | select(.labels | index($l))] | sort_by(.created_at) | .[].number'
}

arc_has() { # number label
  echo "$ARCS" | jq -e --argjson n "$1" --arg l "$2" '.[] | select(.number == $n) | .labels | index($l) != null' >/dev/null 2>&1
}

arc_body() { echo "$ARCS" | jq -r --argjson n "$1" '.[] | select(.number == $n) | .body'; }

add_label()    { log "    #$1 +$2"; act gh issue edit "$1" -R "$REPO" --add-label "$2" >/dev/null; }
remove_label() { log "    #$1 -$2"; act gh issue edit "$1" -R "$REPO" --remove-label "$2" >/dev/null; }
# Swap one state label for another in a single edit, so a failure between the two can never strand the issue.
swap_label()   { log "    #$1 -$2 +$3"; act gh issue edit "$1" -R "$REPO" --remove-label "$2" --add-label "$3" >/dev/null; }
comment()      { act gh issue comment "$1" -R "$REPO" --body "$2" >/dev/null; }

issue_is_closed() { # number -> 0 if closed. A failed lookup (deleted, inaccessible) counts as still open.
  local state
  state=$(gh api "repos/$REPO/issues/$1" --jq .state 2>/dev/null) || { log "    #$1: lookup failed; treating as open"; return 1; }
  [ "$state" = "closed" ]
}

# "Touches: src/noise, src/sub/..." -> one normalised path per line.
touches_of() {
  arc_body "$1" | grep -i -m1 -E '^\**touches:?\**:?' | sed -E 's/^\**[Tt]ouches:?\**:?//' \
    | tr ',' '\n' | sed -E 's/`//g; s/^[[:space:]]+//; s/[[:space:]]+$//; s:/+$::' | grep -v '^$' || true
}

# Blockers = numbers on the "Blocked by:" line ∪ GitHub's native blocked-by dependencies.
blockers_of() {
  {
    arc_body "$1" | grep -i -m1 -E '^\**blocked by:?\**:?' | grep -oE '#[0-9]+' | tr -d '#' || true
    gh api "repos/$REPO/issues/$1/dependencies/blocked_by" --jq '.[].number' 2>/dev/null || true
  } | sort -un
}

# Open blockers of an arc, one token per line, read FRESH from the API (not the ARCS snapshot): "#<n>" for an open
# blocker, "?<why>" when the read cannot be trusted. Anything printed means "not promotable". A blocker read must
# never fail open: an arc created a moment ago can show an empty body or no dependencies (incident #564: #560 and
# #561 were promoted with open blockers), so the arc must carry an explicit, non-blank `Blocked by:` line ("none"
# is explicit) and the dependency read must succeed. Prints nothing only when every blocker is closed.
open_blockers_of() { # number
  local body line rest deps b
  body=$(gh api "repos/$REPO/issues/$1" --jq '.body // ""' 2>/dev/null) || { echo "?body-unreadable"; return 0; }
  line=$(grep -i -m1 -E '^\**blocked by:?\**:?' <<<"$body" || true)
  if [ -z "$line" ]; then echo "?no-blocked-by-line"; return 0; fi
  rest=$(sed -E 's/^\**[Bb]locked by:?\**:?//; s/[*[:space:]]+//g' <<<"$line")
  if [ -z "$rest" ]; then echo "?blank-blocked-by-line"; return 0; fi
  # Every entry must be `none` or `#<digits>`; a bare `#`, `Arc 3` or stray words make the line unreadable.
  for b in $(sed -E 's/^\**[Bb]locked by:?\**:?//; s/\*//g; s/,/ /g' <<<"$line"); do
    if ! grep -qiE '^(none|#[0-9]+)$' <<<"$b"; then echo "?malformed-blocked-by-line"; return 0; fi
  done
  deps=$(gh api "repos/$REPO/issues/$1/dependencies/blocked_by" --jq '.[].number' 2>/dev/null) || { echo "?dependencies-unreadable"; return 0; }
  for b in $( { grep -oE '#[0-9]+' <<<"$line" | tr -d '#' || true; echo "$deps"; } | grep -E '^[0-9]+$' | sort -un); do
    issue_is_closed "$b" || echo "#$b"
  done
}

# An arc never carries `ready` together with `claimed` or `in-review`: drop the stray `ready`.
# Returns 0 if it was dropped (the arc is in flight and must not be claimed again).
drop_stray_ready() { # number
  if arc_has "$1" claimed || arc_has "$1" in-review; then
    log "  #$1 already in flight; dropping stray ready"
    remove_label "$1" ready
    return 0
  fi
  return 1
}

# Two path lists overlap if any pair is equal or one is a prefix directory of the other, except for SHARED_PREFIXES.
paths_overlap() { # "list a (newline sep)" "list b"
  local a b
  while IFS= read -r a; do
    [ -z "$a" ] && continue
    while IFS= read -r b; do
      [ -z "$b" ] && continue
      if path_pair_overlaps "$a" "$b"; then return 0; fi
    done <<<"$2"
  done <<<"$1"
  return 1
}

path_pair_overlaps() { # a b
  local a="$1" b="$2" p
  if [ "$a" = "$b" ]; then
    for p in "${SHARED_PREFIXES[@]}"; do [ "$a" = "$p" ] && return 1; done
    return 0
  fi
  for p in "${SHARED_PREFIXES[@]}"; do
    # a shared prefix never claims its subtree; only identical file paths collide.
    if [ "$a" = "$p" ] || [ "$b" = "$p" ]; then return 1; fi
  done
  [[ "$a" == "$b"/* ]] || [[ "$b" == "$a"/* ]]
}

# ---------------------------------------------------------------------------
# Orphan recovery: a `claimed` arc whose development run died.
# ---------------------------------------------------------------------------

ORPHAN_MARKER="<!-- dispatcher:orphan-reverted -->"

# Latest "claimed and started a development run" comment on an arc -> "<created_at> <run id or ->", or nothing.
claim_info() { # number
  local row
  row=$(gh api --paginate "repos/$REPO/issues/$1/comments?per_page=100" \
    --jq '[.[] | select(.body | startswith("Dispatcher: claimed"))] | last // empty
          | "\(.created_at) \((.body | capture("actions/runs/(?<id>[0-9]+)").id) // "-")"' 2>/dev/null | tail -1) || return 0
  echo "$row"
}

# 0 if a development run for this arc is queued or in progress. Without a known run id, any live development run counts.
live_run_for() { # run-id-or-dash
  local status n
  if [ "$1" != "-" ]; then
    status=$(gh api "repos/$REPO/actions/runs/$1" --jq .status 2>/dev/null) || return 0  # lookup failed: assume alive
    case "$status" in queued|in_progress|waiting|pending|requested) return 0 ;; *) return 1 ;; esac
  fi
  n=$(gh api "repos/$REPO/actions/workflows/$DEVELOPMENT_WORKFLOW/runs?status=queued&per_page=1" --jq .total_count 2>/dev/null) || return 0
  [ "${n:-0}" -gt 0 ] && return 0
  n=$(gh api "repos/$REPO/actions/workflows/$DEVELOPMENT_WORKFLOW/runs?status=in_progress&per_page=1" --jq .total_count 2>/dev/null) || return 0
  [ "${n:-0}" -gt 0 ]
}

arc_reverted_before() { # number
  gh api --paginate "repos/$REPO/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null | grep -qF "$ORPHAN_MARKER"
}

# $1 = newline-separated arc numbers that have an open arc/<n>-* PR. Runs before Claim, so a revert frees its
# in-flight slot before the cap is computed and WORKER_CAP can never be exceeded by it.
recover_orphans() {
  local n info created run_id age grace=$((ORPHAN_GRACE_MINUTES * 60)) now
  now=$(date -u +%s)
  for n in $(arcs_with claimed); do
    arc_has "$n" needs-human && continue
    if grep -qx "$n" <<<"$1"; then log "  #$n claimed, has an open PR; fine"; continue; fi
    info=$(claim_info "$n")
    if [ -z "$info" ]; then log "  #$n claimed with no dispatcher claim comment; cannot date it, leaving alone"; continue; fi
    created=${info%% *}; run_id=${info##* }
    age=$((now - $(date -u -d "$created" +%s)))
    if [ "$age" -lt "$grace" ]; then log "  #$n claimed ${age}s ago, inside the ${ORPHAN_GRACE_MINUTES}m grace period; fine"; continue; fi
    if live_run_for "$run_id"; then log "  #$n claimed, development run ${run_id} is live; fine"; continue; fi
    log "  #$n is an orphan: claimed since $created, run ${run_id} is not live and there is no open arc PR"
    if arc_reverted_before "$n"; then
      log "  #$n was already reverted once; escalating"
      log "    #$n comment: second orphaning notice"
      comment "$n" "Dispatcher: this arc was orphaned again (development run ${run_id} is dead, no open PR). It was already returned to \`ready\` once, so it needs a human."
      act gh issue edit "$n" -R "$REPO" --add-label needs-human --add-assignee tsebens >/dev/null
      log "    #$n +needs-human"
    else
      swap_label "$n" claimed ready
      log "    #$n comment: orphan notice naming run ${run_id}"
      comment "$n" "Dispatcher: the development run for this arc (${run_id}) is dead and no PR exists; returning it to \`ready\` for another attempt. A second orphaning escalates to \`needs-human\`.
$ORPHAN_MARKER"
    fi
  done
}

# ---------------------------------------------------------------------------
# Stalled reviews: an `in-review` arc whose PR sits with no pipeline label and a dead CI run.
# ---------------------------------------------------------------------------

STALL_MARKER="<!-- dispatcher:ci-stalled -->"
PIPELINE_PR_LABELS=("ci-green" "changes-requested" "needs-human")

# $1 = JSON [{number, arc, sha, labels, updated_at}] of open arc PRs, $2 = now (epoch s). Adds no labels but
# needs-human on the PR; a re-run is `gh run rerun --failed` and happens only for a run on its first attempt.
recover_stalled_reviews() {
  local row pr arc sha updated run rid status concl attempt ref l skip age what limit=$((STALL_MINUTES * 60))
  while IFS= read -r row; do
    [ -z "$row" ] && continue
    pr=$(jq -r .number <<<"$row"); arc=$(jq -r .arc <<<"$row"); sha=$(jq -r .sha <<<"$row")
    updated=$(jq -r .updated_at <<<"$row")
    arc_has "$arc" in-review || continue
    arc_has "$arc" needs-human && continue
    skip=false
    for l in "${PIPELINE_PR_LABELS[@]}"; do jq -e --arg l "$l" '.labels | index($l) != null' <<<"$row" >/dev/null && skip=true; done
    [ "$skip" = true ] && continue
    run=$(gh api "repos/$REPO/actions/runs?head_sha=$sha&per_page=100" \
      --jq '[.workflow_runs[] | select(.name == "CI" and .event == "pull_request")] | sort_by(.created_at) | last // empty
            | "\(.id) \(.status) \(.conclusion // "-") \(.run_attempt) \(.updated_at)"' 2>/dev/null) \
      || { log "  PR #$pr: CI run lookup failed; leaving alone"; continue; }
    if [ -n "$run" ]; then
      read -r rid status concl attempt ref <<<"$run"
      [ "$status" = "completed" ] || continue                    # queued or running: not stalled
      case "$concl" in cancelled|failure|timed_out) ;; *) continue ;; esac
    else
      rid=""; concl="-"; attempt=0; ref="$updated"
    fi
    age=$(( $2 - $(date -u -d "$ref" +%s) ))
    if [ "$age" -lt "$limit" ]; then continue; fi
    if [ -n "$rid" ] && [ "$attempt" = "1" ]; then
      log "  PR #$pr (arc #$arc) has no pipeline label and CI run $rid ${concl} ${age}s ago; re-running it once"
      act gh run rerun "$rid" --repo "$REPO" --failed >/dev/null || log "    re-run of $rid failed; continuing"
    else
      if [ -n "$rid" ]; then what="run $rid ($concl, attempt $attempt) was already re-run once without result"; else what="has produced no run"; fi
      log "  PR #$pr (arc #$arc) is stalled again (${rid:-no run}, attempt $attempt); escalating"
      act gh pr comment "$pr" --repo "$REPO" --body "Dispatcher: this PR has had no pipeline label for more than ${STALL_MINUTES} minutes and its CI ${what}, so it needs a human.
$STALL_MARKER" >/dev/null
      act gh pr edit "$pr" --repo "$REPO" --add-label needs-human --add-assignee tsebens >/dev/null
    fi
  done < <(jq -c '.[]' <<<"$1")
}

# ---------------------------------------------------------------------------
# Step 5b: every PR gets a CI verdict on its current head.
# $1 = JSON [{number, sha, labels, draft, updated_at, texts: [comment and review bodies]}], $2 = now (epoch).
# ---------------------------------------------------------------------------

backstop_ci_verdicts() {
  local row pr sha updated run rid status concl age l skip limit=$((BACKSTOP_MINUTES * 60))
  while IFS= read -r row; do
    [ -z "$row" ] && continue
    pr=$(jq -r .number <<<"$row"); sha=$(jq -r .sha <<<"$row"); updated=$(jq -r .updated_at <<<"$row")
    [ "$(jq -r .draft <<<"$row")" = "true" ] && continue
    skip=false
    for l in changes-requested needs-human; do jq -e --arg l "$l" '.labels | index($l) != null' <<<"$row" >/dev/null && skip=true; done
    [ "$skip" = true ] && continue
    age=$(( $2 - $(date -u -d "$updated" +%s) ))
    [ "$age" -lt "$limit" ] && continue
    run=$(gh api "repos/$REPO/actions/runs?head_sha=$sha&per_page=100" \
      --jq '[.workflow_runs[] | select(.name == "CI" and .event == "pull_request")] | sort_by(.created_at) | last // empty
            | "\(.id) \(.status) \(.conclusion // "-")"' 2>/dev/null) \
      || { log "  PR #$pr: CI run lookup failed; leaving alone"; continue; }
    if [ -z "$run" ]; then
      log "  anomaly: PR #$pr head ${sha:0:7} has no CI run; starting CI (close and reopen)"
      act gh pr close "$pr" --repo "$REPO" >/dev/null && act gh pr reopen "$pr" --repo "$REPO" >/dev/null \
        || log "    could not restart CI for PR #$pr; continuing"
      continue
    fi
    read -r rid status concl <<<"$run"
    [ "$status" = "completed" ] && [ "$concl" = "success" ] || continue
    if jq -e --arg s "${sha:0:7}" '[.texts[] | select(startswith("## Review:") and contains($s))] | length > 0' <<<"$row" >/dev/null; then
      continue
    fi
    log "  anomaly: PR #$pr head ${sha:0:7} passed CI (run $rid) with no review naming it; re-adding ci-green"
    act gh pr edit "$pr" --repo "$REPO" --remove-label ci-green >/dev/null || true
    act gh pr edit "$pr" --repo "$REPO" --add-label ci-green >/dev/null || log "    adding ci-green to PR #$pr failed; continuing"
  done < <(jq -c '.[]' <<<"$1")
}

# ---------------------------------------------------------------------------
# Stranded arcs: open, `arc`, and none of the state labels.
# ---------------------------------------------------------------------------

STRANDED_MARKER="<!-- dispatcher:stranded-reverted -->"
STATE_LABELS=("blocked" "ready" "claimed" "in-review")

arc_stranded() { # number -> 0 if the arc carries no state label and is not parked (needs-human)
  local l
  arc_has "$1" needs-human && return 1
  for l in "${STATE_LABELS[@]}"; do arc_has "$1" "$l" && return 1; done
  return 0
}

arc_stranded_before() { # number
  gh api --paginate "repos/$REPO/issues/$1/comments?per_page=100" --jq '.[].body' 2>/dev/null | grep -qF "$STRANDED_MARKER"
}

# Never writes `ready` or `claimed`: the arc goes back to `blocked` and Unblock, right after, decides.
recover_stranded() {
  local n
  for n in $(echo "$ARCS" | jq -r '.[].number'); do
    arc_stranded "$n" || continue
    log "  #$n is stranded: open arc with no state label"
    if arc_stranded_before "$n"; then
      log "  #$n was already recovered once; escalating"
      comment "$n" "Dispatcher: this arc lost its state label again (it was already put back on \`blocked\` once), so it needs a human."
      act gh issue edit "$n" -R "$REPO" --add-label needs-human --add-assignee tsebens >/dev/null
      log "    #$n +needs-human"
    else
      add_label "$n" blocked
      comment "$n" "Dispatcher: this open arc carried none of \`blocked\`, \`ready\`, \`claimed\` or \`in-review\` (a label swap was probably interrupted); putting it back on \`blocked\`. Unblock promotes it if its blockers are closed. A second stranding escalates to \`needs-human\`.
$STRANDED_MARKER"
    fi
  done
}

# ---------------------------------------------------------------------------
# Board helpers (Projects v2 GraphQL).
# ---------------------------------------------------------------------------

load_board() {
  local after="null" page
  PROJECT_ITEMS="[]"
  while :; do
    page=$(gh api graphql -F owner="$OWNER" -F number="$PROJECT_NUMBER" -F after="$after" -f query='
      query($owner: String!, $number: Int!, $after: String) {
        user(login: $owner) { projectV2(number: $number) {
          id
          field(name: "Status") { ... on ProjectV2SingleSelectField { id options { id name } } }
          items(first: 100, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes {
              id
              status: fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
              priority: fieldValueByName(name: "Priority") { ... on ProjectV2ItemFieldSingleSelectValue { name } }
              content { ... on Issue { number state repository { nameWithOwner } } }
            }
          }
        } }
      }')
    PROJECT_ID=$(echo "$page" | jq -r '.data.user.projectV2.id')
    STATUS_FIELD_ID=$(echo "$page" | jq -r '.data.user.projectV2.field.id')
    STATUS_OPTIONS=$(echo "$page" | jq -c '.data.user.projectV2.field.options')
    # The accumulated list and the page go to jq on stdin, never as an argument: a large board passes the kernel's
    # per-argument limit and jq would exit 126 with "Argument list too long" (#2125).
    PROJECT_ITEMS=$(printf '%s\n%s\n' "$PROJECT_ITEMS" "$page" | jq -cs --arg repo "$REPO" '
      .[1] as $page | .[0] + [$page.data.user.projectV2.items.nodes[]
              | select(.content.repository.nameWithOwner == $repo)
              | {item_id: .id, number: .content.number, state: .content.state, status: (.status.name // ""), priority: (.priority.name // "")}]')
    if [ "$(echo "$page" | jq -r '.data.user.projectV2.items.pageInfo.hasNextPage')" != "true" ]; then break; fi
    after=$(echo "$page" | jq -r '.data.user.projectV2.items.pageInfo.endCursor')
  done
}

board_numbers_with_status() { echo "$PROJECT_ITEMS" | jq -r --arg s "$1" '.[] | select(.status == $s) | .number'; }
board_state_of() { echo "$PROJECT_ITEMS" | jq -r --argjson n "$1" '.[] | select(.number == $n) | .state'; }

set_board_status() { # number status-name
  local item option
  item=$(echo "$PROJECT_ITEMS" | jq -r --argjson n "$1" '.[] | select(.number == $n) | .item_id')
  option=$(echo "$STATUS_OPTIONS" | jq -r --arg s "$2" '.[] | select(.name == $s) | .id')
  if [ -z "$item" ] || [ -z "$option" ]; then log "    #$1 not on board (or no option '$2'); status not set"; return; fi
  # An open status is never written onto a closed issue (a stale label or snapshot must not reopen a card). Two guards:
  # the board snapshot's content state, then a fresh REST read taken right before the mutation. A failed read skips.
  if [ "$2" != "Done" ]; then
    if [ "$(board_state_of "$1")" = "CLOSED" ]; then log "    #$1 is closed (board snapshot); not setting '$2'"; return; fi
    local fresh
    fresh=$(gh api "repos/$REPO/issues/$1" --jq .state 2>/dev/null) || { log "    #$1 state lookup failed; not setting '$2'"; return; }
    if [ "$fresh" = "closed" ]; then log "    #$1 is closed (fresh read); not setting '$2'"; return; fi
  fi
  log "    #$1 board -> $2"
  act gh api graphql -f project="$PROJECT_ID" -f item="$item" -f field="$STATUS_FIELD_ID" -f option="$option" -f query='
    mutation($project: ID!, $item: ID!, $field: ID!, $option: String!) {
      updateProjectV2ItemFieldValue(input: {projectId: $project, itemId: $item, fieldId: $field,
        value: {singleSelectOptionId: $option}}) { projectV2Item { id } }
    }' >/dev/null
}

# Concepts and Design: notes. `design` (still being thought through) is inert and always Backlog,
# even on a concept that somehow also carries plan-approved.
concept_status() { # newline-separated label names -> board status
  if grep -qx 'design' <<<"$1"; then echo "Backlog"
  elif grep -qx 'plan-approved' <<<"$1"; then echo "In progress"
  else echo "Backlog"; fi
}
# "Concept: #186" on an arc body's own line -> 186 (first number only), or nothing.
concept_of_body() { # body
  grep -i -m1 -E '^\**concept:?\**:?' <<<"$1" | grep -oE '#[0-9]+' | head -1 | tr -d '#' || true
}

# Open concepts to close: plan-approved, not needs-human, with at least one arc and every arc closed.
# $1 = JSON [{number, labels}] of open concepts, $2 = JSON [{number, state, body}] of arcs in any state.
closable_concepts() {
  local c n arc_states
  for n in $(echo "$1" | jq -r '.[] | select(.labels | index("plan-approved") and (index("needs-human") | not)) | .number'); do
    arc_states=""
    while IFS= read -r row; do
      [ -z "$row" ] && continue
      c=$(concept_of_body "$(jq -r '.body' <<<"$row")")
      [ "$c" = "$n" ] && arc_states="$arc_states $(jq -r '.state' <<<"$row")"
    done < <(echo "$2" | jq -c '.[]')
    [ -z "$arc_states" ] && continue
    case "$arc_states" in *open*|*OPEN*) continue ;; esac
    echo "$n"
  done
}

close_finished_concepts() { # same arguments as closable_concepts
  local n
  for n in $(closable_concepts "$1" "$2"); do
    # The snapshot may be stale: the reviewer can close a concept between it and here.
    if issue_is_closed "$n"; then log "  concept #$n already closed"; continue; fi
    log "  closing concept #$n: all arcs closed"
    act gh issue close "$n" -R "$REPO" --reason completed || log "    closing concept #$n failed; continuing"
  done
}

# Milestones are the `M<n> · …` parent issues (no label). One closes itself once all its sub-issues are closed.
is_milestone_title() { grep -qE '^M[0-9]+ · ' <<<"$1"; }

# When the milestone's last sub-issue was closed (ISO), or nothing if none is closed or the lookup fails.
milestone_last_closed() { # number
  gh api --paginate "repos/$REPO/issues/$1/sub_issues?per_page=100" --jq '.[] | .closed_at | select(. != null)' 2>/dev/null \
    | sort | tail -1
}

# Open milestones to close: not needs-human, at least one sub-issue, every sub-issue closed, and the last one
# closed at least MILESTONE_QUIET_HOURS ago. A milestone that is still receiving arcs is left open between them;
# one that gets new work after closing is reopened by whoever files the work.
# $1 = JSON [{number, title, labels, sub_issues_summary: {total, completed}}] of open issues, $2 = now (epoch s).
closable_milestones() {
  local n last age
  for n in $(echo "$1" | jq -r '.[] | select(.title | test("^M[0-9]+ · "))
      | select(.labels | index("needs-human") | not)
      | select((.sub_issues_summary.total // 0) > 0 and .sub_issues_summary.completed == .sub_issues_summary.total)
      | .number'); do
    last=$(milestone_last_closed "$n")
    [ -z "$last" ] && continue
    age=$(( $2 - $(date -u -d "$last" +%s) ))
    if [ "$age" -lt $((MILESTONE_QUIET_HOURS * 3600)) ]; then
      log "  milestone #$n finished $((age / 3600))h ago; closing after ${MILESTONE_QUIET_HOURS}h" >&2  # stdout is the number list
      continue
    fi
    echo "$n"
  done
}

close_finished_milestones() { # same arguments as closable_milestones
  local n
  for n in $(closable_milestones "$1" "$2"); do
    if issue_is_closed "$n"; then log "  milestone #$n already closed"; continue; fi
    log "  closing milestone #$n: all sub-issues closed"
    act gh issue close "$n" -R "$REPO" --reason completed || log "    closing milestone #$n failed; continuing"
  done
}

# ---------------------------------------------------------------------------
# Priority (board field "Priority", id 446599904 on project #1). READ ONLY: the dispatcher never writes it.
# Tristan sets it. It only reorders claims; it never makes a blocked arc ready.
# Effective priority of an arc = highest of the values actually SET on it, its `Concept:` issue and its parent
# milestone (unset values do not take part; if none is set it is Standard). Why: a Low on a concept or milestone must
# reach arcs that plan review creates unset. Then lifted by any open arc it blocks, directly or through a chain of blockers.
# ---------------------------------------------------------------------------

PRIORITY_NAMES=("Low" "Standard" "Important" "Critical")   # index = rank
DEFAULT_PRIORITY_RANK=1

priority_rank() { # board option name (may be empty) -> rank 0..3; unset or unknown counts as Standard
  local i
  for i in "${!PRIORITY_NAMES[@]}"; do [ "${PRIORITY_NAMES[$i]}" = "$1" ] && { echo "$i"; return; }; done
  echo "$DEFAULT_PRIORITY_RANK"
}

board_priority_of() { # number -> board priority option name, or empty. Reads the PROJECT_ITEMS snapshot.
  echo "${PROJECT_ITEMS:-[]}" | jq -r --argjson n "$1" '[.[] | select(.number == $n) | .priority // ""] | first // ""'
}

# The milestone (parent issue) of an issue, or nothing. A failed read counts as no parent.
parent_of() { # number
  gh api "repos/$REPO/issues/$1/parent" --jq .number 2>/dev/null || true
}

# Fill PRIO_RANK[n] and PRIO_SRC[n] for every open arc in ARCS. Own/concept/milestone first, then lift: an arc
# takes the priority of any open arc it blocks (fixpoint, so chains of any length lift). A lift is logged only
# by the claim step's line; a chain that waits on an open non-arc issue is logged once per run.
compute_priorities() {
  declare -gA PRIO_RANK=() PRIO_SRC=()
  local -A blk=()
  local n c m r nums changed a b best
  nums=$(echo "$ARCS" | jq -r '.[].number')
  for n in $nums; do
    PRIO_RANK[$n]=$DEFAULT_PRIORITY_RANK; PRIO_SRC[$n]="default"
    local have=0
    if [ -n "$(board_priority_of "$n")" ]; then PRIO_RANK[$n]=$(priority_rank "$(board_priority_of "$n")"); PRIO_SRC[$n]="own"; have=1; fi
    c=$(concept_of_body "$(arc_body "$n")")
    if [ -n "$c" ] && [ -n "$(board_priority_of "$c")" ]; then
      r=$(priority_rank "$(board_priority_of "$c")")
      if [ "$have" = 0 ] || [ "$r" -gt "${PRIO_RANK[$n]}" ]; then PRIO_RANK[$n]=$r; PRIO_SRC[$n]="concept #$c"; have=1; fi
    fi
    m=$(parent_of "$n")
    if [ -n "$m" ] && [ -n "$(board_priority_of "$m")" ]; then
      r=$(priority_rank "$(board_priority_of "$m")")
      if [ "$have" = 0 ] || [ "$r" -gt "${PRIO_RANK[$n]}" ]; then PRIO_RANK[$n]=$r; PRIO_SRC[$n]="milestone #$m"; have=1; fi
    fi
    blk[$n]=$(blockers_of "$n" | tr '\n' ' ')
  done
  changed=1
  while [ "$changed" = 1 ]; do
    changed=0
    for a in $nums; do
      for b in ${blk[$a]}; do
        [ -n "${PRIO_RANK[$b]+x}" ] || continue            # not an open arc
        if [ "${PRIO_RANK[$a]}" -gt "${PRIO_RANK[$b]}" ]; then
          PRIO_RANK[$b]=${PRIO_RANK[$a]}; PRIO_SRC[$b]="blocking #$a"; changed=1
        fi
      done
    done
  done
  for a in $nums; do
    [ "${PRIO_RANK[$a]}" -gt "$DEFAULT_PRIORITY_RANK" ] || continue
    for b in ${blk[$a]}; do
      [ -n "${PRIO_RANK[$b]+x}" ] && continue
      issue_is_closed "$b" && continue
      log "  #$a (${PRIORITY_NAMES[${PRIO_RANK[$a]}]}) waits on non-arc #$b"
    done
  done
}

# Ready arc numbers in claim order: effective priority, highest first; then oldest first. Needs compute_priorities.
claim_order() {
  local n
  for n in $(arcs_with ready); do echo "${PRIO_RANK[$n]:-$DEFAULT_PRIORITY_RANK} $n"; done | sort -s -k1,1nr | cut -d' ' -f2
}

priority_label() { # number -> "Critical, from concept #5"
  local n=$1
  echo "${PRIORITY_NAMES[${PRIO_RANK[$n]:-$DEFAULT_PRIORITY_RANK}]}, ${PRIO_SRC[$n]:+from }${PRIO_SRC[$n]:-default}" | sed 's/, from own/, own/; s/, from default/, default/'
}

# ---------------------------------------------------------------------------
# Run.
# ---------------------------------------------------------------------------

# Other open arcs of the same concept as arc $1 ("Concept: #N"), one "- #n title" line each. Advisory only.
suggest_blockers() { # number
  local c
  c=$(arc_body "$1" | grep -i -m1 -E '^\**concept:?\**:?' | grep -oE '#[0-9]+' | head -1 | tr -d '#' || true)
  [ -n "$c" ] || return 0
  echo "$ARCS" | jq -r --argjson n "$1" --arg c "$c" '.[] | select(.number != $n)
    | select(.body | test("(^|\n)\\**[Cc]oncept:?\\**:? *#" + $c + "([^0-9]|$)")) | "- #\(.number) \(.title // "")"'
}

# A malformed `Blocked by:` line cannot be trusted either way: escalate once (needs-human is terminal, so later
# passes skip the arc). $2 is the open_blockers_of output.
escalate_if_malformed() { # number open-blockers
  local sugg
  case "$2" in *'?malformed-blocked-by-line'*) ;; *) return 1 ;; esac
  log "  #$1 has a malformed Blocked by: line; escalating"
  sugg=$(suggest_blockers "$1")
  comment "$1" "Dispatcher: the \`Blocked by:\` line of this arc is malformed (each entry must be \`none\` or \`#<digits>\`, comma-separated), so it is held and needs a human.${sugg:+
Likely intended blockers (the other arcs of the same concept):
$sugg}
Fix the line and the arc can proceed."
  add_label "$1" needs-human
  act gh issue edit "$1" -R "$REPO" --add-assignee tsebens >/dev/null
  return 0
}

# Step 1. A board Status of Ready puts an arc on the radar but never overrides open blockers, whoever set it.
mirror_board_ready() {
  local n open
  for n in $(board_numbers_with_status "Ready"); do
    arc_has "$n" arc || continue   # not an open arc (closed, or not labeled arc)
    if arc_has "$n" needs-human || arc_has "$n" claimed || arc_has "$n" in-review || arc_has "$n" ready; then continue; fi
    open=$(open_blockers_of "$n" | tr '\n' ' ')
    if escalate_if_malformed "$n" "$open"; then continue; fi
    if [ -n "$open" ]; then
      log "  #$n is Ready on the board but has open blockers (${open% }); not promoting, leaving it blocked"
      arc_has "$n" blocked || add_label "$n" blocked
      continue
    fi
    log "  #$n is Ready on the board; promoting"
    if arc_has "$n" blocked; then swap_label "$n" blocked ready; else add_label "$n" ready; fi
  done
}

# Step 2. `blocked` arcs whose blockers are all closed (and readable) become ready.
unblock_arcs() {
  local n open
  for n in $(arcs_with blocked); do
    arc_has "$n" needs-human && continue
    open=$(open_blockers_of "$n" | tr '\n' ' ')
    if escalate_if_malformed "$n" "$open"; then continue; fi
    if [ -z "$open" ]; then
      log "  #$n: all blockers closed"
      swap_label "$n" blocked ready
      set_board_status "$n" "Ready"
    else
      log "  #$n: waiting on ${open% }"
    fi
  done
}

pr_has() { echo "$PR_LABELS" | jq -e --argjson n "$1" --arg l "$2" '.[] | select(.arc == $n) | .labels | index($l) != null' >/dev/null 2>&1; }

# Add an issue to the board if it is not there yet (plan review creates arcs without touching
# the board; the board is the dispatcher's to keep). Appends the new item to PROJECT_ITEMS.
ensure_on_board() { # number
  if echo "$PROJECT_ITEMS" | jq -e --argjson n "$1" '.[] | select(.number == $n)' >/dev/null; then return 0; fi
  local content item
  content=$(gh api "repos/$REPO/issues/$1" --jq .node_id 2>/dev/null) || return 1
  log "    #$1 not on the board; adding"
  if [ "$DRY_RUN" = "true" ]; then return 1; fi
  item=$(gh api graphql -F project="$PROJECT_ID" -F content="$content" -f query='
    mutation($project: ID!, $content: ID!) {
      addProjectV2ItemById(input: {projectId: $project, contentId: $content}) { item { id } }
    }' --jq '.data.addProjectV2ItemById.item.id') || return 1
  PROJECT_ITEMS=$(echo "$PROJECT_ITEMS" | jq -c --arg id "$item" --argjson n "$1" '. + [{item_id: $id, number: $n, state: "OPEN", status: "", priority: ""}]')
}

project() { # number wanted-status
  local current
  ensure_on_board "$1" || return 0
  current=$(echo "$PROJECT_ITEMS" | jq -r --argjson n "$1" '.[] | select(.number == $n) | .status')
  [ "$current" = "$2" ] && return 0
  set_board_status "$1" "$2"
}

project_arc_labels() {
  local n
  for n in $(echo "$ARCS" | jq -r '.[].number'); do
    arc_has "$n" needs-human && continue
    if arc_has "$n" in-review; then
      if pr_has "$n" changes-requested; then project "$n" "In progress"; else project "$n" "In review"; fi
    elif arc_has "$n" claimed; then project "$n" "In progress"
    elif arc_has "$n" ready;   then project "$n" "Ready"
    elif arc_has "$n" blocked; then project "$n" "Backlog"
    fi
  done
}

# Step 5 anomaly: an open arc whose timeline shows `closed` then `reopened` within a minute (something closed and
# reopened it, so a card may have flickered), or that has a merged PR saying `Closes #<n>` (it should be closed).
# $1 = arc number, $2 = normalised timeline JSON [{event, created_at, merged_at, body}] from arc_timeline.
log_arc_anomalies() {
  local n="$1" row
  row=$(jq -r '[.[] | select(.event == "closed" or .event == "reopened")] as $e
    | [range(1; $e | length) | select($e[.-1].event == "closed" and $e[.].event == "reopened"
        and (($e[.].created_at | fromdateiso8601) - ($e[.-1].created_at | fromdateiso8601)) <= 60)] | length' <<<"$2")
  if [ "${row:-0}" -gt 0 ]; then log "  anomaly: open arc #$n was closed then reopened within a minute"; fi
  row=$(jq -r --arg n "$n" '[.[] | select(.event == "cross-referenced" and .merged_at != null
      and ((.body // "") | test("(?i)\\b(close[sd]?|fix(e[sd])?|resolve[sd]?)[: ]+#" + $n + "\\b")))] | first | .merged_at // empty' <<<"$2")
  if [ -n "$row" ]; then log "  anomaly: open arc #$n has a PR merged at $row with Closes #$n"; fi
}

arc_timeline() { # number -> normalised timeline JSON, "[]" if the read fails
  gh api --paginate "repos/$REPO/issues/$1/timeline?per_page=100" \
    --jq '[.[] | select(.event == "closed" or .event == "reopened" or .event == "cross-referenced")
           | {event, created_at, merged_at: (.source.issue.pull_request.merged_at // null), body: (.source.issue.body // "")}]' \
    2>/dev/null | jq -s 'add // []' 2>/dev/null || echo "[]"
}

arc_title() { # number -> title from the ARCS snapshot ("" if unknown)
  echo "$ARCS" | jq -r --argjson n "$1" '.[] | select(.number == $n) | .title // ""' 2>/dev/null | head -n 1
}

# Start one development run for an arc. Prints the run URL (best effort) on success.
# The arc title is passed only to name the run in the Actions list (role-development.yml, run-name).
start_development() { # arc number
  gh workflow run "$DEVELOPMENT_WORKFLOW" -R "$REPO" --ref "$DEFAULT_BRANCH" -f "arc=$1" -f "title=$(arc_title "$1")" || return 1
  sleep 5
  gh run list -R "$REPO" --workflow "$DEVELOPMENT_WORKFLOW" --event workflow_dispatch --limit 1 \
    --json url --jq '.[0].url // empty' 2>/dev/null || true
}

# In-flight arcs that are parked on a person: `needs-human` on the arc, or on its open arc PR ($2: JSON array of
# {arc, labels}). A parked arc waits on Tristan, not on a worker, so it holds no worker slot. It still holds its
# `Touches:`: its branch is unmerged work on that slice of dev.
parked_arcs() { # "in-flight numbers" prs-json -> parked numbers
  local n
  for n in $1; do
    if arc_has "$n" needs-human || \
       jq -e --argjson n "$n" 'any(.[]; .arc == $n and (.labels | index("needs-human")))' >/dev/null 2>&1 <<<"${2:-[]}"; then
      echo "$n"
    fi
  done
}

# Claims ready arcs in priority order (then oldest first). Uses and updates in_flight_count and in_flight_touches.
# Priority only reorders: cap, blockers, overlap and needs-human are checked exactly as before.
claim_ready_arcs() {
  local n open t run_url plabel
  for n in $(claim_order); do
    drop_stray_ready "$n" && continue
    [ "$in_flight_count" -lt "$WORKER_CAP" ] || continue
    arc_has "$n" needs-human && continue
    open=$(open_blockers_of "$n" | tr '\n' ' ')
    if escalate_if_malformed "$n" "$open"; then continue; fi
    if [ -n "$open" ]; then log "  #$n is ready but has open blockers (${open% }); not claiming"; continue; fi
    t=$(touches_of "$n")
    if [ -z "$t" ]; then log "  #$n has no Touches: line; treating as touching everything"; t="."; fi
    # "." means "touches everything": it blocks, and is blocked by, every other arc.
    if [ -n "$(echo "$in_flight_touches" | grep -v '^$')" ] && \
       { [ "$t" = "." ] || grep -qx '\.' <<<"$in_flight_touches" || paths_overlap "$t" "$in_flight_touches"; }; then
      log "  #$n overlaps an in-flight arc; skipping"
      continue
    fi
    plabel=$(priority_label "$n")
    log "  claiming #$n ($plabel)"
    swap_label "$n" ready claimed
    if [ "$DRY_RUN" = "true" ]; then
      run_url="(dry run)"
    elif ! run_url=$(start_development "$n"); then
      log "  could not start a development run for #$n; reverting to ready"
      swap_label "$n" claimed ready
      continue
    fi
    comment "$n" "Dispatcher: claimed (priority: $plabel) and started a development run${run_url:+: $run_url}"
    in_flight_count=$((in_flight_count + 1))
    in_flight_touches="$in_flight_touches"$'\n'"$t"
  done
}

# Tests source this file with DISPATCH_LIB_ONLY=1 to get the functions without running.
if [ "${DISPATCH_LIB_ONLY:-}" = "1" ]; then return 0; fi

log "Dispatcher: repo=$REPO cap=$WORKER_CAP dry_run=$DRY_RUN"
load_arcs
load_board

log "1. Mirror board Ready -> label ready"
mirror_board_ready
load_arcs

log "1b. Recover stranded arcs"
recover_stranded
load_arcs

log "2. Unblock"
unblock_arcs
load_arcs

log "2b. Recover orphaned claims"
OPEN_ARC_PRS=$(gh api --paginate "repos/$REPO/pulls?state=open&per_page=100" \
  --jq '.[] | select(.head.ref | test("^arc/[0-9]+-")) | .head.ref | capture("^arc/(?<n>[0-9]+)-").n' || true)
recover_orphans "$OPEN_ARC_PRS"
load_arcs

log "2c. Recover stalled reviews"
STALL_PRS=$(gh api --paginate "repos/$REPO/pulls?state=open&base=dev&per_page=100" \
  --jq '[.[] | select(.head.ref | test("^arc/[0-9]+-")) | {number, arc: (.head.ref | capture("^arc/(?<n>[0-9]+)-").n | tonumber),
        sha: .head.sha, labels: [.labels[].name], updated_at}]' | jq -s 'add // []')
recover_stalled_reviews "$STALL_PRS" "$(date -u +%s)"

log "3. Claim"
in_flight=$( { arcs_with claimed; arcs_with in-review; } | sort -un)
parked=$(parked_arcs "$in_flight" "$STALL_PRS")
in_flight_count=$(( $(echo "$in_flight" | grep -c . || true) - $(echo "$parked" | grep -c . || true) ))
in_flight_touches=""
for n in $in_flight; do
  t=$(touches_of "$n")
  if [ -z "$t" ]; then log "  #$n is in flight with no Touches: line; treating as touching everything"; t="."; fi
  in_flight_touches="$in_flight_touches"$'\n'"$t"
done
log "  in flight: $in_flight_count/$WORKER_CAP ($(echo "$in_flight" | tr '\n' ' '))"
[ -z "$parked" ] || log "  parked on needs-human, holding no slot (Touches still held): $(echo "$parked" | tr '\n' ' ')"

DEFAULT_BRANCH=$(gh api "repos/$REPO" --jq .default_branch 2>/dev/null || echo dev)

compute_priorities
claim_ready_arcs

log "3b. Close concepts whose arcs are all closed"
OPEN_CONCEPTS=$(gh api --paginate "repos/$REPO/issues?state=open&labels=concept&per_page=100" \
  --jq '[.[] | select(.pull_request == null) | {number, labels: [.labels[].name]}]' | jq -s 'add // []')
ALL_ARCS=$(gh api --paginate "repos/$REPO/issues?state=all&labels=arc&per_page=100" \
  --jq '[.[] | select(.pull_request == null) | {number, state, body: (.body // "")}]' | jq -s 'add // []')
close_finished_concepts "$OPEN_CONCEPTS" "$ALL_ARCS"

log "3c. Close milestones whose sub-issues are all closed"
OPEN_ISSUES=$(gh api --paginate "repos/$REPO/issues?state=open&per_page=100" \
  --jq '[.[] | select(.pull_request == null) | {number, title, labels: [.labels[].name], sub_issues_summary}]' | jq -s 'add // []')
close_finished_milestones "$OPEN_ISSUES" "$(date -u +%s)"

log "4. Project labels onto the board"
load_arcs
load_board
# Open PR labels, keyed by arc number (from the arc/<n>- branch prefix), for the in-review split.
PR_LABELS=$(gh api --paginate "repos/$REPO/pulls?state=open&base=dev&per_page=100" \
  --jq '[.[] | select(.head.ref | test("^arc/[0-9]+-")) | {arc: (.head.ref | capture("^arc/(?<n>[0-9]+)-").n | tonumber), labels: [.labels[].name]}]' \
  | jq -s 'add // []')

project_arc_labels
CONCEPTS=$({ for l in concept design; do
  gh api --paginate "repos/$REPO/issues?state=open&labels=$l&per_page=100" \
    --jq '[.[] | select(.pull_request == null) | {number, labels: [.labels[].name]}]'
  done; } | jq -s 'add // [] | unique_by(.number)')
for n in $(echo "$CONCEPTS" | jq -r '.[].number'); do
  project "$n" "$(concept_status "$(echo "$CONCEPTS" | jq -r --argjson n "$n" '.[] | select(.number == $n) | .labels[]')")"
done
# Recently closed arcs, concepts and milestones are Done, and a closed arc carries no state label.
since=$(date -u -d '3 days ago' +%Y-%m-%dT%H:%M:%SZ)
CLOSED=$(gh api --paginate "repos/$REPO/issues?state=closed&since=$since&per_page=100" \
  --jq '[.[] | select(.pull_request == null) | select(([.labels[].name] | (index("arc") != null or index("concept") != null)) or (.title | test("^M[0-9]+ · "))) | {number, labels: [.labels[].name]}]' \
  | jq -s 'add // []')
for n in $(echo "$CLOSED" | jq -r '.[].number'); do
  project "$n" "Done"
  for l in ready claimed in-review blocked; do
    if echo "$CLOSED" | jq -e --argjson n "$n" --arg l "$l" '.[] | select(.number == $n) | .labels | index($l) != null' >/dev/null; then
      remove_label "$n" "$l"
    fi
  done
done

log "5. Anomalies (logged, not acted on)"
now=$(date -u +%s)
stale_before=$((now - STALE_MINUTES * 60))
for pr in $(gh api --paginate "repos/$REPO/pulls?state=open&base=dev&per_page=100" \
    --jq '.[] | select([.labels[].name] | index("changes-requested")) | .number'); do
  applied=$(gh api --paginate "repos/$REPO/issues/$pr/events?per_page=100" \
    --jq '[.[] | select(.event == "labeled" and .label.name == "changes-requested")] | last | .created_at // empty')
  [ -z "$applied" ] && continue
  if [ "$(date -u -d "$applied" +%s)" -lt "$stale_before" ]; then
    log "  PR #$pr has had changes-requested since $applied with no rework run clearing it; check the rework workflow's runs"
  fi
done

log "5b. Backstop CI verdicts"
BACKSTOP_PRS=$(gh pr list --repo "$REPO" --base dev --state open --limit 100 \
  --json number,headRefOid,labels,isDraft,updatedAt,comments,reviews \
  --jq '[.[] | {number, sha: .headRefOid, labels: [.labels[].name], draft: .isDraft, updated_at: .updatedAt,
        texts: ([.comments[].body] + [.reviews[].body])}]' 2>/dev/null || echo "[]")
backstop_ci_verdicts "$BACKSTOP_PRS" "$(date -u +%s)"

for n in $(echo "$ARCS" | jq -r '.[].number'); do
  log_arc_anomalies "$n" "$(arc_timeline "$n")"
done

log "Dispatcher done."
