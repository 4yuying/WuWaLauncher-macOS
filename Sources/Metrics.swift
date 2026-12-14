import Foundation
import IOKit

struct Meter {
  private var last: (UInt64, UInt64)?
  mutating func cpu() -> Int? {
    var load = host_cpu_load_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout.size(ofValue: load) / MemoryLayout<integer_t>.size)
    let capacity = Int(count)
    let ok = withUnsafeMutablePointer(to: &load) { p in
      p.withMemoryRebound(to: integer_t.self, capacity: capacity) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
      }
    }
    guard ok == KERN_SUCCESS else { return nil }
    let (u, s, i, n) = load.cpu_ticks
    let busy = UInt64(u) + UInt64(s) + UInt64(n)
    let total = busy + UInt64(i)
    defer { last = (busy, total) }
    guard let (b, t) = last, total > t, busy >= b else { return nil }
    return min(100, Int((100 * Double(busy - b) / Double(total - t)).rounded()))
  }

  // The driver may omit this property. Never report missing data as zero.
  func gpu() -> Int? {
    let device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    guard device != 0 else { return nil }
    defer { IOObjectRelease(device) }
    guard
      let d = IORegistryEntryCreateCFProperty(
        device, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        as? [String: Any],
      let n = d["Device Utilization %"] as? NSNumber, (0...100).contains(n.intValue)
    else { return nil }
    return n.intValue
  }
  func heat() -> String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "正常"
    case .fair: return "微熱"
    case .serious: return "偏熱"
    case .critical: return "過熱"
    @unknown default: return "未知"
    }
  }
}
