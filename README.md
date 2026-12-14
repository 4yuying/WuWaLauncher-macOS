<img src="docs/icon.png" width="88" alt="WuWa Play Mode icon">

# WuWa Play Mode for macOS

[繁體中文](README.zh-TW.md)

When Wuthering Waves is in front and CPU demand stays high, this menu bar app temporarily lowers the scheduling priority of **one busy background renderer**. Switch away and its priority returns to normal. Quit the game and the tool exits too.

Your resolution, graphics settings, game files and power settings stay unchanged. If the GPU is already fully occupied, you may see little or no improvement.

## Build and run

Use an Apple silicon Mac with macOS 14.2 or later, Swift 6 and Xcode Command Line Tools. The game must be installed at `/Applications/WutheringWaves.app`. The menu is in Traditional Chinese.

```sh
git clone https://github.com/4yuying/WuWaLauncher-macOS.git
cd WuWaLauncher-macOS
app="$(./scripts/build.sh)" && open "$app"
```

1. Look for **鳴潮·待命** in the menu bar. Launch the game from your Dock or choose **開啟原版《鳴潮》**. You can also start the tool after opening the game.
2. **觀察** means monitoring. **調整中** means one renderer has lower priority. The menu shows the intervention count, system GPU usage and thermal state.
3. Choose **立即還原並退出** to stop early while keeping the game open. For future sessions, copy the built app from the path printed by `echo "$app"` into your Applications folder.

**Upgrading from the display launcher?** If you enabled its login agent, run `./scripts/autostart.sh disable` from the [old checkout](https://github.com/4yuying/WuWaLauncher-macOS/tree/8e5d9797e75745828bab4e721e5a040947964256) before updating. Quit the old launcher. The new build starts manually and does not remove existing login items.

## How it works

- [Policy.swift](Sources/Policy.swift) checks CPU time about once per second. On the four-performance-core test Mac, combined game and eligible renderer demand must reach four cores, with the same busiest renderer using at least 60% of one core for two consecutive intervals. This estimates contention. The tool does not assign work to specific cores.
- Only matching renderer children of Opera GX, Google Chrome and Bilibili qualify. [Audio.swift](Sources/Audio.swift) skips an entire app when audio input or output is detected. Missing audio status blocks changes. Muted video may still qualify. Discord and game processes are excluded.
- [Lease.swift](Sources/Lease.swift) rechecks the foreground game and process identity, then applies Darwin background scheduling. It restores priority on loss of focus, sleep, reduced load, audio activity or exit. A helper also restores on a broken connection or a missed heartbeat of about 3.3 seconds. Force-quitting both processes together can prevent cleanup.
- The utility needs no administrator access, network service or third-party packages. It reads activity flags without recording audio or screen content.

## Before and after

M5 MacBook Air, synthetic CPU workload. Each row compares four intervals per state using the median of their median foreground compute times. Lower times are better. The repeat reversed the test order.

| Busy background jobs | Jobs lowered | Before | After | Compute time change | Background throughput change |
|---|---|---:|---:|---:|---:|
| 1 | 1 | 6.14 ms | 6.67 ms | +8.6% | −70.3% |
| 4 | 1 | 9.03 ms | 6.40 ms | −29.1% | −16.0% |
| 4, repeat | 1 | 8.99 ms | 6.43 ms | −28.5% | −15.4% |
| 4 | 4 | 8.98 ms | 6.66 ms | −25.8% | −73.0% |

The light workload slowed down, so the app waits for sustained demand. Lowering one job kept more background work moving than lowering all four. **These are CPU timings. In-game FPS gains remain unverified.** The previous display launcher's combat results do not apply to this version.

[Benchmark sources and raw CSVs](Benchmarks/) · [Test harnesses](Tests/)

```sh
# Close the game before the optional idle launch check.
./scripts/test.sh "$app"
(cd Benchmarks && /usr/bin/python3 -B summarize.py)
```

Tests simulate foreground and audio changes and verify real scheduling changes on disposable test processes. This unofficial project is independent of Kuro Games.
