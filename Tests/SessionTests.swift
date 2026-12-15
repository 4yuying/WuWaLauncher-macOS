import AppKit
import Darwin
import Foundation

// Real menu, timer, controller, pipe and scheduler. Only the observed game,
// renderer metadata, audio and load are simulated. The sole writable target
// is a disposable copy of this very test binary in the same test process tree.
@MainActor final class Scenario {
  let parent: TaskID
  let target: TaskID
  var running = true
  var front = true
  var audio = false
  var frames = 0
  var firstScan: Double?
  var index = 0
  var since = ProcessInfo.processInfo.systemUptime
  var stamp: Double = 0
  var controller: Controller!
  init(parent: TaskID, target: TaskID) {
    self.parent = parent
    self.target = target
  }
  func capture(_ game: TaskID, _ current: Request?) -> Frame? {
    guard let actual = Sample.read(target.pid), actual.id == target else { return nil }
    let f = Family.allowed[0]
    let owner = TaskID(
      pid: parent.pid, parent: parent.parent, seconds: parent.seconds,
      micros: parent.micros, path: f.executable)
    let fake = TaskID(
      pid: target.pid, parent: target.parent, seconds: target.seconds,
      micros: target.micros,
      path: f.root
        + "Contents/Frameworks/Opera Framework.framework/Versions/1.0/Helpers/Opera Helper (Renderer).app/Contents/MacOS/Opera Helper (Renderer)"
    )
    frames += 1
    if frames == 1 {
      firstScan = ProcessInfo.processInfo.systemUptime
      return Frame(
        time: 0, game: Sample(id: game, priority: 31, ticks: 0), candidates: [],
        readProtection: { fatalError("empty scan read audio") })
    }
    if frames == 2 {
      let dt = ProcessInfo.processInfo.systemUptime - firstScan!
      precondition((4.5...7).contains(dt), "unexpected idle poll duration")
      print("Empty foreground scan interval", dt)
    }
    if index == 11 {
      return Frame(
        time: Double(frames), game: Sample(id: game, priority: 31, ticks: 0),
        candidates: [], readProtection: { [] })
    }
    let tick = UInt64((Double(frames) / Sample.secondsPerTick).rounded())
    return Frame(
      time: Double(frames), game: Sample(id: game, priority: 31, ticks: tick * 4),
      candidates: [(owner, Sample(id: fake, priority: actual.priority, ticks: tick))],
      readProtection: { [audio] in audio ? [f.id] : [] })
  }
  func create() -> Controller {
    let inputs = Inputs(
      running: { [self] in running ? parent : nil },
      inFront: { [self] _ in front },
      hasConflict: { false }, capture: capture)
    controller = Controller(inputs: inputs)
    return controller
  }
  func log(_ text: String) {
    let dt = Int((ProcessInfo.processInfo.systemUptime - stamp) * 1000)
    print(text, "elapsed ms", dt)
    fflush(stdout)
  }
  func advance(_ next: Int) {
    index = next
    stamp = ProcessInfo.processInfo.systemUptime
  }
  func event(_ name: Notification.Name) {
    controller.workspaceChanged(Notification(name: name))
  }
  @objc func tick() {
    let now = ProcessInfo.processInfo.systemUptime
    if now - since > 35 {
      log("FAIL timeout step \(index)")
      exit(9)
    }
    guard let child = Sample.read(target.pid), child.id == target else { exit(10) }
    let priority = child.priority
    switch index {
    case 0 where priority == 4:
      print("foreground: changed fixture only")
      front = false
      advance(1)
      event(NSWorkspace.didActivateApplicationNotification)
    case 1 where priority == 31:
      log("switch-out restored")
      advance(2)
    case 2 where now - stamp > 0.5:
      guard priority == 31 else { exit(12) }
      front = true
      advance(3)
      event(NSWorkspace.sessionDidBecomeActiveNotification)
    case 3 where priority == 4:
      log("return to foreground and fresh samples")
      audio = true
      advance(4)
    case 4 where priority == 31:
      log("audio starts, restored")
      advance(5)
    case 5 where now - stamp > 1.2:
      guard priority == 31 else { exit(13) }
      audio = false
      advance(6)
    case 6 where priority == 4:
      log("audio stops, eligible again")
      advance(7)
      event(NSWorkspace.screensDidSleepNotification)
    case 7 where priority == 31:
      log("screen sleep restored")
      advance(8)
    case 8 where now - stamp > 0.6:
      guard priority == 31 else { exit(14) }
      advance(9)
      event(NSWorkspace.screensDidWakeNotification)
    case 9 where priority == 4:
      log("wake and fresh samples")
      advance(11)
    case 11 where priority == 31:
      precondition(now - stamp < 2.7, "should restore before lease timeout")
      log("renderer missing, restored")
      advance(12)
    case 12 where priority == 4:
      log("fresh samples after renderer return")
      running = false
      advance(10)
      event(NSWorkspace.sessionDidBecomeActiveNotification)
    case 10: break
    default: break
    }
  }
}

