import AppKit
import Darwin
import Foundation

// This binary is never copied into the app. Its fixture and supervisors are
// copies of THIS test binary, verified by both birth time and executable path.
@main struct LeaseTests {
  static var now: Double { ProcessInfo.processInfo.systemUptime }
  @MainActor static func wait(_ predicate: () -> Bool, limit: Double = 3.0) -> Bool {
    let deadline = now + limit
    repeat {
      if predicate() { return true }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
    } while now < deadline
    return predicate()
  }
  static func check(_ condition: Bool, _ message: String) {
    guard condition else {
      print("FAIL:", message)
      fflush(stdout)
      exit(1)
    }
  }

  @MainActor static func worker() -> Int32 {
    let pid = getppid()
    guard let parent = Sample.read(pid)?.id, parent.path == Sample.path(getpid()) else { return 20 }
    setbuf(stdin, nil)
    guard let line = readLine(), let data = line.data(using: .utf8),
      let r = try? JSONDecoder().decode(Request.self, from: data)
    else { return 20 }
    return Rollback.hold(r.renderer, from: pid, timeout: 800) {
      r.renderer.path == parent.path && r.owner == parent
        && (r.renderer.parent == parent.pid || r.renderer.parent == parent.parent)
    }
  }

  @MainActor static func crashParent() {
    guard let parent = Sample.read(getpid())?.id,
      let pid = Int32(CommandLine.arguments[2]),
      let target = Sample.read(pid)?.id, target.path == parent.path, target.parent == getppid()
    else { exit(31) }
    let loan = Lease(Request(game: parent, owner: parent, renderer: target))
    do { try loan.start { _, _ in } } catch { exit(32) }
    check(
      wait {
        loan.checkReply()
        return loan.active
      }, "orphan lease starts")
    // Abrupt exit without a stop command, no destructors or defers.
    usleep(100_000)
    _exit(0)
  }

  @MainActor static func main() throws {
    signal(SIGPIPE, SIG_IGN)
    switch CommandLine.arguments.dropFirst().first {
    case "--fixture":
      _ = readLine()
      return
    case "--private-lease":
      exit(worker())
    case "--parent":
      crashParent()
      return
    default: break
    }
    guard let url = Bundle.main.executableURL, let parent = Sample.read(getpid())?.id else {
      exit(10)
    }
    let fixture = Process()
    let keep = Pipe()
    fixture.executableURL = url
    fixture.arguments = ["--fixture"]
    fixture.standardInput = keep
    try fixture.run()
    defer {
      try? keep.fileHandleForWriting.close()
      fixture.waitUntilExit()
    }
    let pid = fixture.processIdentifier
    check(wait { Sample.read(pid)?.id.path == parent.path }, "fixture available")
    guard let task = Sample.read(pid)?.id, task.parent == parent.pid else { exit(11) }
    func priority() -> Int32 { Sample.read(pid)?.priority ?? -1 }
    check(priority() == 31, "fixture begins at priority 31, observed \(priority())")
    let r = Request(game: parent, owner: parent, renderer: task)
    func cycle(_ mode: String) throws {
      let loan = Lease(r)
      var done = false
      var restored = false
      try loan.start { _, success in
        done = true
        restored = success
      }
      if mode == "early" {
        loan.stop()
      } else if mode != "existing" {
        check(
          wait {
            loan.checkReply()
            return loan.active || done
          }, "ready timeout \(mode)")
        check(
          loan.active && priority() == 4, "\(mode) lowered priority to 4, observed \(priority())")
      }
      if mode == "normal" {
        for _ in 0..<4 {
          RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.27))
          loan.renew()
          check(priority() == 4, "heartbeat must sustain change")
        }
        let wrong = TaskID(
          pid: task.pid, parent: task.parent, seconds: task.seconds,
          micros: task.micros + 1, path: task.path)
        check(Rollback.restore(wrong) && priority() == 4, "skip reuse")
      }
      let start = now
      if mode == "normal" { loan.stop() }
      if mode == "helper-exit" {
        let workers = Sample.children(of: getpid()).filter {
          $0.id.path == parent.path && $0.id != task
        }
        check(workers.count == 1, "only own helper")
        guard let helper = workers.first, Sample.read(helper.id.pid)?.id == helper.id else {
          exit(21)
        }
        // Test-only termination of our own private fixture agent.
        check(Darwin.kill(helper.id.pid, SIGKILL) == 0, "test helper exit")
      }
      check(wait { done }, "\(mode) completion timeout")
      let ms = Int(((now - start) * 1000).rounded())
      check(restored, "\(mode) verified cleanup")
      if mode == "existing" {
        check(priority() == 4 && !loan.active, "do not touch pre-existing state")
        print("existing priority 4 unchanged")
      } else {
        check(priority() == 31, "expected restored priority 31, observed \(priority())")
        print("\(mode) priority 31 verified after \(ms) ms")
      }
    }
    try cycle("normal")
    try cycle("early")
    try cycle("timeout")
    try cycle("helper-exit")
    check(
      setpriority(PRIO_DARWIN_PROCESS, UInt32(task.pid), PRIO_DARWIN_BG) == 0,
      "existing state fixture")
    try cycle("existing")
    check(Rollback.restore(task), "reset fixture")
    let crash = Process()
    crash.executableURL = url
    crash.arguments = ["--parent", String(pid)]
    try crash.run()
    check(wait { priority() == 4 }, "crash fixture active")
    crash.waitUntilExit()
    check(crash.terminationStatus == 0, "parent reached deliberate exit")
    let start = now
    check(wait { priority() == 31 }, "rollback on abrupt parent exit")
    print(
      "parent-exit priority 31 verified within \(Int((now - start)*1000)+1) ms of observing parent exit"
    )
    check(Sample.read(pid)?.id == task, "same target survived")
    print("All lease tests passed")
  }
}
