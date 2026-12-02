#!/usr/bin/env bash
# Unit tests for review_base.sh on a throwaway repository. No network.
# Usage: .github/scripts/test_review_base.sh
set -uo pipefail
script="$(cd "$(dirname "$0")" && pwd)/review_base.sh"

fails=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1"; echo "      expected: $2"; echo "      actual:   $3"; fails=1; fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q -b dev .
git config user.name t; git config user.email t@example.com
commit() { # file content message
  printf '%s\n' "$2" >"$1"; git add "$1"; git commit -q -m "$3"
}
commit shared.txt base "base"
commit other.txt one "dev one"

# Head branched from the current dev: contains it.
git checkout -q -b up-to-date
commit a.txt a "a"
check "head contains base -> merge" merge "$("$script" up-to-date dev)"
check "head equals base -> merge"   merge "$("$script" dev dev)"

# Head branched before dev moved, no overlap.
git checkout -q -b stale-clean "$(git rev-list --max-parents=0 dev)"
commit b.txt b "b"
commit shared.txt shared-from-clean "clean change"
git checkout -q dev
commit unrelated.txt x "dev moves"
check "stale, clean trial merge -> update" update "$("$script" stale-clean dev)"

# Head branched before dev moved, same file changed on both sides.
git checkout -q -b stale-conflict "$(git rev-list --max-parents=0 dev)"
commit shared.txt from-head "head edits shared"
git checkout -q dev
commit shared.txt from-dev "dev edits shared"
check "stale, conflicting -> conflict" conflict "$("$script" stale-conflict dev)"

# Defaults: FETCH_HEAD and origin/dev.
git update-ref refs/remotes/origin/dev dev
git rev-parse stale-conflict >.git/FETCH_HEAD
check "defaults use FETCH_HEAD and origin/dev" conflict "$("$script")"

exit $fails
