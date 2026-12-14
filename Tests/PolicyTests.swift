import Darwin
import Foundation

@main struct PolicyTests {
  static func id(_ pid: Int32, _ parent: Int32, _ path: String, _ start: UInt64 = 100) -> TaskID {
    TaskID(pid: pid, parent: parent, seconds: start, micros: 123, path: path)
  }
  static func main() {
    var checks = 0
    func expect(_ pass: Bool, _ message: String) {
      guard pass else { fatalError("FAILED: " + message) }
      checks += 1
    }
    let game = id(50, 1, Game.executable)
    let opera = Family.allowed[0]
    let browser = id(70, 1, opera.executable)
    let helper =
      opera.root
      + "Contents/Frameworks/Opera Framework.framework/Versions/141.0.1/Helpers/Opera Helper (Renderer).app/Contents/MacOS/Opera Helper (Renderer)"
    let first = id(71, 70, helper)
    let second = id(72, 70, helper)
    let picked = Request(game: game, owner: browser, renderer: first)
    expect(picked.family == opera, "expected Opera renderer")
    expect(!opera.matches(child: id(71, 123, helper), owner: browser), "wrong owner")
    expect(!opera.matches(child: id(71, 70, helper + ".other"), owner: browser), "wrong path")
    expect(
      !opera.matches(
        child: id(71, 70, helper.replacingOccurrences(of: "(Renderer)", with: "(GPU)")),
        owner: browser), "GPU")
    expect(
      !opera.matches(
        child: id(71, 70, helper.replacingOccurrences(of: "141.0.1", with: "141.0.1/../other")),
        owner: browser), "relative path")
    expect(!Family.allowed.contains(where: { $0.id == "com.hnc.Discord" }), "Discord excluded")
    expect(!first.sameProcess(as: id(71, 70, helper, 101)), "reused PID")
    expect(
      first.sameProcess(as: id(71, 1, helper)), "reparented process keeps its original identity")
    for f in Family.allowed.dropFirst() {
      let holder = id(99, 1, f.executable)
      let middle = f.framework.map { $0 + " Framework.framework/Versions/123.4/Helpers/" } ?? ""
      let exe = f.binary + " Helper (Renderer)"
      let path = f.root + "Contents/Frameworks/" + middle + exe + ".app/Contents/MacOS/" + exe
      expect(f.matches(child: id(100, 99, path), owner: holder), "valid " + f.name)
    }
    var mode = Session()
    func phase(
      _ task: TaskID?, _ focused: Bool, _ suspended: Bool = false, _ conflict: Bool = false
    ) -> Phase {
      mode.phase(game: task, focused: focused, suspended: suspended, conflict: conflict)
    }
    expect(phase(nil, false) == .waiting, "does not launch anything")
    expect(phase(game, false) == .background, "started in background")
    expect(phase(game, true) == .foreground, "entered game")
    expect(phase(game, true, true) == .background, "sleep or session switch")
    expect(phase(game, true, false, true) == .blocked, "old launcher")
    expect(phase(game, false) == .background, "switch out")
    expect(phase(game, true) == .foreground, "return")
    expect(phase(nil, false) == .ended, "auto-stop on exit")
    expect(phase(id(50, 1, Game.executable, 102), true) == .ended, "new session")

    func sample(_ id: TaskID, _ seconds: Double, _ priority: Int32 = 31) -> Sample {
      Sample(id: id, priority: priority, ticks: UInt64((seconds / Sample.secondsPerTick).rounded()))
    }
    func frame(
      _ time: Double, _ cpu: Double = 3.4, _ renderer: Double = 0.98,
      _ other: Double = 0.55, _ pri: Int32 = 31,
      _ protected: Set<String>? = [], _ task: TaskID? = nil
    ) -> Frame {
      Frame(
        time: time, game: sample(game, cpu * time),
        candidates: [
          (browser, sample(task ?? first, renderer * time, pri)),
          (browser, sample(second, other * time)),
        ], readProtection: { protected })
    }
    func run(_ frame: Frame, _ current: Request? = nil) -> Request? {
      policy.evaluate(frame, current: current).request
    }
    var policy = Policy(cores: 4)
    expect(run(frame(0)) == nil, "warmup")
    expect(run(frame(1)) == nil, "load spike insufficient")
    expect(run(frame(2)) == picked, "only heaviest selected")
    expect(run(frame(3, 3.4, 0.98, 0.55, 4), picked) == picked, "hold when busy")
    expect(run(frame(4, 3.4, 0.98, 0.55, 4, [opera.id]), picked) == nil, "audio starts")
    policy.reset()
    for t in 1...4 {
      expect(run(frame(Double(t), 1, 0.97, 0)) == nil, "single background job and light game")
    }
    policy.reset()
    for t in 1...4 {
      expect(run(frame(Double(t), 4, 0.18, 0.08)) == nil, "no heavy renderer")
    }
    policy.reset()
    for t in 1...4 {
      expect(run(frame(Double(t), 4, 1, 0, 4)) == nil, "existing background priority")
    }
    policy.reset()
    for t in 1...4 {
      expect(run(frame(Double(t), 4, 1, 0, 31, [opera.id])) == nil, "audio family blocked")
    }
    for t in 1...4 {
      expect(run(frame(Double(t), 4, 1, 0, 31, nil)) == nil, "missing audio state")
    }
    policy.reset()
    _ = run(frame(0))
    _ = run(frame(1))
    expect(
      run(frame(2, 3.4, 0.98, 0.55, 31, [], id(71, 70, helper, 102))) == nil,
      "birth timestamp changed")
    _ = run(frame(3))
    _ = run(frame(4))
    expect(run(frame(10)) == nil, "no stale intervals after sleep")
    policy.reset()
    _ = run(frame(0))
    _ = run(frame(1))
    policy.reset()
    expect(run(frame(2)) == nil, "return requires fresh samples")
    _ = run(frame(3))
    _ = run(frame(4))
    expect(run(frame(5, 3.4, 0.8, 0.55, 4), picked) == nil, "renderer goes idle")
    var reads = 0
    func watched(_ frame: Frame) -> Frame {
      Frame(
        time: frame.time, game: frame.game, candidates: frame.candidates,
        readProtection: {
          reads += 1
          return frame.readProtection()
        })
    }
    policy.reset()
    for t in 0...3 { _ = run(watched(frame(Double(t), 0.9, 0.8, 0))) }
    expect(reads == 0, "idle skips Core Audio IPC")
    policy.reset()
    for t in 0...2 { _ = run(watched(frame(Double(t)))) }
    expect(reads == 2, "fresh audio for both heavy intervals")
    expect(
      run(watched(frame(3, 3.4, 0.98, 0.55, 4, nil)), picked) == nil && reads == 3,
      "audio failure during lease must stop")
    var unknown = Policy(cores: nil)
    for t in 1...3 {
      expect(unknown.evaluate(frame(Double(t)), current: nil).request == nil, "unknown core count")
    }
    print("Policy: \(checks) checks passed")
  }
}
