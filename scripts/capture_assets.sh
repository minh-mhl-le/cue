#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
assets_dir="$project_dir/assets"
build_dir="$project_dir/build/capture"
mkdir -p "$build_dir" "$assets_dir"

swiftc -O -target arm64-apple-macosx13.0 \
  "$project_dir/Sources/GameCore.swift" \
  "$project_dir/Sources/TriviaBank.swift" \
  "$project_dir/Sources/HistoryStore.swift" \
  "$project_dir/Sources/SessionEngine.swift" \
  "$project_dir/Sources/Theme.swift" \
  "$project_dir/Sources/HistoryView.swift" \
  "$project_dir/Sources/WarmupView.swift" \
  "$project_dir/Sources/HubView.swift" \
  "$project_dir/scripts/capture_assets.swift" \
  -o "$build_dir/CaptureAssets"

"$build_dir/CaptureAssets" "$assets_dir"

# Build crisp 30fps walkthrough MP4 (2040x1360) with subtle crossfades across all 7 screens.
FFMPEG="${FFMPEG:-/opt/homebrew/bin/ffmpeg}"
GIFSKI="${GIFSKI:-/opt/homebrew/bin/gifski}"

"$FFMPEG" -y -hide_banner -loglevel error \
  -loop 1 -t 2.0 -framerate 30 -i "$assets_dir/hub.png" \
  -loop 1 -t 2.0 -framerate 30 -i "$assets_dir/typing.png" \
  -loop 1 -t 2.0 -framerate 30 -i "$assets_dir/math.png" \
  -loop 1 -t 2.0 -framerate 30 -i "$assets_dir/math-result.png" \
  -loop 1 -t 2.0 -framerate 30 -i "$assets_dir/trivia-confirm.png" \
  -loop 1 -t 2.2 -framerate 30 -i "$assets_dir/trivia-feedback.png" \
  -loop 1 -t 2.4 -framerate 30 -i "$assets_dir/history.png" \
  -filter_complex "\
    [0:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v0]; \
    [1:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v1]; \
    [2:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v2]; \
    [3:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v3]; \
    [4:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v4]; \
    [5:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v5]; \
    [6:v]scale=2040:1360:flags=lanczos,format=yuv420p,setsar=1[v6]; \
    [v0][v1]xfade=transition=fade:duration=0.35:offset=1.65[x1]; \
    [x1][v2]xfade=transition=fade:duration=0.35:offset=3.30[x2]; \
    [x2][v3]xfade=transition=fade:duration=0.35:offset=4.95[x3]; \
    [x3][v4]xfade=transition=fade:duration=0.35:offset=6.60[x4]; \
    [x4][v5]xfade=transition=fade:duration=0.35:offset=8.25[x5]; \
    [x5][v6]xfade=transition=fade:duration=0.35:offset=10.10,format=yuv420p[vout]" \
  -map "[vout]" -c:v libx264 -profile:v high -pix_fmt yuv420p -color_primaries bt709 -color_trc bt709 -colorspace bt709 -preset slow -crf 18 -movflags +faststart \
  "$assets_dir/demo.mp4"

# Build lean, sharp inline GIF for GitHub README (1280px wide, 15fps via gifski).
frames_dir="$build_dir/frames"
rm -rf "$frames_dir"
mkdir -p "$frames_dir"
"$FFMPEG" -y -hide_banner -loglevel error \
  -i "$assets_dir/demo.mp4" \
  -vf "fps=15,scale=1280:-1:flags=lanczos" \
  "$frames_dir/frame-%04d.png"

"$GIFSKI" --fps 15 --width 1280 --quality 90 --quiet \
  -o "$assets_dir/demo.gif" "$frames_dir"/frame-*.png

ls -lh "$assets_dir"/*.png "$assets_dir/demo.mp4" "$assets_dir/demo.gif"
