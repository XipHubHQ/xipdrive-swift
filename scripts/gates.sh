#!/bin/sh
# The repository's gate, run before every push and by CI on each pull request: the SDK as
# openapi.json generates it, failing on any drift, then the build of the library, the quickstart and
# the specs. scripts/test.sh runs the specs. It takes openapi-generator, jq and Swift from the PATH.
set -eu
cd "$(dirname "$0")/.."
# The scan for keys before each push, .githooks/pre-push, is turned on in each clone that runs the gate.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then git config core.hooksPath .githooks || true; fi

sh scripts/generate.sh

# What the generator writes, by the list it wrote now and the one the commit holds, and
# ApiVersion.swift: a generated file that differs from the commit, is new to it or is gone from it
# fails the gate.
generated=$({
  cat .openapi-generator/FILES
  git show HEAD:./.openapi-generator/FILES 2>/dev/null || true
} | grep -E '^Sources/XipDriveSDK/([A-Za-z0-9_]+/)*[A-Za-z0-9_]+[.]swift$' | sort -u)
# $generated is split into its paths on purpose, one a line.
# shellcheck disable=SC2086
changed=$(git status --porcelain --untracked-files=all -- Sources/XipDriveSDK/ApiVersion.swift .openapi-generator $generated)
if [ -n "$changed" ]; then
  echo "The SDK differs from what openapi.json generates: run scripts/generate.sh and commit it." >&2
  echo "$changed" >&2
  # The difference itself, a new file's too, so that a run's log shows what the generator wrote.
  printf '%s\n' "$changed" | sed -n 's/^?? //p' | while IFS= read -r file; do
    git add -N -- "$file"
  done
  # shellcheck disable=SC2086
  git --no-pager diff -- Sources/XipDriveSDK/ApiVersion.swift .openapi-generator $generated >&2
  exit 1
fi

swift build --build-tests
echo "Gates: GREEN"
