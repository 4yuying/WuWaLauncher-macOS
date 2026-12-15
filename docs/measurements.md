# Wuthering Waves on an M5 MacBook Air

[Back to WuWa Play Mode](../README.md) · [CPU scheduling benchmark](../README.md#before-and-after)

**No test here establishes a combat FPS gain from Play Mode.** The app can lower a background renderer's CPU priority. If you play with no eligible renderers, it leaves scheduling alone.

These observations come from one MacBook Air with a 10-core M5 GPU and 16 GB of memory, running macOS 26.7.3 and Wuthering Waves 3.8.0 on battery. The game used a 60 FPS limit and 2940 × 1846 full-screen output with the existing MetalFX settings. The output size does not tell us the internal render resolution.

## Combat

| Sample | VSync | Frame count | Measured seconds | Average FPS |
|---|---|---:|---:|---:|
| Fight 1, later section | On | 5,388 | 128.9661 | 41.78 |
| Fight 2 | Off | 1,686 | 49.4464 | 34.10 |

These fights differed in action, duration and screen capture activity. They cannot isolate the effect of VSync or Play Mode. Neither segment sustained 60 FPS.

## Stationary scene

Play Mode was off. The character stood still with VSync on. We kept the game in front and checked 21 graphics preferences across 79 samples. All matched the starting values. The Metal HUD ran throughout. A small external test label appeared at about 16–31 and 49–64 seconds to check composition overhead.

| Elapsed time | Frames | Measured seconds | Average FPS | Mean GPU activity | Mean active GPU clock |
|---|---:|---:|---:|---:|---:|
| 0–20 s | 1,125 | 19.1500 | 58.75 | 86.31% | 1,285.5 MHz |
| 20–40 s | 835 | 19.4333 | 42.97 | 86.97% | 1,199.5 MHz |
| 40–60 s | 589 | 19.6998 | 29.90 | 99.93% | 1,071.0 MHz |
| 60–80 s | 575 | 19.5000 | 29.49 | 99.88% | 996.4 MHz |
| Full run | 3,186 | 79.3163 | 40.17 | 93.27% | 1,138.1 MHz |

We divided changes in [Metal HUD](https://developer.apple.com/videos/play/tech-talks/110339/) frame numbers by elapsed sample time. Each row uses complete intervals inside its time window. The full run includes intervals crossing the 20-second boundaries, so its frame count exceeds the sum of the four rows. [macmon](https://github.com/vladkens/macmon) provided system GPU readings.

The GPU was active almost continuously in the last 40 seconds. Removing the label did not restore the starting frame rate in either interval. This run cannot tell us how much of the slowdown came from heat, changes in scene workload or other factors.

## Separate GPU checks

- In a four-minute [thermal-bench](https://github.com/nunseik/thermal-bench-macos/tree/681179b81da40cc04e1493f96690e8f360684ac8) GPU workload, mean throughput fell from 3,569 to 3,450 GFLOP/s between the first and last minutes (3.3%). This is a compute workload. Its percentage does not predict game FPS.
- A local renderer using [Apple's window and layer sample](https://github.com/apple/game-porting-toolkit/blob/4f42344c90be22112f46becc3fb9687f423f2f88/samples/StartingAGamePortWithMetal/01%20-%20AppLifecycle/macOS/GameApplication.m) ran at 60 FPS in all seven trials. We tested a single layer, a translucent overlay and a readable drawable. None of 2,933 measured presentation intervals exceeded 25 ms. The game uses its own rendering path.

## How to measure a possible gain

Repeat the same fight with similar starting temperatures, power, graphics, recording state and background activity. Alternate the order of runs with Play Mode on and off. Use the same FPS measurement method in both cases. Record whether Play Mode actually adjusted a renderer. Compare the same combat phase across repeats and report slow frames alongside averages.
