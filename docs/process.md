# Development process

How work moves from an idea to `main` in Silent Water, and which agent does what. This is the spec the pipeline is built from: the role prompts in `.github/agents/`, the workflows in `.github/workflows/`, the shared actions in `.github/actions/` and the dispatcher in `.github/scripts/` all implement what is written here. When they disagree with this document, this document wins and the implementation is a bug.

The pipeline runs entirely as **GitHub Actions**. Each Claude role is a workflow job that runs the Claude Code CLI headless (`claude -p`) through the shared [`claude-role`](../.github/actions/claude-role/action.yml) action, on Tristan's Claude subscription; the dispatcher is plain shell. Everything about the pipeline is a file in this repository except its secrets, a few labels and variables, and the one scheduled task that notifies Tristan.

Tracked by [#62](https://github.com/tsebens/silent_water/issues/62); the migration to Actions by [#93](https://github.com/tsebens/silent_water/issues/93).

A one-page flow chart of this process, with the dispatcher's steps, the label table and the guardrails, is [`pipeline_flow.html`](pipeline_flow.html) (open it in a browser).

## Principles

- **The repo is the source of truth.** Roles, labels, the state machine, the dispatcher and every trigger live in version control and change through pull requests into `dev`. A change to the pipeline deploys when it merges to `dev`.
- **Issues are the queue.** Work waits as an issue in a known state, never as a pending run. A missed event costs minutes, not work: the dispatcher's cron reconciles from the labels.
- **Labels are the only state agents touch.** Workflows fire on a label being *added*. The board is a projection of the labels, written by the dispatcher alone, so agents never need board access and the board can never disagree with the labels for long.
- **Instructions come from the branch the workflow ran from, never from the PR under review.** PR-triggered jobs use `pull_request_target`, which runs the base branch's workflow and checks out the base branch; the PR head is fetched as content. A PR cannot rewrite the instructions of the agent reviewing it, nor the script of the job that holds the PAT.
- **One human gate per stage, and it is not Tristan.** Agents check each other. Tristan sees the pipeline when it stalls (`needs-human`) and when `dev` merges to `main`; a stall notifies him ("Notifying Tristan"). There is no look gate (decision #1391): asset arcs go straight to a PR, and Tristan reviews assets after merge and files follow-ups.
- **Bounded loops.** Every retry loop has a counter and an exit to a human.

## Branches

| Branch | Purpose | Who writes |
| --- | --- | --- |
| `dev` | **Default branch.** Integration; every arc lands here; the pipeline deploys from here | Review agent, by squash-merging; Tristan |
| `main` | Release branch: playable, promoted by Tristan | Tristan, by merging `dev` |
| `arc/<issue>-<slug>` | One arc's work, branched from `dev` | The development agent (build, then rework) |

Rules:

- `dev` is the default branch so that issue-triggered and scheduled workflows run from it and pull requests default to it. `main` is the release branch by convention and branch rules.
- Arc branches are created from the head of `dev`, never from `main`. Never force-push.
- Before opening a PR, the development agent merges `dev` into the arc branch and re-runs the checks. **A PR merges only when its head contains the current `dev`.** `.github/scripts/review_base.sh` (tested by `test_review_base.sh`) decides: `merge` (head contains `origin/dev`), `update` (it does not and `git merge-tree --write-tree` is clean) or `conflict`. On `update` the review agent merges `dev` into the PR branch (clean merges only), pushes and ends without merging; CI re-runs and the next `ci-green` restarts review. On `conflict` it requests changes and the development agent (rework mode) integrates; the review agent never resolves conflicts. File overlap is not a condition: a stale base is never merged. The agent re-checks `origin/dev` immediately before `gh pr merge` and falls back to `update` if `dev` moved during review.
- **Serialisation** comes from strict branch protection on `dev` ([`branch_protection.md`](branch_protection.md)): a second merge on an outdated base is refused by GitHub, and the review agent then falls back to `update`. `role-review.yml` keeps its per-PR concurrency group and has no repo-wide group, because a group keeps one pending run and cancels the rest, which would silently drop reviews.
- PRs into `dev` are **squash-merged** by the review agent, so `dev` reads as one commit per change and `dev → main` is a readable diff. The merged branch is deleted.
- Draft PRs are never touched by the pipeline. Open a draft when a PR is not ready to be reviewed and merged.

## Identity

All roles act with the `GH_MCP_PAT` token, i.e. as Tristan. Consequences: agent activity is not distinguishable from Tristan's in history; a formal GitHub approval is impossible (an author cannot approve their own PR), so the review verdict is a review comment plus the `approved` label; `needs-human` assigns Tristan to himself, so GitHub does not notify (`notify.yml` covers that instead). A GitHub App token per role would fix all three and is a later secret swap in the workflows, not a redesign.

## Roles

Seven roles. Six are Claude jobs; the dispatcher is deterministic code. A notifier (`notify.yml` and a Claude scheduled task) brings stops to Tristan; it is not a role, because it acts only on his answers.

| Role | Runs as | Started by | Input | Output |
| --- | --- | --- | --- | --- |
| **Head developer** | Interactive Claude session with Tristan | Conversation | Ideas | A `concept` issue (labelled `concept` when ready for breakdown) |
| **Organization agent** | `role-organization.yml` | `concept` or `plan-rejected` added to an issue | The concept | A `## Proposed breakdown` comment; `plan-proposed` |
| **Plan-review agent** | `role-plan-review.yml` | `plan-proposed` added | The proposal | Arc issues (`blocked`; the dispatcher promotes) and `plan-approved`; or objections and `plan-rejected` |
| **Dispatcher** | `dispatch.yml`, shell | Any label change or close on issues and PRs; cron `*/30` | Labels | Unblocks arcs, claims up to the worker cap, starts development builds, projects labels onto the board |
| **Development agent** | `role-development.yml` | Build: `gh workflow run` from the dispatcher. Rework: `changes-requested` added to an `arc/*` PR. | A `claimed` arc, or a sent-back PR | A PR into `dev` with a `## Handoff` comment (asset arcs: with their sheets embedded); or a pushed fix with a `## Rework` reply |
| **Review agent** | `role-review.yml` | `ci-green` added to a PR into `dev` | The PR | `## Review: accepted` + `approved` + squash-merge; or `## Review: changes requested` + `rework:N` + `changes-requested`; or escalation |
| **Audit agent** | `role-audit.yml` | Hourly cron, gated to every `PIPELINE_REVIEW_INTERVAL` minutes (default 360) and only when something happened; or by hand | The pipeline's own runs, transcripts and timelines since the last audit | A report comment on the standing "Pipeline health" issue; unlabelled `Concept:` proposals assigned to Tristan |

### Head developer

Talks with Tristan about a feature, fix or adjustment until the idea is solid. Writes one concept issue per idea: the problem, the intended player experience, constraints, what is explicitly out of scope, and any design-doc sections it touches. Does not break the work down and does not write code. If the conversation settles an open design question, records it as a `Decision:` issue and in the design doc, as CLAUDE.md requires. Applying the `concept` label starts the organization job, so the head developer creates the issue first and labels it when the text is final.

Thinking that is not final lives in GitHub issues, labelled `design`: a draft `Concept:` issue, or a `Design:` note issue (one per theme, thoughts accumulating as comments). `design` is inert: no workflow triggers on it and no role applies or removes it. To hand off, the head developer, with Tristan, removes `design` and adds `concept` (or, from a `Design:` note when it is ripe, writes `Concept:` issues, and a `Decision:` where the design doc changes).

### Organization agent

Reads the concept, the design doc, the open milestones and the open arcs. Decides whether the concept is one arc or several. For each proposed arc it writes a title as `M<n>.? · <name>` under an existing milestone (the `<k>` is left for plan review to assign; if no milestone fits it proposes one, numbered as the highest `M<n>` among open and closed issues plus one, and escalates), a scope, headless acceptance criteria, `Touches:` (its blast radius, as exact file paths; a directory only if the arc touches every file in it) and `Blocked by:` (dependencies: `Arc N` within the plan or a real open arc's number, never a concept number; it computes overlaps against open arcs by those paths before proposing and chains any two arcs whose `Touches:` overlap). Plan review treats a folder-prefix-only overlap as a nit when both arcs name their files exactly, and rejects real file overlaps that are not chained. Posts the breakdown as a comment and applies `plan-proposed` (removing `plan-rejected` on a retry). Creates no issues. Two rejections on one concept escalate instead of a third proposal.

### Plan-review agent

Checks the proposal against the concept and the design doc: fidelity, design consistency, size (one development job each), verifiability, dependencies, naming (only that the milestone exists and is open and its number is unique, or for a new milestone, unused; arc numbers are never a rejection reason). On approval it assigns each arc's `<k>` (next free under the milestone, open and closed sub-issues counted; plan review is serialised so this cannot race), creates the arcs as sub-issues of their milestones with `arc` and `blocked` and stops (the dispatcher's Unblock step promotes unblocked arcs to `ready`; the approval comment lists which are ready now), and applies `plan-approved`; it records the `Arc N → #<number>` mapping as it creates arcs and, before approving, reads every arc back and fixes any `Blocked by:` line that is not `none` or comma-separated `#<digits>`. On rejection it comments objections and swaps `plan-proposed` for `plan-rejected`, which starts another organization job. A second rejection escalates to `needs-human` instead.

### Dispatcher

`.github/workflows/dispatch.yml` running `.github/scripts/dispatch.sh` (unit-tested by `test_dispatch.sh` in CI; dry-runnable from the Actions tab). Deterministic shell against the GitHub API, no Claude. It runs on every label change and close on issues and PRs (the primary clock: a merge or a new `ready` is handled within seconds) and on a 30-minute cron (recovery from a lost event). PR events use `pull_request_target`, so the workflow and script always come from `dev`; the job holds the PAT and must never run a PR's own copy of itself. Each run:

1. Exits immediately if the repository variable `PIPELINE_PAUSED` is `true`.
2. **Mirrors the board.** Arcs whose board Status is Ready but which lack the `ready` label get it, so Tristan can promote work from the board UI, **but only if the arc has no open blocker**. A board Status of Ready never overrides open blockers, whoever or whatever set it (Tristan, `github-project-automation[bot]`): such an arc is logged and left `blocked` (the label is added if missing), step 7 returns its card to Backlog, and step 3 promotes it once its blockers close, so nobody promotes it again.
   - **Recovers stranded arcs** (early, so Unblock can promote on the same run). An open arc that carries `arc` but none of `blocked`, `ready`, `claimed` or `in-review`, and not `needs-human`, lost its state label (a label swap was interrupted). The dispatcher logs it, puts it back on `blocked` and comments with a hidden marker (`dispatcher:stranded-reverted`). If the marker is already there, it escalates to `needs-human` with `tsebens` assigned instead. Recovery never writes `ready` or `claimed`. To make stranding rare, every state-label change is one `gh issue edit --remove-label A --add-label B` (`swap_label`), and `gh` calls retry an HTTP 5xx up to twice more with backoff before failing as before.
3. **Unblocks.** For each `blocked` arc, if every issue in its `Blocked by:` line and in GitHub's native blocked-by dependencies is closed, swap `blocked` for `ready`. Blockers are read fresh from the API, never from the run's snapshot, and a read that cannot be trusted counts as an open blocker, in both steps 2 and 3 and again at claim time: a blocker that cannot be looked up, a body that cannot be read, a missing or blank `Blocked by:` line (write `none` for no blockers), a **malformed** line (any entry other than `none` or `#<digits>`: a bare `#`, `Arc 3`, stray words), or an unreadable dependencies list. A malformed line blocks: the dispatcher leaves the arc unpromoted and unclaimed, logs the reason, and applies `needs-human` with `tsebens` assigned, commenting the likely intended blockers (the concept's other open arcs). Automation therefore never gives `ready` or `claimed` to an arc with an open blocker; only an arc with no open blocker can be promoted, by the dispatcher or by hand.
4. **Recovers orphaned claims** (before claiming, so a revert frees its in-flight slot first and `WORKER_CAP` is never exceeded). A `claimed` arc is an orphan if it has no open `arc/<n>-*` PR, its claim comment (the dispatcher's own, which names the run) is older than `ORPHAN_GRACE_MINUTES` (default 15; unrelated to `STALE_MINUTES`) and that development run is no longer queued or in progress (with no run URL in the comment, any live development run counts). The dispatcher logs it, swaps `claimed` for `ready` and comments naming the dead run, with a hidden marker (`dispatcher:orphan-reverted`). If the marker is already in the arc's comments, it was orphaned before: the arc gets `needs-human` and `tsebens` assigned instead of a second revert. No label is created. A failed run lookup counts as alive.
4b. **Recovers stalled reviews** (after orphan recovery, before claiming). An arc labelled `in-review` whose open `arc/<n>-*` PR carries none of `ci-green`, `changes-requested` and `needs-human`, and whose latest `CI` run on the PR head is `completed` as `cancelled`, `failure` or `timed_out` (or does not exist) for longer than `STALL_MINUTES` (default 45; for no run, since the PR was last updated), is stalled: the backstop for a verdict that never labelled it. A run on its first attempt is re-run once (`gh run rerun --failed`). A run already retried (attempt 2 or more), or no run at all, gets a PR comment (marker `dispatcher:ci-stalled`) and `needs-human` with `tsebens` assigned. A queued or running run, a labelled PR and a younger one are untouched, and a re-run run is in progress, so a second pass does nothing. It adds no label other than `needs-human`.
5. **Claims.** First drops a stray `ready` from any arc already `claimed` or `in-review`. In-flight count = open arcs labeled `claimed` or `in-review` (a PR awaiting review or rework still occupies its slice of `dev`). An in-flight arc that is **parked** (`needs-human` on the arc or on its open arc PR) is waiting on Tristan, not on a worker, so it is left out of the count; its `Touches:` still block overlapping claims, because its branch is unmerged work on that slice of `dev`. While in-flight is below `WORKER_CAP` (repository variable, start at 2): take the `ready` arc of highest effective Priority (oldest first among equals; see below) whose `Touches:` do not overlap any in-flight arc (prefix-directory match, except that `docs`, `tests`, `tests/unit` and the design doc are compared by exact path only, so `Touches:` names files there and folders under `src/`; an arc with a directory in `Touches:` still blocks by prefix, and an arc with no `Touches:` line counts as touching everything; the check stays conservative), swap `ready` for `claimed`, start `role-development.yml` with `gh workflow run` (inputs: the arc number, and its title, which only names the run in the Actions list as `Build #<n> · <title>`), and comment the run URL on the arc, naming the priority and its source (`claiming #1353 (Critical, from concept #1351)`). If the run cannot be started, revert to `ready`.
6. **Closes finished concepts.** Any open `concept` issue carrying `plan-approved` (and not `needs-human`) whose arcs, found by their `Concept: #<n>` line, are all closed is closed as completed; a concept with no arcs is never closed. This backstops the review agent's Accept step 4.
   - **Closes finished milestones.** Any open milestone issue (title `M<n> · …`, not `needs-human`) with at least one sub-issue, all of them closed, is closed as completed once the last sub-issue has been closed for `MILESTONE_QUIET_HOURS` (default 24). The quiet period keeps a milestone that is still receiving arcs open between two of them. A closed milestone that gets new work is reopened by whoever files that work (the head developer, when the concept is written), since plan review only places arcs under open milestones.
7. **Projects labels onto the board**, first adding any arc, concept or `design` issue that is not yet a project item (plan review creates arcs without touching the board): arcs `blocked` → Backlog, `ready` → Ready, `claimed` → In progress, `in-review` → In review (or In progress while the PR carries `changes-requested`), closed → Done; concepts `plan-approved` → In progress, otherwise Backlog; open issues labelled `design` (draft concepts and `Design:` notes) → Backlog, closed → Done; closed milestones → Done. Closed arcs also lose any stale state label. Items carrying `needs-human` are left where they are. **Fresh-read rule:** every board write for a status other than Done re-reads the issue's `state` from the REST API immediately before the mutation, and skips with a log line if it is closed (the board snapshot's `content.state` is a second guard; a failed read also skips). A stale label or snapshot can therefore never put an open status on a closed issue.
8. **Backstops CI verdicts** (step 5b of the script). Every open, non-draft PR into `dev` carrying neither `changes-requested` nor `needs-human`, and not updated for `BACKSTOP_MINUTES` (default 60), must have a CI verdict on its current head. If the head has no `CI` pull-request run, the dispatcher starts CI once by closing and reopening the PR (`ci.yml` has no manual trigger). If the latest run on the head passed and no `## Review:` comment or review names the head SHA, it re-adds `ci-green` the way `verdict` does (remove, then add), which starts review. A queued, running, failed or cancelled run is left alone (the verdict job and step 4b own those). Each recovery is logged as an `anomaly:` line. No new labels and no empty commits.
9. **Logs anomalies**: an arc PR that has carried `changes-requested` for 30+ minutes with no rework run clearing it; an open arc whose timeline shows `closed` then `reopened` within a minute; an open arc with a merged PR saying `Closes #<n>`.

The dispatcher is the only thing that starts builds: `ready` is a queue marker, not a trigger.

### Development agent

One role, four modes, chosen by the event.

**Build** (started by the dispatcher with the arc number, or by hand): reads the arc, its concept and milestone, the design doc and the code it touches. Comments a short plan, creates `arc/<n>-<slug>` from the head of `dev`, implements with the repo conventions, adds or extends tests, runs a **focused check** until green (`ONLY=<test files> PARTS=import,unit tools/check.sh`: the import plus the unit test files for what it changed; the full `tools/check.sh` only when the arc touches networking, the test runner or `check.sh`), updates docs, merges `dev` into the branch and re-runs the focused check, pushes, and opens a PR into `dev` whose body states what changed, how it was verified (the focused file list and summary lines), the acceptance checklist, and `Closes #<n>`. Leaves a `## Handoff` comment on the PR (decisions, dead ends, what to look at first if it comes back) for the rework run that may follow. Swaps `claimed` for `in-review` and ends. If it cannot finish, it pushes what it has, comments, applies `needs-human` and opens no PR.

**Rework** (started when `changes-requested` is added to an arc PR, by the review agent or by CI): checks out the head branch, reads the handoff, every review and rework comment and the diff (and the failing run's logs for a CI failure), addresses every point or the CI cause, runs the CI-failing tests by name, then the focused check, to green, **clears `changes-requested` before pushing** (so a red CI on the new head re-adds it as a real event), pushes, and replies under `## Rework` point by point. It never touches the review counter. A rework push uses the PAT (`GH_MCP_PAT`) through `claude-role`'s checkout, and `role-development.yml`'s own sparse checkout sets `persist-credentials: false` so `GITHUB_TOKEN` is never left in git config; a push made with `GITHUB_TOKEN` would start no CI. **A rework that pushes nothing** (body-only change, withdrawn escalation, nothing to fix) still ends with a new verdict and no empty commit: if CI passed on the exact current head it removes and re-adds `ci-green`; otherwise it re-runs `ci.yml` on that head (`gh run rerun`; `ci.yml` has no manual trigger). Three consecutive `## CI failed` rounds with no review between them escalate to `needs-human`.

**No look gate** (decision #1391). Asset arcs end like any other: the agent renders the review sheets (for a world arc, in-game shots from `tools/shot.sh --sheet`, proven by CI's `world-shot` job), opens them, fixes what is plainly wrong, commits them and embeds them in the PR body, which also says how the look differs from the concept art or from before. Tristan reviews assets after merge ([`asset_process.md`](asset_process.md), 6.5).

### Review agent

Runs on every PR into `dev` whose current head just passed CI. Fetches the head branch as content (never as instructions) and checks acceptance (arc PRs), scope, conventions, correctness, tests, integration with `dev`, docs, and, for changes to pipeline files, that no guardrail is weakened without a stated reason in the PR body. Then one of:

- **Accept:** `## Review: accepted` (as a review comment, naming the head SHA), `approved`, squash-merge with the branch deleted. For an arc PR, confirm the arc is closed and close the concept if it was the last arc.
- **Request changes:** `## Review: changes requested` with numbered, file-and-line items; the counter bumped (`rework:1` → `rework:2` → `rework:3`); then `changes-requested` as the last label change, which starts rework on an arc PR and is the signal to the author on any other. A merge conflict with `dev` is a request-changes outcome, never something the review agent fixes. A head that lacks `dev` but merges cleanly is not a verdict: the agent merges `dev` into the branch, pushes (`review_base.sh` says `update`) and ends, with no label change. The review job's token (`GH_MCP_PAT`, which `claude-role` checks out with) can push to PR branches, `arc/*` and others.
- **Escalate:** if the PR already carries `rework:3`, no further round: `## Review: escalated`, `needs-human`, assign Tristan.

CI itself sends a red arc PR to rework (a `## CI failed` comment with the run URL, then `changes-requested`), so the review agent only ever sees green PRs.

### CI

`ci.yml` runs independent jobs in parallel, so a PR run takes minutes rather than the sum of its checks (target about 5; each job has its own `timeout-minutes`, and the run stays inside 30):

| Job | Runs |
| --- | --- |
| `clear-green` | Local PRs only. Removes `ci-green` first, so the label only ever describes the current head. Holds the PAT; no checkout, runs no PR code |
| `dispatcher-tests` | `test_dispatch.sh`, `test_ci_verdict.sh`, `test_ci_recovery.sh`, `test_cadkit_failure_issue.sh` and `test_review_base.sh` |
| `asset-pipeline` | `uv run pytest` in `tools/asset_pipeline` |
| `cadkit` | cadkit tests, without the tree sync check (`cadkit verify`), which is opt-in since decision #2126; gated on the changed paths on a PR (always on a push), so it is the one job allowed to be `skipped`. A PR runs the fast set plus the slow tests its changed files select (`CADKIT_CHANGED`, `tools/cadkit/tests/selection.py`; a change under `tools/cadkit/cadkit/` selects all; a folder under `assets/models/` with no build script selects nothing); a push to `dev` runs everything. Both have a 10-minute limit; the whole suite takes about two minutes since the determinism test builds two scenes after four others, not after every scene (#2287, #2291, #2292) |
| `cadkit-report` | Push to `dev` only: opens, updates or closes the single "cadkit full suite failing on dev" issue from the `cadkit` result (`cadkit_failure_issue.sh`). `cadkit-nightly.yml` runs the full suite nightly and does the same. Not part of `verdict` |
| `terrain-textures` | `tools/terrain_textures` tests |
| `organic-textures` | `tools/organic_textures` tests |
| `interior-textures` | `tools/interior_textures` tests |
| `rockgen` | `tools/rockgen` tests |
| `unit` (4 shards) | `tools/check.sh` with `PARTS=import,unit`, `SHARD=i`, `SHARDS=4`: import, then one shard of the Godot unit tests. Files are dealt to shards by their measured time in `tests/test_weights.json` (heaviest first, each to the least-loaded shard; a file not listed counts as 1 s), so the shards finish together. Refresh a file's entry when it grows by a minute or more: the runner prints `TIME <ms> <file>` for every file |
| `shard-coverage` | `PARTS=import,coverage`: the shard lists cover every test file exactly once, for shard counts 1 to 6 |
| `godot-integration` | `PARTS=import,net,autotest,small`: net smoke test, three-instance autotest, style bible, asset sizes, export presets |
| `verdict` | Needs every job above, `if: always()` |
| `world-shot`, `docker-cleanup`, `windows-paths` | Independent, and not part of the verdict |

`tools/check.sh` with no `PARTS` still runs everything, which is what a developer runs locally. **CI is the full gate**: the development role runs only a focused check (`ONLY=a.gd,b.gd`, which narrows the unit part to the named files in `tests/unit/` and fails on a missing name), and CI runs every test on every PR. A missed test costs one CI round, which is cheap.

**The verdict rule** (`.github/scripts/ci_verdict.sh`, tested by `test_ci_verdict.sh`): a needed job passes only with result `success`. `failure`, `cancelled` (which is how a timeout appears), any unknown result and `skipped` are failures; the single exception is `skipped` for the path-gated `cadkit` job. On a pass the verdict adds `ci-green`. On a failure it posts `## CI failed` naming each failed job and, on an `arc/*` PR, adds `changes-requested`. **Red on `dev` too.** `verdict` looks up the latest completed push run of `ci.yml` on `dev` and partitions the failed jobs into those also red there and those red only on the PR. If every failed job is also red on `dev`, the PR cannot fix it: the `## CI failed` comment says "same job red on dev", names the jobs, and notes that the failed jobs are re-run once `dev` recovers (see below); no `changes-requested` is added and no rework run starts. If any failed job is green on `dev`, the PR goes to rework as usual and the comment lists the dev-red jobs separately. If the lookup fails or finds no run, behaviour is unchanged (rework). No new label. Because `verdict` runs even when a job was cancelled, a PR run ends in exactly one verdict and is never left unlabelled. Pushes to `dev` and `main`, and fork PRs, get the pass/fail result without labels.

**Re-run when `dev` recovers.** `ci-recovery.yml` has a second job on `workflow_run` for `CI` that fires for push runs on `dev`, whatever their conclusion. It runs `ci_dev_recovery.sh` (tested by `test_ci_dev_recovery.sh`) from the default branch, with no PR code and the PAT. The script compares the run's jobs with the previous completed `dev` push run; a job that went red to success is "recovered". For each open PR into `dev` whose latest `## CI failed` comment says "same job red on dev" and lists a recovered job in that section, it re-runs the failed jobs (`gh run rerun --failed`) of the PR's latest CI run, but only if that is the run the comment names, it is not green, and it is still on attempt 1. The attempt check makes it idempotent: a second green `dev` run finds attempt 2 and does nothing. A PR that then goes green is reviewed as usual; one that still fails takes the normal verdict and rework path. If any lookup fails, nothing is re-run. No label or marker comment is used.

**Cancelled checks retry once.** A `cancelled` job is a timeout or a runner loss, not a failing test, so rework cannot fix it. On an arc PR where every failed job is `cancelled`, `verdict` posts nothing and adds no label. `ci-recovery.yml` (`workflow_run`, completed; default-branch copy, no PR code, holds the PAT) then runs `ci_recovery.sh` (tested by `test_ci_recovery.sh`): on attempt 1 it re-runs the failed jobs once (`gh run rerun --failed`); if attempt 2 is cancelled too it comments `## CI cancelled twice` (run link, attempt, jobs) and applies `needs-human` with `tsebens` assigned. Any genuine `failure` is left to `verdict` and goes to `changes-requested` as before; non-arc, fork and push runs get nothing. The workflow is separate from `ci.yml` because a run can only be re-run once it has completed. `timeout-minutes` is unchanged.

**Token boundary.** Only `clear-green` and `verdict` hold the PAT, and neither runs PR code: `verdict` checks out the PR's **base** commit, so the script it runs with the PAT is the trusted copy, not the PR's. A PR that changes `ci_verdict.sh` is tested by `dispatcher-tests` but only takes effect once merged. (On the PR that introduced the script, the base has none, and `verdict` fails closed without labelling.) The PR-code jobs have read-only `contents` and no secrets.

### Audit agent

Read-only on the pipeline. Gathers every workflow run since the last audit (conclusions, durations, failed-job logs, transcript artifacts), the label timelines and role comments on issues and PRs updated in the window, and the dispatcher's logs, then works a fixed checklist: duplicate arc numbers, double claims, inconsistent labels, stuck PRs, re-fire loops, skipped-run storms, rework and escalation causes, concurrency cancellations and near-timeouts, recurring plan-review and review findings, CI failure causes, PAT-bearing jobs on PR-controlled refs, and cost per role. It reads its own previous reports for trends and to avoid re-filing. Output: one comment per audit on the standing **"Pipeline health"** issue (first line `<!-- audit: <ISO> -->`, which is the next run's watermark), and for each actionable finding an **unlabelled** `Concept:` issue assigned to Tristan with the evidence. Applying `concept` is Tristan's acceptance; the auditor never applies pipeline labels, edits files, renumbers or closes anything, and uses `needs-human` only for a PAT-bearing job on PR code, a runaway, or budget burning with nothing merging.

The cron runs hourly as a floor; a shell gate enforces the real interval from `vars.PIPELINE_REVIEW_INTERVAL` (a schedule cannot read variables) and skips when no run, issue or PR has changed since the watermark.

## Asset concepts

Mechanical assets (controls, panels, furniture, stations) are built by the same pipeline, with one spec on top of this one: [`asset_process.md`](asset_process.md). In short:

- A station enters as a concept issue whose body is a **station brief** (template `.github/ISSUE_TEMPLATE/station_brief.md`): concept images committed to the repo, an authoritative list of functions, and what the review may and may not compare against the art.
- The organization agent scans the asset library (`cadkit catalogue`), breaks the whole station down at once, and proposes one arc per new scene, one ordinary development arc per new control behaviour, and a final assembly arc. `Blocked by:` chains are the recursion: leaves build first.
- **Tristan approves neither the look (decision #1391) nor, in general, the breakdown.** Plan review creates the arcs as soon as the plan passes. It stops for him first only when the breakdown has an open question marked (approval): it posts `## Plan review: questions for Tristan` and applies `needs-human`; he answers, removes `needs-human` and re-applies `plan-proposed`.
- The development agent builds each scene with `cadkit` (a parametric CAD script, geometric checks, a Godot test, committed review renders). CI does not check generated files against their scripts (decision #2126): the development agent rebuilds them with `cadkit build` and never edits them by hand.
- The review agent checks the PR as usual. It requires the committed renders to be embedded in the PR and nothing plainly broken (missing geometry, wrong palette roles, z-fighting, clipping); it does not request changes on taste. Tristan's feedback after a merge is a short follow-up concept.
- Roles that work with assets get the cadkit environment on their runner (`.github/actions/setup-cadkit`); the development role also gets Xvfb and a software Vulkan driver for rendering (`setup-render`), which serves both `cadkit sheet` and, for a world arc's in-game sheets, `xvfb-run -a tools/shot.sh <camera> --sheet 0,20,100 --out sheet.png`.

## Issues and labels

### Issue kinds

| Kind | Title | Label | Created by | Parent |
| --- | --- | --- | --- | --- |
| Concept | Free-form, usually `Concept: …` | `concept` | Head developer | None |
| Station brief | `Concept: <station>`; the body is a brief (`asset_process.md`) | `concept` | Head developer | None |
| Milestone | `M<n> · <name>` | none | Tristan or head developer. Closed by the dispatcher once every sub-issue is closed (after a quiet period); reopened by whoever files new work under it | None |
| Arc | `M<n>.<k> · <name>` (`<k>` assigned by plan review at creation) | `arc` | Plan-review agent (or the head developer for a shakedown) | Its milestone |
| Design note | `Design: …` | `design` | Head developer | None |
| Decision | `Decision: …` | `decision` | Anyone | None |
| Discovered work | Free-form | `arc` once scoped | Any agent that finds it | Its milestone |

Milestone numbers are unique and never reused. The next one is the highest `n` among all `M<n> ·` issues, open and closed, plus one (`gh issue list --state all --search 'M in:title'`). Plan review checks a proposed new number is unused and that no two issues hold the target milestone's number; a duplicate escalates to `needs-human`.

### Labels that drive automation

Every workflow fires on a label being **added**; a label already present fires nothing. Applying a label is starting a job.

| Label | On | Meaning | Added by (starts) | Removed by |
| --- | --- | --- | --- | --- |
| `design` | issue | Still being thought through; not ready for breakdown. Inert: fires nothing. Remove it and add `concept` to hand off | Head developer | Head developer |
| `concept` | issue | A concept issue, ready for breakdown | Head developer (starts organization) | never |
| `plan-proposed` | concept | Breakdown awaits plan review | Organization agent (starts plan review) | Plan-review agent |
| `plan-rejected` | concept | Breakdown sent back; counts toward the plan cap | Plan-review agent (starts organization) | Organization agent |
| `plan-approved` | concept | Arcs created; concept closes with its last arc | Plan-review agent | never |
| `arc` | issue | A unit of work | Plan-review agent | never |
| `blocked` | arc | Waits on `Blocked by:` issues | Plan-review agent | Dispatcher |
| `ready` | arc | Queued for the dispatcher | Dispatcher, Tristan | Dispatcher (claim; also drops a stray `ready` from a claimed/in-review arc) |
| `claimed` | arc | A development build has it | Dispatcher | Development agent |
| `in-review` | arc | Has an open PR | Development agent | Dispatcher, when the arc closes |
| `ci-green` | PR | CI passed on the current head: every job of the run succeeded | CI `verdict` job, with the PAT (starts review) | CI `clear-green` job at the start of the next PR run |
| `changes-requested` | PR | Rework needed | Review agent, or CI `verdict` job on a red arc PR (starts rework on arc PRs) | Development agent (rework), before its push; review agent on a later accept |
| `rework:1` `rework:2` `rework:3` | PR | Review rounds so far | Review agent | never (replaced) |
| `approved` | PR | Review passed | Review agent | never |
| `needs-human` | any | Pipeline stopped here; Tristan decides (notifies him) | Any agent, with Tristan assigned | Tristan |

`plan-needed` belonged to the retired scheduled-task pipeline and is unused; it may be deleted.

### Priority

The board's **Priority** field (id 446599904 on project #1: Critical > Important > Standard > Low) orders claims. The dispatcher only reads it, never writes it; only Tristan, or an interactive session on his say-so, sets it. It reorders the queue and nothing else: the worker cap, overlap check, `needs-human` handling and blocker checks are unchanged, and a blocked arc never becomes ready because of its Priority.

- **Effective priority** of an arc is the highest of the values actually set on the arc, its `Concept:` issue and its parent milestone. Unset values do not take part; if none of the three is set, the arc is Standard (source `default`). A lower value on an arc than on its concept therefore has no effect: the highest set value wins. Why: a Low on a concept or milestone must reach arcs that plan review creates unset.
- **Lifted through blockers.** An open arc that blocks a higher-priority arc, directly or through a chain of `Blocked by:` lines and native dependencies, takes that priority, so the work that unblocks urgent work is claimed first.
- **Waits on a non-arc.** When a chain above Standard waits on an open issue that is not an arc, the run logs `#n (Critical) waits on non-arc #m`, once per run.
- **Ties** fall back to age, oldest first.

### Board projection

The dispatcher is the only writer of board Status, and it never writes an open status onto a closed issue (it re-reads the issue's state just before each write). Agents never update the board; Tristan may, and the dispatcher mirrors a manual move to Ready back onto the `ready` label when the arc has no open blocker; with open blockers the move is ignored, the arc stays `blocked` and its card returns to Backlog.

**Ready holds arcs only.** It is the dispatcher's queue: an arc there is claimed and built. For anything else the column means nothing to automation, so an issue that is not an arc sitting in Ready only looks like stalled work. Work that needs a person (a playtest, files only Tristan has, a decision) stays in **Backlog** with that person assigned until it is done; a milestone's own card stays in Backlog or In progress and goes to Done when the dispatcher closes it.

| Board Status | Concept | Arc | Milestone, human task |
| --- | --- | --- | --- |
| Backlog | Awaiting breakdown or plan review; any open `design` issue (draft concept or `Design:` note) | `blocked` | Open; a human task carries its assignee |
| Ready | Not used | `ready` | Not used |
| In progress | `plan-approved`, arcs in flight | `claimed`, or `in-review` with `changes-requested` on the PR | A milestone with arcs in flight (set by hand) |
| In review | Not used | `in-review`, PR awaiting CI or review | Not used |
| Done | Closed | Closed | Closed |

## State machine

### Concept

```
concept added ─► organization agent ─► plan-proposed ─► plan-review agent
                                                            │
                            ┌───────────────────────────────┤
                            ▼                               ▼
                     plan-rejected (×1)                plan-approved → arcs exist
                            │
                            ▼
                     organization agent ─► plan-proposed ─► plan-review agent
                                                            │
                            ┌───────────────────────────────┤
                            ▼                               ▼
                     plan-rejected (×2) → needs-human  plan-approved
```

An asset proposal with open questions marked (approval) has one more stop: a passing plan goes to `needs-human` (`## Plan review: questions for Tristan`) instead of `plan-approved`, and Tristan's re-applying `plan-proposed` with his answers sends it back through plan review, which then creates the arcs ([`asset_process.md`](asset_process.md), 6.3). His `plan-rejected` does not count toward the two-rejection cap.

### Arc

```
blocked ──(blockers closed)──► ready ──(dispatcher, cap)──► claimed ──(build)──► in-review
                                                                                    │
                                          ┌─────────────────────────────────────────┤
                                          ▼                                         ▼
                              CI green → ci-green → review agent       CI red → changes-requested → rework
                                          │                                         │
                ┌─────────────────────────┼─────────────────────┐                   │
                ▼                         ▼                     ▼                   │
         approved, merged         changes-requested        rework:3 already         │
         arc closed, Done         rework:n+1               → needs-human            │
                                          │                                         │
                                          ▼                                         ▼
                                       rework ──(clear label)──► push → CI ─────────┘
```

## Triggers

| Workflow | Event | Condition (`if:`) | Godot |
| --- | --- | --- | --- |
| `role-organization.yml` | `issues.labeled` | label is `concept` or `plan-rejected`; issue lacks `needs-human`, `plan-proposed`, `plan-approved` | no |
| `role-plan-review.yml` | `issues.labeled` | label is `plan-proposed`; lacks `needs-human`, `plan-approved` | no |
| `dispatch.yml` | `issues` labeled/unlabeled/closed/reopened; `pull_request_target` labeled/unlabeled/closed; cron `*/30`; manual (dry run) | — | no |
| `role-development.yml` | `workflow_dispatch(arc)` (build); `pull_request_target.labeled` (rework) | rework: label is `changes-requested`; base `dev`; head `arc/*`; same-repo head; lacks `needs-human` | yes |
| `role-review.yml` | `pull_request_target.labeled` | label is `ci-green`; base `dev`; same-repo head; not draft; lacks `needs-human` | yes |
| `role-audit.yml` | cron `17 * * * *`; manual (`force`) | gate: `PIPELINE_REVIEW_INTERVAL` minutes elapsed (default 360) and activity since the watermark | no |
| `ci.yml` | `push` to `dev`/`main`; `pull_request` | — | yes |
| `notify.yml` | `issues.labeled`; `pull_request_target.labeled` | label is `needs-human` | no |

Every job also requires `vars.PIPELINE_PAUSED != 'true'`, has a `concurrency` group per issue or PR (plan review's is repository-wide, so arc numbering cannot race), and a `timeout-minutes`.

Notes:

- **Workflow source.** `issues`, `schedule` and `workflow_dispatch` workflows run from the default branch (`dev`). `pull_request_target` runs the base branch's workflow (also `dev`) and checks out the base branch; the role fetches the PR head as content. `pull_request` (CI only) runs the PR's own merge commit, which is fine for CI because the jobs that run PR code hold no secrets; the PAT sits only in the clear and verdict jobs, which run no PR code (see CI).
- **Token choice.** Events made with a workflow's own `GITHUB_TOKEN` do not start other workflows. Every label an agent applies, and the `ci-green`/`changes-requested` labels CI's verdict job applies, go through the PAT, so the chain continues.
- **`claude-role`** runs `claude -p` with `--permission-mode acceptEdits`, an explicit `--allowedTools` list, `--strict-mcp-config` (no project MCP servers), the role README + role file as appended system prompt, and the run context as the user message. It fails the job on an empty token or an error result, and uploads the full transcript as an artifact.
- **Fork PRs** never run role jobs (same-repo head condition); CI's clear and verdict jobs apply no labels for them.

## Notifying Tristan

The pipeline's stop for Tristan, `needs-human`, tells him (the `look-review` stop was removed by decision #1391). Adding the label starts `notify.yml`, which POSTs to the API trigger of a Claude **scheduled task** ("Silent Water: pipeline needs Tristan"). The task has no schedule of its own; each call opens a fresh Claude session and a push notification to his phone.

- **What is sent:** the repository, the issue or PR number, whether it is an issue or a PR, and the label (`reason`). Nothing else. The workflow checks nothing out and carries no instructions, so it is safe on `pull_request_target`. It makes one attempt and never retries, because every successful call opens a session.
- **What the session does:** it reads the issue or PR itself from GitHub; it takes only the number and the reason from the payload, which arrives marked untrusted. It summarises the stop, the options and the agent's recommendation. Then it relays his answer. It relays whatever he decides, done with the label conventions in this document. Every comment it posts says it was relayed from Tristan. It changes no code and opens no PR.
- **Who else can answer:** anyone with the labels. Tristan can answer by hand on GitHub instead; the session is a convenience, not a step.
- **Until it is set up:** with either secret missing, `notify.yml` logs a skip and passes, and the stops still work as labels.

## Worker pool

There is no native "at most N runs" setting in Actions (`concurrency` groups hold one pending run and cancel the rest), so the pool is the dispatcher's claim step. `WORKER_CAP` is a repository variable, start at **2**. Raising it buys throughput and merge conflicts in equal measure; the `Touches:` overlap check and the organization agent's dependency chains are what make a higher cap safe.

## Guardrails

- `PIPELINE_PAUSED=true` (repository variable) stops every role job and the dispatcher at the `if:`. Running jobs finish; nothing new starts.
- Every job has a `timeout-minutes`; a stuck agent dies, it does not spin.
- Loop caps: 2 plan rejections, 3 review rounds, 3 consecutive CI failures. Each exits to `needs-human`, which assigns Tristan.
- Agents never create labels; the label set is fixed here.
- `needs-human` is terminal for automation. Tristan clears it by hand and re-applies the label that should fire next.
- Discovered work during an arc becomes a new issue, labeled `arc` and `blocked`, under the right milestone. It is never a TODO in code or scope creep in the current PR.
- Role prompts, workflows and this document change only through PRs into `dev`, like code. The review agent reads pipeline changes against the spec on `dev` and flags weakened guardrails; a PR touching pipeline files states its reason in the body.
- Jobs that hold the PAT (`dispatch.yml`, every role) run only code from `dev`: `pull_request_target`, never `pull_request`.

## Setup

Everything outside the files in this repository:

- **Secrets:** `CLAUDE_CODE_OAUTH_TOKEN` (output of `claude setup-token`; runs bill to that subscription) and `GH_MCP_PAT` (issues and pull requests read/write, user projects read/write, workflows; classic `repo` + `project` + `workflow` also works). For notifications: `HUMAN_NOTIFY_URL` and `HUMAN_NOTIFY_TOKEN`, the fire URL and bearer token of the scheduled task's API trigger (claude.ai/code/routines → the task → Trigger → API → Generate token; the token is shown once and scoped to that task).
- **Variables:** `WORKER_CAP` (2), `PIPELINE_PAUSED` (`false`), `PIPELINE_REVIEW_INTERVAL` (minutes between audits; default 360 when unset).
- **Labels:** the table above.
- **Scheduled task:** "Silent Water: pipeline needs Tristan", no schedule, a fresh session per fire, push notifications on. Its prompt is the liaison described under "Notifying Tristan". **`tsebens/silent_water` must be attached as one of the task's repositories** (claude.ai/code/routines → the task → edit): without it the session it opens has no GitHub access at all and can only report that it couldn't read the issue.
- **Branches:** `dev` default; branch protection on `dev` (PRs only, status check `verdict` required, **branches must be up to date**; exact settings and the verification command in [`branch_protection.md`](branch_protection.md)) and `main` (PRs from `dev`, merged by Tristan).

Portability to another repository: copy `.github/` and this document, create the labels, add the two secrets, set the variables, make the integration branch the default.

## Open items

- Identity: a GitHub App token per role (see Identity) when distinguishable history or real approvals are wanted. Notifications are covered by `notify.yml`.
- `plan-needed` label: unused; delete when convenient.
