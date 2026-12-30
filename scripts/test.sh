#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

swiftc -O \
  "$project_dir/Sources/IdleEvaluation.swift" \
  "$project_dir/Sources/GameCore.swift" \
  "$project_dir/Sources/TriviaBank.swift" \
  "$project_dir/Sources/HistoryStore.swift" \
  "$project_dir/Sources/SessionEngine.swift" \
  "$project_dir/Tests/BrainWarmupTests.swift" \
  -o "$tmp_dir/BrainWarmupTests"

"$tmp_dir/BrainWarmupTests"
