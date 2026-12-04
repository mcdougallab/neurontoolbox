#!/usr/bin/env bash
# Assemble the toolbox folder that gets packaged: every tracked file except
# CI-only ones, plus each platform's bundle (its MEX file and nrn/<arch>/).
#
# Usage: ci/stage_toolbox.sh <stage dir> [bundle dir ...]
# Portable to the macOS and Windows (Git Bash) runners.
set -euo pipefail
stage=$1
shift
rm -rf "$stage"
mkdir -p "$stage"
git archive --format=tar HEAD | tar -x -C "$stage"
rm -rf "$stage/.github" "$stage/ci"
for bundle in "$@"; do
  cp -R "$bundle"/. "$stage"/
done
for source in "$stage"/nrn/*/SOURCE.txt; do
  if [[ -f $source ]]; then
    echo "Bundled NEURON for $(basename "$(dirname "$source")"): $(cat "$source")"
  fi
done
du -sh "$stage"
