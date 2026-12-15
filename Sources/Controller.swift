import AppKit
import Darwin
import Foundation

@MainActor final class Controller: NSObject, NSApplicationDelegate {
  private let menu = Menu()
  private let inputs: Inputs

  init(inputs: Inputs = Inputs()) {
    self.inputs = inputs
    super.init()
  }
  private var session = Session()
  private var policy = Policy()
  private var lease: Lease?
  private var timer: Timer?
  private var signalSources: [DispatchSourceSignal] = []
  private var quitting = false
  private var waitingForQuit = false
  private var coolingUntil: Double = 0
  private var retry: TaskID?
  private var sleeping = false
  private var displayOff = false
  private var switchedOut = false
  private var suspended: Bool { sleeping || displayOff || switchedOut }

  func applicationDidFinishLaunching(_ notification: Notification) {
    menu.install()
    let center = NSWorkspace.shared.notificationCenter
    for event in [
      NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
      NSWorkspace.didActivateApplicationNotification,
      NSWorkspace.didDeactivateApplicationNotification,
      NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
      NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: event, object: nil)
    }
    for sig in [SIGTERM, SIGINT, SIGHUP] {
      signal(sig, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
      source.setEventHandler { NSApp.terminate(nil) }
      source.resume()
      signalSources.append(source)
    }
    refresh(sample: true)
    #if PLAYMODE_SMOKE
      print("Menu installed. State", session.attached == nil ? "waiting" : "attached")
      fflush(stdout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
    #endif
  }

  @objc func workspaceChanged(_ event: Notification) {
    guard !quitting else { return }
    let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    let isGame = app?.bundleIdentifier == Game.bundleID
    switch event.name {
    case NSWorkspace.willSleepNotification: sleeping = true
    case NSWorkspace.didWakeNotification: sleeping = false
    case NSWorkspace.screensDidSleepNotification: displayOff = true
    case NSWorkspace.screensDidWakeNotification: displayOff = false
    case NSWorkspace.sessionDidResignActiveNotification: switchedOut = true
    case NSWorkspace.sessionDidBecomeActiveNotification: switchedOut = false
    case NSWorkspace.didTerminateApplicationNotification:
      if let id = session.attached, app?.processIdentifier == id.pid {
        NSApp.terminate(nil)
        return
      }
      if let request = lease?.request, let pid = app?.processIdentifier,
        request.owner.pid == pid || request.renderer.pid == pid
      {
        release()
      }
      return
    case NSWorkspace.didDeactivateApplicationNotification:
      if isGame { pause() }
      return
    case NSWorkspace.didActivateApplicationNotification:
      if !isGame {
        if session.attached != nil { pause() }
        return
      }
    case NSWorkspace.didLaunchApplicationNotification:
      if !isGame {
        if lease != nil && inputs.hasConflict() { pause() }
        if lease == nil, session.attached != nil, let bundle = app?.bundleIdentifier,
          Family.allowed.contains(where: { $0.id == bundle })
        {
          refresh(sample: true)
        }
        return
      }
    default: return
    }
    refresh(sample: false)
  }

  private func schedule(_ seconds: Double) {
    if timer?.timeInterval == seconds { return }
    timer?.invalidate()
    let next = Timer(
      fireAt: Date(timeIntervalSinceNow: seconds), interval: seconds, target: self,
      selector: #selector(poll),
      userInfo: nil, repeats: true)
    next.tolerance = seconds * 0.08
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }

  @objc private func poll() { refresh(sample: true) }

  private func release() {
    policy.reset()
    lease?.stop()
  }

  private func pause() {
    release()
    schedule(4)
    menu.display(lease == nil ? "暫停" : "還原中", "遊戲回到前景後再檢查負載")
  }

  private func refresh(sample: Bool) {
    guard !quitting else { return }
    let id = inputs.running()
    let phase = session.phase(
      game: id, focused: id.map(inputs.inFront) ?? false,
      suspended: suspended, conflict: id != nil && inputs.hasConflict())
    if phase == .ended {
      NSApp.terminate(nil)
      return
    }
    if let task = retry {
      if Rollback.restore(task) {
        retry = nil
      } else {
        schedule(2)
        menu.display("請檢查", "無法確認還原，暫停調整並重試")
        return
      }
    }
    switch phase {
    case .ended: return
    case .waiting:
      schedule(5)
      return
    case .background:
      pause()
      return
    case .blocked:
      release()
      schedule(4)
      menu.display("暫停", "偵測到舊啟動器，避免重複調整")
      return
    case .foreground: break
    }
    guard sample, let id else {
      schedule(1)
      if lease == nil { menu.display("觀察", "正在檢查 CPU 負載") }
      return
    }
    if lease?.stopping == true {
      menu.display("還原中", "正在確認背景程序的優先權")
      return
    }
    if ProcessInfo.processInfo.systemUptime < coolingUntil {
      menu.display("觀察", "調整條件已變動，稍後重新檢查")
      return
    }
    guard let frame = inputs.capture(id, lease?.request), inputs.inFront(id) else {
      pause()
      return
    }
    menu.updatePressure()
    if lease == nil && frame.candidates.isEmpty {
      policy.reset()
      schedule(5)
      menu.display("觀察", "沒有可調整的背景程序，每 5 秒檢查一次")
      return
    }
    schedule(1)
    let decision = policy.evaluate(frame, current: lease?.request)
    if let lease {
      lease.checkReply()
      if decision.request == lease.request && lease.active {
        menu.didAdjust(lease)
        lease.renew()
        let name = lease.request.family?.name ?? "背景 App"
        menu.display("調整中", name + "  ·  " + decision.reason)
      } else {
        release()
        menu.display("還原中", decision.reason)
      }
      return
    }
    guard let request = decision.request else {
      menu.display("觀察", decision.reason)
      return
    }
    start(request)
  }

  private func start(_ request: Request) {
    guard lease == nil, !quitting, !suspended, inputs.inFront(request.game) else { return }
    let next = Lease(request)
    do {
      try next.start { [weak self] loan, safe in
        self?.finished(loan, safe: safe)
      }
      lease = next
      menu.display("檢查中", "再次確認遊戲與音訊狀態")
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self, weak next] in
        guard let self, let next, self.lease === next, !next.stopping else { return }
        next.checkReply()
        if next.active && self.inputs.inFront(request.game) {
          self.menu.didAdjust(next)
          self.menu.display("調整中", (request.family?.name ?? "背景 App") + "  ·  已調低 1 個背景程序的優先權")
        }
      }
    } catch {
      policy.reset()
      coolingUntil = ProcessInfo.processInfo.systemUptime + 15
      menu.display("觀察", "無法啟動還原程序，維持原設定")
    }
  }

  private func finished(_ loan: Lease, safe: Bool) {
    guard lease === loan else { return }
    lease = nil
    policy.reset()
    if loan.active { menu.didAdjust(loan) }
    if !safe { retry = loan.request.renderer }
    if !loan.active { coolingUntil = ProcessInfo.processInfo.systemUptime + 12 }
    if waitingForQuit {
      waitingForQuit = false
      let ok = retry.map { Rollback.restore($0) } ?? true
      if !ok {
        quitting = false
        menu.display("請檢查", "還原未確認，將繼續重試")
        schedule(2)
      }
      NSApp.reply(toApplicationShouldTerminate: ok)
      return
    }
    if !quitting { refresh(sample: false) }
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    quitting = true
    timer?.invalidate()
    timer = nil
    if let task = retry, !Rollback.restore(task) {
      quitting = false
      menu.display("請檢查", "還原未確認，將繼續重試")
      schedule(2)
      return .terminateCancel
    }
    guard let lease else { return .terminateNow }
    waitingForQuit = true
    menu.display("還原中", "還原後將自動退出")
    lease.stop()
    return .terminateLater
  }

  func applicationWillTerminate(_ notification: Notification) {
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    timer?.invalidate()
    lease?.stop()
    for source in signalSources { source.cancel() }
  }
}
