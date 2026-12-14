import AppKit
import Darwin
import Foundation

// A private, short-lived helper owns the scheduling change. It never accepts a
// command to change an arbitrary PID. Its parent must be another copy of this
// binary, and it repeats the game, process, path, priority and audio checks.
enum Rollback {
  static let declined: Int32 = 20
  static let needsRetry: Int32 = 21

  static func restore(_ task: TaskID) -> Bool {
    for attempt in 0..<6 {
      if attempt > 0 { usleep(35_000) }
      guard let now = Sample.read(task.pid) else {
        if Darwin.kill(task.pid, 0) == -1 && errno == ESRCH { return true }
        continue
      }
      guard now.id.sameProcess(as: task) else { return true }
      if now.priority == 31 { return true }
      guard setpriority(PRIO_DARWIN_PROCESS, UInt32(task.pid), 0) == 0 else { continue }
      if let after = Sample.read(task.pid),
        !after.id.sameProcess(as: task) || after.priority == 31
      {
        return true
      }
    }
    return false
  }

  static func ready(_ fd: Int32, timeout: Int32) -> Int32 {
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    return Darwin.poll(&p, 1, timeout)
  }

  static func hold(
    _ task: TaskID, from parent: pid_t, timeout: Int32 = 3300,
    authorized: () -> Bool
  ) -> Int32 {
    signal(SIGPIPE, SIG_IGN)
    guard authorized(), parent > 1, getppid() == parent,
      ready(STDIN_FILENO, timeout: 0) == 0,
      let before = Sample.read(task.pid), before.id == task, before.priority == 31,
      setpriority(PRIO_DARWIN_PROCESS, UInt32(task.pid), PRIO_DARWIN_BG) == 0
    else { return declined }

    var ack: UInt8 = 1
    if let changed = Sample.read(task.pid), changed.id == task, changed.priority == 4,
      Darwin.write(STDOUT_FILENO, &ack, 1) == 1
    {
      var byte: UInt8 = 0
      // EOF, no timely heartbeat, or a malformed renewal releases the task.
      while getppid() == parent && ready(STDIN_FILENO, timeout: timeout) > 0 {
        if Darwin.read(STDIN_FILENO, &byte, 1) != 1 || byte != 1 { break }
      }
    }
    return restore(task) ? 0 : needsRetry
  }

  @MainActor static func worker() -> Int32 {
    let parent = getppid()
    guard parent > 1, let ownPath = Sample.path(getpid()), Sample.path(parent) == ownPath,
      ready(STDIN_FILENO, timeout: 2500) > 0
    else { return declined }
    setbuf(stdin, nil)
    guard let line = readLine(), line.utf8.count <= 8192,
      let request = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)),
      let family = request.family
    else { return declined }
    return hold(request.renderer, from: parent) {
      guard let audio = Audio.protectedApps(), !audio.contains(family.id),
        family.owners().contains(request.owner), !Game.oldLauncherOpen(),
        Game.inFront(request.game)
      else { return false }
      return true
    }
  }
}

@MainActor final class Lease {
  let request: Request
  private let process = Process()
  private let commands = Pipe()
  private let replies = Pipe()
  private(set) var stopping = false
  private(set) var active = false
  private var replied = false
  private var finished: ((Lease, Bool) -> Void)?

  init(_ request: Request) {
    self.request = request
  }

  func start(onFinish: @escaping (Lease, Bool) -> Void) throws {
    var data = try JSONEncoder().encode(request)
    data.append(10)
    process.executableURL = Bundle.main.executableURL
    process.arguments = ["--private-lease"]
    process.standardInput = commands
    process.standardOutput = replies
    process.terminationHandler = { [weak self] _ in
      DispatchQueue.main.async { self?.complete() }
    }
    try process.run()
    finished = onFinish
    do {
      try commands.fileHandleForWriting.write(contentsOf: data)
    } catch {
      stop()
    }
  }

  func checkReply() {
    guard !replied else { return }
    let fd = replies.fileHandleForReading.fileDescriptor
    guard Rollback.ready(fd, timeout: 0) > 0 else { return }
    var value: UInt8 = 0
    active = Darwin.read(fd, &value, 1) == 1 && value == 1
    replied = true
  }

  func renew() {
    guard !stopping else { return }
    checkReply()
    guard active else {
      stop()
      return
    }
    var b: UInt8 = 1
    if Darwin.write(commands.fileHandleForWriting.fileDescriptor, &b, 1) != 1 { stop() }
  }

  func stop() {
    guard !stopping else { return }
    stopping = true
    try? commands.fileHandleForWriting.close()
  }

  private func complete() {
    checkReply()
    stop()
    let normal = process.terminationReason == .exit
    let confirmed = normal && process.terminationStatus == 0
    let mayNeedRestore = active || (normal && process.terminationStatus == Rollback.needsRetry)
    // If the helper itself died, the parent is the secondary recovery path.
    let safe = confirmed || !mayNeedRestore || Rollback.restore(request.renderer)
    finished?(self, safe)
    finished = nil
  }
}
