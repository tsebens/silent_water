# Branch protection on `dev`

Settings for Tristan to apply (repository settings → Branches → rule for `dev`, or a ruleset). The pipeline cannot set them: they need admin rights. The spec is [`process.md`](process.md), "Branches".

## Settings

1. **Require a pull request before merging.** Nothing lands on `dev` except by PR.
2. **Require status checks to pass before merging**, with the check **`verdict`** (the aggregate job of `ci.yml`) selected.
3. **Require branches to be up to date before merging** (strict). GitHub then refuses a merge whose head lacks the current `dev`. This is what serialises merges: after one PR lands, every other open PR is out of date, and the review agent brings it up to date (`review_base.sh` prints `update`) and waits for CI on the new head.

The review agent pushes to PR branches with `GH_MCP_PAT`, so do not enable "restrict who can push" for `arc/*` or add a rule that blocks that token. Do not enable "do not allow bypassing" in a way that stops the PAT's owner from merging.

## Verification

```bash
gh api repos/tsebens/silent_water/branches/dev/protection \
  --jq '{strict: .required_status_checks.strict, checks: [.required_status_checks.checks[].context], pr: .required_pull_request_reviews != null}'
```

Expected: `strict` is `true`, `checks` contains `verdict`. For a PR-required rule, `pr` is `true` (the review count may be 0). If the call returns 404 ("Branch not protected"), nothing is set yet; if the rule is a ruleset rather than classic protection, check `gh api repos/tsebens/silent_water/rulesets` for the same three settings.
