import AppKit
import Foundation

// No lease object or write operation. Use this process as the measured workload.
@main struct Overhead {
  @MainActor static func main() {
    guard let task = Sample.read(getpid())?.id, Game.running() == nil else { exit(2) }
    let meter = Meter()
    var policy = Policy()
    var available = 0
    var peak = 0
    var times = [Double]()
    var cpu: UInt64 = 0
    var wall: Double = 0
    for i in 0...7 {
      let tick = ProcessInfo.processInfo.systemUptime
      if i == 1 {
        cpu = Sample.read(getpid())!.ticks
        wall = tick
      }
      autoreleasepool {
        if let frame = Frame.capture(task, current: nil) {
          available += 1
          peak = max(peak, frame.candidates.count)
          _ = policy.evaluate(frame, current: nil)
        }
        if i % 5 == 0 {
          _ = meter.gpu()
          _ = meter.heat()
        }
        _ = Game.oldLauncherOpen()
      }
      let dt = ProcessInfo.processInfo.systemUptime - tick
      if i > 0 { times.append(dt * 1e3) }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: max(0, 1 - dt)))
    }
    guard let last = Sample.read(getpid())?.ticks else { exit(3) }
    let cost = Double(last - cpu) * Sample.secondsPerTick
    let elapsed = ProcessInfo.processInfo.systemUptime - wall
    print("Read-only scans:", available, "of 8 available. Max eligible before audio", peak)
    print(
      String(
        format: "Capture p50 %.3f ms. Sampler CPU %.3f ms in %.3fs, %.3f%% of one core.",
        times.sorted()[times.count / 2], cost * 1000, elapsed, cost * 100 / elapsed))
  }
}
