# Brain Warmup

A personal macOS hub for guided warm-ups, individual games, and local progress history.

## What’s inside

- **Hub (`Warm-up`, `Play`, `History`):** Opening the app manually lands on the hub. Returning after eight hours of inactivity opens the guided warm-up directly and brings the window forward once.
- **Typing (2 × 15s):** First keystroke starts the clock. Live WPM and accuracy appear during typing, and each round result stays on screen until you click **Continue** or press Return.
- **Mental math (120s):** Press Return (or click **Start math**) to begin. Correct answers advance immediately while Backspace fixes mistypes. Tracks response time per operation (`+`, `−`, `×`, `÷`).
- **Trivia (7 × 25s, offline):** Required final warm-up round and playable standalone from **Play**. Draws seven distinct original prompts from the local bank, avoids recent repeats, accepts spelling variants via aliases, and scores with fixed rarity values (1–100).
- **History and charts:** Saves every finished round on your Mac (`~/Library/Application Support/Brain Warmup/history.json`), including individual games and rounds completed before a skip. Counts a full warm-up only when all four rounds finish. Charts default to 30 days with filters for warm-ups and individual play.

## Install

Unzip `build/Brain Warmup.zip`, move `Brain Warmup.app` to Applications, and open it. The first run registers the background idle monitor. If macOS requests approval, enable Brain Warmup under System Settings > General > Login Items & Extensions.

The monitor reads only elapsed time since input and never collects keys or typing content.

On the results screen, **Back to Hub** keeps the app open and **Close** quits it. Confirming **Skip this time** returns to the Hub when opened manually or closes the app when triggered automatically after idle.

## Test and build

Run the full test suite (timers, scoring, aliases, prompt randomization, round transitions, replay, skip semantics, and history persistence):

```sh
./scripts/test.sh
```

Build the locally signed Apple Silicon app bundle and ZIP (`build/Brain Warmup.zip`):

```sh
./scripts/build.sh
```

GitHub Actions (`.github/workflows/checks.yml`) runs both `./scripts/test.sh` and `./scripts/build.sh` on `macos-latest` for every push and pull request.
