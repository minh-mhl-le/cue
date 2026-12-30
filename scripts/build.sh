#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="$project_dir/build"
app="$output_dir/Cue.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchAgents"
cp "$project_dir/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$project_dir/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cp "$project_dir/Resources/com.minhle.cue.monitor.plist" "$app/Contents/Library/LaunchAgents/"

swiftc -O -target arm64-apple-macosx13.0 \
  "$project_dir/Sources/IdleEvaluation.swift" \
  "$project_dir/Sources/GameCore.swift" \
  "$project_dir/Sources/IdleMonitor.swift" \
  -o "$app/Contents/MacOS/IdleMonitor"

swiftc -O -target arm64-apple-macosx13.0 \
  "$project_dir/Sources/GameCore.swift" \
  "$project_dir/Sources/TriviaBank.swift" \
  "$project_dir/Sources/HistoryStore.swift" \
  "$project_dir/Sources/SessionEngine.swift" \
  "$project_dir/Sources/Theme.swift" \
  "$project_dir/Sources/HistoryView.swift" \
  "$project_dir/Sources/WarmupView.swift" \
  "$project_dir/Sources/HubView.swift" \
  "$project_dir/Sources/AppMain.swift" \
  -o "$app/Contents/MacOS/Cue"

codesign --force --sign - "$app/Contents/MacOS/IdleMonitor"
codesign --force --sign - "$app"
rm -f "$output_dir/Cue.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$output_dir/Cue.zip"
printf 'Built %s\n' "$output_dir/Cue.zip"
