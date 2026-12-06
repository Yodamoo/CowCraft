#!/usr/bin/env bash
# Publish a new CowCraft version:  tools/release.sh 1.2.0
# Sets the version in CowCraft/CowCraft.toc, commits and pushes to main.
# GitHub Actions sees the new version, tags v1.2.0, builds the zip and the updater
# and publishes the release.
# Add a "## 1.2.0" section to CHANGELOG.md first: it becomes the release notes.
set -euo pipefail
V="${1:?usage: tools/release.sh <version>, e.g. 1.2.0}"
cd "$(dirname "$0")/.."
grep -q "^## ${V}\$" CHANGELOG.md || { echo "Add a '## ${V}' section to CHANGELOG.md first."; exit 1; }
sed -i.bak -E "s/^## Version: .*/## Version: ${V}/" CowCraft/CowCraft.toc && rm -f CowCraft/CowCraft.toc.bak
sed -i.bak -E "s/^ns.VERSION = \"[^\"]*\"/ns.VERSION = \"${V}\"/" CowCraft/Version.lua && rm -f CowCraft/Version.lua.bak
git add -A
git commit -m "CowCraft ${V}"
git push origin HEAD
echo "Pushed v${V}. The release appears on GitHub in a minute or two."
