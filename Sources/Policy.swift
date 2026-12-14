import Foundation

enum Phase: Equatable {
  case waiting, background, blocked, foreground, ended
}

// Manual, single-session latch. A different game PID after quitting is a new session.
struct Session {
  private(set) var attached: TaskID?
  mutating func phase(game: TaskID?, focused: Bool, suspended: Bool, conflict: Bool) -> Phase {
    if let attached, attached != game { return .ended }
    guard let game else { return .waiting }
    attached = game
    if suspended || !focused { return .background }
    return conflict ? .blocked : .foreground
  }
}

struct Frame {
  let time: Double
  let game: Sample
  let candidates: [(owner: TaskID, child: Sample)]
  let readProtection: () -> Set<String>?

  init(
    time: Double, game: Sample, candidates: [(owner: TaskID, child: Sample)],
    readProtection: @escaping () -> Set<String>?
  ) {
    self.time = time
    self.game = game
    self.candidates = candidates
    self.readProtection = readProtection
  }

  @MainActor static func capture(_ gameID: TaskID, current: Request?) -> Frame? {
    guard let game = Sample.read(gameID.pid), game.id == gameID else { return nil }
    var tasks = [(TaskID, Sample)]()
    for family in Family.allowed {
      for owner in family.owners() {
        for child in Sample.children(of: owner.pid)
        where
          family.matches(child: child.id, owner: owner)
          && (child.priority == 31 || (child.priority == 4 && child.id == current?.renderer))
        {
          tasks.append((owner, child))
        }
      }
    }
    let t = ProcessInfo.processInfo.systemUptime
    return Frame(time: t, game: game, candidates: tasks, readProtection: Audio.protectedApps)
  }
}

struct Decision {
  let request: Request?
  let reason: String
  init(_ reason: String, _ request: Request? = nil) {
    self.request = request
    self.reason = reason
  }
}

// A CPU second per wall second corresponds to one fully busy logical core.
// This is a conservative contention heuristic, not a P-core occupancy reading.
struct Policy {
  private let high: Double
  private let low: Double
  private var lastTime: Double?
  private var lastGame: TaskID?
  private var ticks: [TaskID: UInt64] = [:]
  private var pending: Request?

  init(cores: Int? = Sample.performanceCores) {
    high = Double(cores ?? 0)
    low = max(1, high - 0.75)
  }

  mutating func reset() {
    lastTime = nil
    lastGame = nil
    ticks = [:]
    pending = nil
  }

  mutating func evaluate(_ frame: Frame, current: Request?) -> Decision {
    guard high > 0, Sample.secondsPerTick > 0 else {
      reset()
      return Decision("無法辨識 CPU，保留原設定")
    }
    let game = frame.game
    let dt = frame.time - (lastTime ?? frame.time)
    let valid = lastGame == game.id && (0.45...2.5).contains(dt)
    let previous = ticks
    let wasPending = pending
    pending = nil
    lastTime = frame.time
    lastGame = game.id
    ticks = [game.id: game.ticks]
    func usage(_ sample: Sample) -> Double? {
      guard valid, let old = previous[sample.id], sample.ticks >= old else { return nil }
      return Double(sample.ticks - old) * Sample.secondsPerTick / dt
    }
    let gameCPU = usage(game)
    var rawTotal = gameCPU ?? 0
    var peak = 0.0
    var readings = [(Request, String, Double)]()
    for (owner, child) in frame.candidates {
      let r = Request(game: game.id, owner: owner, renderer: child.id)
      guard let family = r.family, ticks[child.id] == nil else { continue }
      if r == current {
        guard child.priority == 4 else { continue }
      } else if child.priority != 31 {
        continue
      }
      ticks[child.id] = child.ticks
      guard let load = usage(child) else { continue }
      rawTotal += load
      peak = max(peak, load)
      readings.append((r, family.id, load))
    }

    // Skip Core Audio IPC if even the unfiltered upper bound cannot trigger a change.
    // No lease can start or renew without fresh audio flags.
    if current == nil {
      guard ticks.count > 1 else { return Decision("沒有需要調整的背景程序") }
      guard valid, gameCPU != nil else { return Decision("正在檢查 CPU 負載") }
      guard rawTotal >= high && peak >= 0.60 else { return Decision("負載未達門檻，維持原設定") }
    }
    guard let protected = frame.readProtection() else {
      reset()
      return Decision("無法確認音訊狀態，暫不調整")
    }
    var sum = gameCPU ?? 0
    var busiest: (Request, Double)?
    var holding: Double?
    var skippedAudio = false
    for (r, familyID, load) in readings {
      if protected.contains(familyID) {
        skippedAudio = true
        continue
      }
      sum += load
      if r == current { holding = load }
      if load > (busiest?.1 ?? 0) { busiest = (r, load) }
    }
    if let current {
      if gameCPU != nil, let load = holding, load >= 0.15, sum >= low {
        return Decision("暫時調低 1 個背景程序的優先權", current)
      }
      return Decision(skippedAudio && holding == nil ? "已排除音訊使用中的 App" : "負載下降或程序狀態已變更")
    }
    if skippedAudio && busiest == nil { return Decision("音訊使用中的 App 已受保護") }
    guard sum >= high, let (target, load) = busiest, load >= 0.60 else {
      return Decision(skippedAudio ? "負載未達門檻，已避開音訊 App" : "負載未達門檻，維持原設定")
    }
    pending = target
    guard wasPending == target else { return Decision("確認背景負載是否持續") }
    pending = nil
    return Decision("偵測到持續的 CPU 競爭", target)
  }
}
