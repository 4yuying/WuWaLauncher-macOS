import AppKit
import Darwin
import Foundation

struct TaskID: Hashable, Codable {
  let pid: pid_t
  let parent: pid_t
  let seconds: UInt64
  let micros: UInt64
  let path: String

  // The kernel can reparent a process when its browser quits. The executable,
  // uid (checked when reading) and birth timestamp must still match on cleanup.
  func sameProcess(as other: TaskID) -> Bool {
    pid == other.pid && seconds == other.seconds && micros == other.micros && path == other.path
  }
}

struct Sample {
  let id: TaskID
  let priority: Int32
  let ticks: UInt64

  static func path(_ pid: pid_t) -> String? {
    guard pid > 1 else { return nil }
    var buf = [CChar](repeating: 0, count: 4096)
    let n = proc_pidpath(pid, &buf, UInt32(buf.count))
    guard n > 0 else { return nil }
    return String(decoding: buf.prefix(Int(n)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }

  static func read(_ pid: pid_t) -> Sample? {
    guard pid > 1 else { return nil }
    var info = proc_taskallinfo()
    let size = Int32(MemoryLayout.size(ofValue: info))
    guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size,
      info.pbsd.pbi_uid == getuid(), info.pbsd.pbi_pid == UInt32(pid),
      let exe = path(pid)
    else { return nil }
    let task = TaskID(
      pid: pid, parent: pid_t(info.pbsd.pbi_ppid),
      seconds: info.pbsd.pbi_start_tvsec, micros: info.pbsd.pbi_start_tvusec, path: exe)
    return Sample(
      id: task, priority: info.ptinfo.pti_priority,
      ticks: info.ptinfo.pti_total_user + info.ptinfo.pti_total_system)
  }

  static func children(of pid: pid_t) -> [Sample] {
    guard pid > 1 else { return [] }
    var ids = [pid_t](repeating: 0, count: 512)
    let n = proc_listchildpids(pid, &ids, Int32(ids.count * MemoryLayout<pid_t>.stride))
    guard n > 0 else { return [] }
    return ids.prefix(Int(n)).compactMap(read).filter { $0.id.parent == pid }
  }

  static let secondsPerTick: Double = {
    var t = mach_timebase_info_data_t()
    guard mach_timebase_info(&t) == KERN_SUCCESS, t.denom != 0 else { return 0 }
    return Double(t.numer) / Double(t.denom) / 1e9
  }()
  static let performanceCores: Int? = {
    var value: Int32 = 0
    var n = MemoryLayout<Int32>.size
    guard sysctlbyname("hw.perflevel0.physicalcpu", &value, &n, nil, 0) == 0,
      value > 0
    else { return nil }
    return Int(value)
  }()
}

struct Family: Equatable {
  let id: String
  let name: String
  let binary: String
  let framework: String?
  var root: String { "/Applications/" + name + ".app/" }
  var executable: String { root + "Contents/MacOS/" + binary }

  static let allowed = [
    Family(id: "com.operasoftware.OperaGX", name: "Opera GX", binary: "Opera", framework: "Opera"),
    Family(
      id: "com.google.Chrome", name: "Google Chrome", binary: "Google Chrome",
      framework: "Google Chrome"),
    Family(id: "com.bilibili.bilibiliPC", name: "哔哩哔哩", binary: "哔哩哔哩", framework: nil),
  ]

  func matches(child: TaskID, owner: TaskID) -> Bool {
    guard owner.path == executable, child.parent == owner.pid, child.pid != owner.pid else {
      return false
    }
    let helper = binary + " Helper (Renderer)"
    let suffix = helper + ".app/Contents/MacOS/" + helper
    let base = root + "Contents/Frameworks/"
    guard let framework else { return child.path == base + suffix }
    let prefix = base + framework + " Framework.framework/Versions/"
    let tail = "/Helpers/" + suffix
    guard child.path.hasPrefix(prefix), child.path.hasSuffix(tail),
      child.path.count > prefix.count + tail.count
    else { return false }
    let version = child.path.dropFirst(prefix.count).dropLast(tail.count)
    return version.first?.isNumber == true && version.allSatisfy { $0.isNumber || $0 == "." }
  }

  @MainActor
  func owners() -> [TaskID] {
    NSRunningApplication.runningApplications(withBundleIdentifier: id).compactMap { app in
      guard !app.isTerminated, !app.isActive,
        let task = Sample.read(app.processIdentifier), task.id.path == executable
      else { return nil }
      return task.id
    }
  }
}

enum Game {
  static let bundleID = "com.kurogame.wutheringwaves.global"
  static let root = "/Applications/WutheringWaves.app"
  static let executable = root + "/Contents/MacOS/Client-Mac-Shipping"

  @MainActor static func running() -> TaskID? {
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
      if !app.isTerminated, let task = Sample.read(app.processIdentifier),
        task.id.path == executable
      {
        return task.id
      }
    }
    return nil
  }

  @MainActor static func inFront(_ id: TaskID) -> Bool {
    guard let app = NSWorkspace.shared.frontmostApplication, app.isActive, !app.isTerminated,
      app.bundleIdentifier == bundleID, app.processIdentifier == id.pid, id.path == executable,
      Sample.read(id.pid)?.id == id
    else { return false }
    return true
  }
  @MainActor static func oldLauncherOpen() -> Bool {
    ["local.wuwa.TemporaryDisplayLauncher", "local.wuwa.game-launch"].contains {
      NSRunningApplication.runningApplications(withBundleIdentifier: $0).contains {
        !$0.isTerminated
      }
    }
  }
}

struct Request: Equatable, Codable {
  let game: TaskID
  let owner: TaskID
  let renderer: TaskID
  var family: Family? { Family.allowed.first { $0.matches(child: renderer, owner: owner) } }
}
