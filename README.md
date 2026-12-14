# WuWaLauncher for macOS

**English** · [繁體中文](README.zh-TW.md)

WuWaLauncher is a native macOS launcher for **Wuthering Waves**. Keep the game's original Dock icon, switch display modes for a session, and give Opera GX tabs a lower priority while you play. When you quit the game, the launcher restores your settings.

To keep your current resolution, start the launcher manually and choose **Current** (`目前`). The app uses Traditional Chinese. This guide pairs its labels with English translations.

[Install](#install) · [Choose a display mode](#choose-a-display-mode) · [How it works](#how-it-works) · [Restore settings](#restore-settings) · [Benchmark data](docs/benchmark.csv)

## Before / After

![Average combat FPS on battery at 2048 × 1280. Lowering Opera GX tab priority coincided with a change from 45.03 to 53.57 FPS. In a separate comparison, the game averaged 49.72 FPS with VSync on and 58.43 with it off.](docs/before-after.en.svg)

| Change | Before · Avg FPS | After · Avg FPS | Difference |
| --- | ---: | ---: | ---: |
| Opera GX tab priority · launcher setting | Normal · 45.03 | Lower · 53.57 | +8.54 FPS |
| VSync · in-game setting | On · 49.72 | Off · 58.43 | +8.71 FPS |

**The samples overlap, so the two FPS differences cannot be added.** The 25-second sample with lower tab priority came from the start of the VSync-on run. Starting temperatures and combat actions varied between the two Opera GX runs, so the effect of tab priority alone is uncertain.

All runs used Smooth mode. There was no baseline at the original resolution with the launcher disabled.

### Where did the frame rate drop?

Both runs against the level 100 Feilian Beringal started near 60 FPS. The gap widened during heavy visual effects and was largest in the final 13 seconds. **The player changed VSync in the game.** The launcher lowered Opera GX tab priority in both runs.

| Fight segment | VSync on · Avg FPS | VSync off · Avg FPS |
| --- | ---: | ---: |
| Opening · ~15 s | 59.41 | 59.54 |
| Heavy effects · ~5 s | 48.77 | 56.12 |
| Final stretch · ~13 s | 39.39 | 58.07 |
| **Full sample · ~34 s** | **49.72** | **58.43** |

### Test conditions and limits

- **Hardware and software.** A 13-inch M5 MacBook Air with a 10-core GPU, 16 GB of memory, and a built-in 60 Hz display ran on battery power. The tests used macOS 26.7.3, Wuthering Waves 3.8.0 (global client), and WuWaLauncher 1.2. Version 1.4 in this repository adds automatic activation.
- **Graphics.** The game ran full screen at 2048 × 1280 with a 60 FPS cap. Both VSync runs used a 1436 × 896 input for MetalFX spatial upscaling. Automatic quality adjustment was on. Shadow quality started at 3 in both runs and ended at 1 with VSync on and 3 with it off. Actual image quality may have varied.
- **Measurement.** Average FPS equals the change in Metal's frame counter divided by elapsed seconds. The VSync runs recorded 1,692 frames in 34.033 seconds and 1,975 frames in 33.800 seconds. The [CSV](docs/benchmark.csv) includes both totals and their component segments. Use one or the other to avoid double counting.
- **Limits.** Each setting was tested once. Gaps in the frame logs make 1% lows unreliable. These short runs cannot establish sustained 60 FPS or show whether charging causes frame drops.

## Install

You need an Apple silicon Mac, a Swift 6 compiler from Xcode or Command Line Tools, and the native global client at `/Applications/WutheringWaves.app`. The build targets macOS 14 or later. Testing so far covers only the M5 MacBook Air above.

```sh
xcrun swiftc --version
git clone https://github.com/4yuying/WuWaLauncher-macOS.git
cd WuWaLauncher-macOS
./scripts/build.sh --install
```

The script compiles the app locally, applies an ad hoc signature, and installs it at `~/Applications/鳴潮啟動器.app`. It needs no `sudo` and stops if the destination already exists. To build without installing, run `./scripts/build.sh`. The result stays in `.build/`. This repository provides source code only. There is no prebuilt or notarized installer.

### Use the original Dock icon

To apply the settings automatically when you open Wuthering Waves, run these commands from the project folder.

```sh
./scripts/autostart.sh enable
./scripts/autostart.sh status
```

The helper starts now and at each login. Logging in leaves the game closed. When you open the game, the helper checks its path and bundle ID, then attaches the launcher to that session. If the game is already running when you enable the helper, it attaches immediately.

Automatic mode prefers **Smooth** and keeps the current display mode if Smooth is unavailable. It enables the Opera GX adjustment and leaves the FPS display off. Click the game controller in the menu bar to check the active mode and tab priority. If the icon is missing, open `鳴潮啟動器.app` manually to attach it to the running game.

## Choose a display mode

Quit the game first. Open `鳴潮啟動器.app` in Finder, select a mode and any options, then click **Launch** (`啟動`) or **Cancel** (`取消`). A manual launch keeps your choices for that session even if automatic mode is enabled.

| Mode in the launcher | Retina desktop pixels | When to use it |
| --- | --- | --- |
| Current · 目前 | Unchanged | Keep your resolution and adjust only background activity. |
| Smooth · 流暢 | 2048 × 1332 | Match the benchmark setup. Full-screen game output was 2048 × 1280. |
| Combat · 戰鬥 | 1920 × 1200 | Reduce the number of output pixels further. |
| Sharp · 清晰 | 2560 × 1664 | Keep more detail. |

Changing modes affects the whole desktop. The game may use less vertical space. The launcher offers only supported 2× Retina modes at 60 Hz and skips the mode already in use. With external, multiple, or mirrored displays, it keeps the current settings (`沿用目前顯示設定`).

| Checkbox | Meaning | Default |
| --- | --- | --- |
| 遊戲在前景時降低 Opera GX 分頁優先權 | Lower Opera GX tab priority while the game is in the foreground | On |
| 顯示 FPS 並在本機記錄 Metal 效能 | Show FPS and log Metal performance locally | Off |

## How it works

- **Temporary display mode.** The [launcher](Sources/main.swift) uses Core Graphics with `.forAppOnly`. On the test Mac, Smooth mode changed game output from 2940 × 1846 to 2048 × 1280. That is 51.7% fewer output pixels. Fine details can look softer, and the pixel count alone cannot predict the FPS gain.
- **Background scheduling.** While the game is in front, a helper lowers the priority of eligible Opera GX tab renderers. It checks the user, executable path, parent process, and priority first. When you switch away or quit, it checks the start time and path again before restoring priority. Tabs stay open. Discord and the browser's main, network, and GPU processes are untouched. If video playback suffers, clear the first checkbox. The helper skips this step if Opera GX is absent.
- **Optional measurements.** The second checkbox enables the Metal HUD and local logging for that launch. The logs stay on your Mac. The benchmark CSV was prepared separately.
- **Automatic activation.** The [login helper](Sources/GameObserver.swift) listens for app events through `NSWorkspace` and uses process IDs to avoid duplicate launches. It never simulates gameplay input.

The launcher leaves game files, databases, the FPS cap, VSync, MetalFX, and graphics options unchanged. To compare VSync settings, switch VSync in the game and keep other settings fixed. Turn it back on if you notice screen tearing.

For a longer test, use the same power source and a similar starting temperature. Disable automatic quality adjustment. Repeat the same fight, alternate the settings between runs, and compare the opening with the period after the Mac warms up.

## Restore settings

- **Stop for this session.** Click the menu bar controller and choose **Disable for this session and restore settings** (`本次停用並還原設定`). The game stays open. Quitting the game normally also closes the launcher, and macOS restores the previous display mode.
- **Disable automatic activation.** Run `./scripts/autostart.sh disable` from the project folder. It unloads the login helper and moves `~/Library/LaunchAgents/local.wuwa.game-launch.plist` to a backup folder under `~/Library/Application Support/WuWaLauncher/`. Use the menu bar to stop an active session separately.
- **Uninstall or update.** Disable automatic activation, quit the game and launcher, then move the old app out of `~/Applications/`. To update, run the install command again and re-enable automatic activation if desired.
- **Recover after a forced quit.** If the priority helper was also forced to quit, save your work and restart Opera GX to reset tab priority. If the desktop did not recover, select the original mode in **System Settings → Displays**.

## Compatibility and privacy

WuWaLauncher is an independent, unofficial project with no affiliation with Kuro Games. It supports only the macOS global client with bundle ID `com.kurogame.wutheringwaves.global`. The game requires a separate installation and an internet connection. The launcher runs offline with no third-party packages. This repository contains no game assets or player data.
