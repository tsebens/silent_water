#!/usr/bin/env bash
# Decides what the review agent does about a PR head's base. Prints exactly one word:
#   merge     the head already contains the base (origin/dev): the PR may be merged
#   update    the head lacks the base and a trial merge is clean: merge the base into the branch and push
#   conflict  the head lacks the base and a trial merge conflicts: request changes
# Usage: review_base.sh [head-rev] [base-rev]     (defaults: FETCH_HEAD, origin/dev; run inside the repository)
# Spec: docs/process.md, "Branches".
set -uo pipefail
head=${1:-FETCH_HEAD}
base=${2:-origin/dev}

if git merge-base --is-ancestor "$base" "$head"; then
  echo merge
elif git merge-tree --write-tree "$base" "$head" >/dev/null 2>&1; then
  echo update
else
  echo conflict
fi
