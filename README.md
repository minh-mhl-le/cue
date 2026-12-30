# Brain Warmup

A personal macOS warm-up with two 15-second typing rounds and 120 seconds of mental math. The app shows results briefly and closes.

## Install

Unzip `Brain Warmup.zip`, move `Brain Warmup.app` to Applications, and open it. The first time it runs, macOS registers its background monitor. If macOS requests approval, enable Brain Warmup under System Settings > General > Login Items & Extensions.

The monitor opens the warm-up when input resumes after eight hours of inactivity. It remains active after the warm-up closes, and starts at login. It reads only the elapsed time since input. It does not collect keys or typing content.

Choose Skip this time and confirm to dismiss the current warm-up. Command-Q quits an unfinished session. You can reopen the app and start a new warm-up whenever you like. The monitor prompts you after each return from eight hours of inactivity.

To stop the monitor, disable Brain Warmup under Login Items & Extensions. Deleting the app removes the bundled monitor.

The app targets macOS 13 or later on Apple Silicon. The provided build is locally signed and has not been notarized. macOS may require opening it through Finder's Open action or allowing it in Privacy & Security.

## Build

Run `./scripts/build.sh` with Apple's command line tools installed. The app and ZIP appear in `build/`.

## Roadmap

Add on-device performance history and charts for typing WPM, typing accuracy, math performance by operation, and response times.
