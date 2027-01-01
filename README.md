<p align="center">
  <img src="assets/icon.png" alt="Cue app icon" width="112" />
</p>

<h1 align="center">Cue</h1>

<p align="center">
  A quiet macOS warm-up hub for typing, mental math, and offline rarity trivia.
</p>

<p align="center">
  <img src="assets/demo.gif" alt="Cue walkthrough: hub, 3-line typing, mental math caret, math result reveal, two-step typo confirm, 6-tier trivia ranked list, and history charts" width="800" />
</p>

---

Cue gives you a calm, focused routine when you return to your Mac after a long break: two 15-second typing rounds, 120 seconds of mental math, and seven original rarity trivia prompts — all native, offline, and in one minimalist window.

Opening Cue manually lands on the hub (**Warm-up**, **Play**, **History**). Returning after eight hours without keyboard or trackpad input opens the guided warm-up automatically once. You can skip any session, replay anytime, and explore your charts locally.

## Features

- **Hub and idle trigger:** Manual launches open the hub; returning after eight hours idle brings the guided warm-up forward once (works even if you leave your Mac awake overnight).
- **Typing (2 × 15s):** First keystroke starts the clock. Shows live WPM and accuracy across a stable 3-line sliding window that shifts up one full line at a time (no mid-line jumps at 150+ WPM). Each round result stays on screen until you click **Continue** or press Return.
- **Mental math (120s):** Press Return or click **Start math** to begin. Correct answers advance immediately. A movable blue underline caret (`←` / `→`, `Home` / `End`, `Backspace`, `Delete`) lets you fix or insert digits in place (`4_08` → `4608`) without revealing answer length. When time runs out, the result card reveals the final equation (`= answer`) and any partial digits you typed.
- **Offline tiered trivia (7 × 25s):** Required final warm-up round and playable standalone from **Play**. Draws seven distinct prompts from a 42-prompt local bank while avoiding recent repeats. Scores across **6 rarity tiers** (`Common` 10, `Too Clever` 15, `Solid` 30, `Rare` 60, `Deep Cut` 85, `Standout` 100 — max `700`), with exactly one `Standout` gem per prompt. Wrong guesses warn inline and keep the clock running (timing out is the only `0`). Fuzzy typo matches trigger a **two-step confirm** (`“clavicl” → “Clavicle” — submit again to confirm · or edit`), while exact answers and curated aliases accept immediately. Every prompt ends with a full ranked answer list (`100 → 10`) tagging your pick `YOU`, also expandable per round on the summary screen.
- **Local history and charts:** Saves every finished round immediately to `~/Library/Application Support/Cue/history.json`, including individual games and rounds finished before a skip. Counts a full warm-up only when all four rounds finish. Default charts show 30 days with filters for range (`7d`, `30d`, `90d`, `All time`) and origin (`All`, `Warm-ups`, `Individual`). Unreadable JSON files are backed up before resetting.

## Screenshots

| Guided Warm-up Hub | 3-line Typing |
| --- | --- |
| ![Cue hub showing the four warm-up rounds and 14-day activity strip](assets/hub.png) | ![Cue typing round with 3-line monospaced sliding window](assets/typing.png) |

| Mental Math Caret | Math Result Reveal |
| --- | --- |
| ![Cue mental math round with floating blue underline caret](assets/math.png) | ![Cue mental math result card revealing the final equation and partial input](assets/math-result.png) |

| Two-Step Typo Confirm | 6-Tier Trivia Ranked List |
| --- | --- |
| ![Cue trivia two-step typo confirmation prompt before accepting](assets/trivia-confirm.png) | ![Cue trivia accepted answer feedback showing tier badge and full ranked answer list](assets/trivia-feedback.png) |

| History & Charts *(representative sample data)* |
| --- |
| ![Cue history view showing range and origin filters, stat tiles, and Swift Charts](assets/history.png) |

> A 2K (`2040×1360`, `30 fps`) MP4 walkthrough is included at [`assets/demo.mp4`](assets/demo.mp4). Screenshots are rendered directly from the SwiftUI views at `4080×2720` via [`scripts/capture_assets.sh`](scripts/capture_assets.sh).

## Requirements

- macOS 13.0 or later on Apple Silicon (`arm64`)
- Apple Command Line Tools (`swiftc`, `codesign`, `ditto`) to build from source

## Build and install

```sh
./scripts/build.sh
```

This compiles the app and background idle monitor, embeds `Resources/AppIcon.icns`, applies a local ad-hoc signature, and writes `build/Cue.app` and `build/Cue.zip`.

Move `Cue.app` to `/Applications/` and open it. On first launch, Cue registers its bundled Login Item (`com.minhle.cue.monitor`). If macOS prompts for approval, enable **Cue** under **System Settings → General → Login Items & Extensions**.

> **Note:** Local builds are ad-hoc signed and unnotarized, so macOS Gatekeeper may ask you to open the app via Finder's **Open** action or allow it under **Privacy & Security** on first run.

## Privacy

- The idle monitor reads only macOS's aggregate elapsed time since last input. It never records keystrokes or typing content.
- All scores and trivia prompts live entirely on your Mac in `~/Library/Application Support/Cue/history.json`. No network requests, accounts, or analytics.
- If you previously ran **Brain Warmup**, Cue automatically copies `~/Library/Application Support/Brain Warmup/history.json` to `~/Library/Application Support/Cue/history.json` once on first launch.

## Tests and CI

Run the standalone Swift test suite (no `XCTest` dependency — covers idle evaluation, typing layout and sliding window, live WPM, math caret editing, trivia alias matching and repeat avoidance, skip-alert timer pause/resume, history persistence, corrupt backup, and legacy migration):

```sh
./scripts/test.sh
```

GitHub Actions (`.github/workflows/checks.yml`) runs both `./scripts/test.sh` and `./scripts/build.sh` on `macos-latest` for every push and pull request.

## Troubleshooting

- **Rebuilding over an installed ad-hoc copy:** Ad-hoc signatures generate a new CDHash on each build. If `launchctl print gui/$(id -u)/com.minhle.cue.monitor` reports `OS_REASON_CODESIGNING` or `EX_CONFIG` after replacing `/Applications/Cue.app`, reset the registration and reopen Cue:
  ```sh
  defaults delete com.minhle.cue registeredMonitorVersion 2>/dev/null || true
  launchctl bootout "gui/$(id -u)/com.minhle.cue.monitor" 2>/dev/null || true
  open -a "/Applications/Cue.app"
  ```
- **Stopping the background monitor:** Disable **Cue** under **System Settings → General → Login Items & Extensions**. Deleting `Cue.app` removes the bundled monitor.

## Limitations

- Real 8-hour idle triggers are covered by unit tests and shortened-threshold checks rather than waiting eight real hours per release.
- Trivia scoring uses six curated rarity tiers (`10`–`100` pts per prompt, max `700`) rather than live crowdsourced distributions.
- Currently targets Apple Silicon (`arm64-apple-macosx13.0`).

## License

MIT — see [LICENSE](LICENSE).