@main struct SessionTests {
  static func worker() -> Int32 {
    let parent = getppid()
    guard Sample.path(parent) == Sample.path(getpid()) else { return 20 }
    setbuf(stdin, nil)
    guard let line = readLine(),
      let request = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)),
      request.family != nil, let real = Sample.read(request.renderer.pid)?.id,
      real.path == Sample.path(parent), real.parent == parent, request.game.pid == parent,
      real.seconds == request.renderer.seconds, real.micros == request.renderer.micros
    else { return 20 }
    return Rollback.hold(real, from: parent) { true }
  }

  @MainActor static func main() throws {
    signal(SIGPIPE, SIG_IGN)
    if CommandLine.arguments.dropFirst().first == "--private-lease" { exit(worker()) }
    if CommandLine.arguments.dropFirst().first == "--fixture" {
      _ = readLine()
      return
    }
    if CommandLine.arguments.dropFirst().first == "--controller" {
      let p = Process()
      let pipe = Pipe()
      p.executableURL = Bundle.main.executableURL
      p.standardInput = pipe
      p.arguments = ["--fixture"]
      try p.run()
      usleep(100_000)
      guard let child = Sample.read(p.processIdentifier), child.priority == 31,
        let parent = Sample.read(getpid())?.id, child.id.parent == parent.pid,
        child.id.path == parent.path
      else { exit(15) }
      let app = NSApplication.shared
      app.setActivationPolicy(.accessory)
      let scenario = Scenario(parent: parent, target: child.id)
      app.delegate = scenario.create()
      let tick = Timer(
        timeInterval: 0.01, target: scenario, selector: #selector(Scenario.tick),
        userInfo: nil, repeats: true)
      RunLoop.main.add(tick, forMode: .common)
      let token = NotificationCenter.default.addObserver(
        forName: NSApplication.willTerminateNotification,
        object: nil, queue: .main
      ) { _ in
        MainActor.assumeIsolated {
          guard scenario.index == 10, Sample.read(child.id.pid)?.priority == 31 else { exit(16) }
          scenario.log("game exit restored before app termination")
          try? pipe.fileHandleForWriting.close()
          p.waitUntilExit()
        }
      }
      withExtendedLifetime((scenario, token, pipe, p)) { app.run() }
      return
    }
    let normal = Menu.configuration(showHUD: false)
    let measure = Menu.configuration(showHUD: true)
    precondition(normal.activates && measure.activates)
    precondition(normal.arguments.isEmpty && measure.arguments.isEmpty)
    precondition(normal.environment.isEmpty && measure.environment == ["MTL_HUD_ENABLED": "1"])
    precondition(Menu.configuration(showHUD: false).environment.isEmpty)
    print("Default and one-time HUD configurations verified")
    let process = Process()
    process.executableURL = Bundle.main.executableURL
    process.arguments = ["--controller"]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { exit(process.terminationStatus) }
    print("Session integration passed")
  }
}
