#!/usr/bin/env bash
# Publish already-prepared, committed and reviewed main; never stage dirty files.
set -euo pipefail
V="${1:?usage: tools/release.sh <already-prepared-version>}"
cd "$(dirname "$0")/.."
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Invalid version"; exit 1; }
test -z "$(git status --porcelain)" || { echo "Commit/review intended changes first; dirty files will not be staged."; exit 1; }
test "$(git branch --show-current)" = main || { echo "This helper only publishes verified main."; exit 1; }
case "$(git remote get-url origin)" in https://github.com/Yodamoo/CowCraft|https://github.com/Yodamoo/CowCraft.git|git@github.com:Yodamoo/CowCraft.git|ssh://git@github.com/Yodamoo/CowCraft.git) ;; *) echo "Unexpected origin"; exit 1;; esac
git fetch origin main
git merge-base --is-ancestor origin/main HEAD || { echo "main diverged; reconcile first."; exit 1; }
python tools/package.py
python tools/gen/legacy.py --check
python tools/test/run.py
python tools/test/check_mutations.py
(cd updater && go test ./...)
PREPARED=$(awk '$1=="##" && $2=="Version:" {gsub("\r","",$3);print $3;exit}' CowCraft/CowCraft.toc)
test "$PREPARED" = "$V" || { echo "Prepared version differs"; exit 1; }
test -z "$(git status --porcelain)" || { echo "Checks changed the tree; review first."; exit 1; }
git push origin HEAD:refs/heads/main
echo "Pushed reviewed main. Monitor hosted checks, verify release assets and installation before reporting completion."
