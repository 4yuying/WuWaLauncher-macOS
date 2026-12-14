import AppKit
import CoreGraphics

private let gameID = "com.kurogame.wutheringwaves.global"
private let gameURL = URL(fileURLWithPath: "/Applications/WutheringWaves.app")

struct DisplayChoice {
    let name: String
    let mode: CGDisplayMode?
}

func singleInternalDisplay() -> CGDirectDisplayID? {
    var count: UInt32 = 0
    let display = CGMainDisplayID()
    guard CGGetOnlineDisplayList(0, nil, &count) == .success, count == 1,
          CGDisplayIsBuiltin(display) != 0, CGDisplayIsInMirrorSet(display) == 0 else {
        return nil
    }
    return display
}

func displayChoices() -> [DisplayChoice] {
    let currentChoice = DisplayChoice(name: "沿用目前顯示設定", mode: nil)
    guard let display = singleInternalDisplay(), let current = CGDisplayCopyDisplayMode(display) else {
        return [currentChoice]
    }
    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []
    var choices: [DisplayChoice] = []
    for (name, width, height) in [("流暢", 2048, 1332), ("戰鬥", 1920, 1200), ("清晰", 2560, 1664)] {
        if let mode = modes.first(where: {
            $0.pixelWidth == width && $0.pixelHeight == height &&
            $0.width * 2 == width && $0.height * 2 == height &&
            $0.isUsableForDesktopGUI() && abs($0.refreshRate - 60) < 0.1
        }), mode.ioDisplayModeID != current.ioDisplayModeID {
            choices.append(DisplayChoice(name: "\(name)　\(width) × \(height)　Retina", mode: mode))
        }
    }
    choices.append(DisplayChoice(name: "目前　\(current.pixelWidth) × \(current.pixelHeight)", mode: nil))
    return choices
}

// The display server owns the rollback, including on unexpected launcher exit.
func switchTemporarily(to mode: CGDisplayMode) -> Bool {
    guard let display = singleInternalDisplay() else { return false }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
    guard CGConfigureDisplayWithDisplayMode(config, display, mode, nil) == .success else {
        CGCancelDisplayConfiguration(config)
        return false
    }
    guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success,
          let active = CGDisplayCopyDisplayMode(display) else { return false }
    return active.width == mode.width && active.height == mode.height &&
           active.pixelWidth == mode.pixelWidth && active.pixelHeight == mode.pixelHeight
}


// Keep the browser, network, audio, GPU and Discord processes untouched.
// Only the game launcher can opt in to lowering the priority of GX renderers.
private let operaID = "com.operasoftware.OperaGX"
private let operaPath = "/Applications/Opera GX.app/Contents/"
private let rendererSuffix = "/Helpers/Opera Helper (Renderer).app/Contents/MacOS/Opera Helper (Renderer)"

func pathOf(_ pid: pid_t) -> String {
    var bytes = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    let count = proc_pidpath(pid, &bytes, UInt32(bytes.count))
    guard count > 0 else { return "" }
    return String(decoding: bytes.prefix(Int(count)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

struct TaskIdentity: Equatable {
    let pid: pid_t
    let parent: pid_t
    let seconds: UInt64
    let micros: UInt64
    let executable: String

    static func snapshot(_ pid: pid_t) -> (id: Self, priority: Int32)? {
        guard pid > 1 else { return nil }
        var info = proc_taskallinfo()
        let bytes = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, bytes) == bytes,
              info.pbsd.pbi_uid == getuid(), info.pbsd.pbi_pid == UInt32(pid) else { return nil }
        let path = pathOf(pid)
        guard !path.isEmpty else { return nil }
        return (Self(pid: pid, parent: pid_t(info.pbsd.pbi_ppid),
                     seconds: info.pbsd.pbi_start_tvsec, micros: info.pbsd.pbi_start_tvusec,
                     executable: path), info.ptinfo.pti_priority)
    }

    func isGXRenderer(of browser: pid_t) -> Bool {
        parent == browser && executable.hasPrefix(operaPath + "Frameworks/Opera Framework.framework/Versions/")
            && executable.hasSuffix(rendererSuffix)
    }

    func lower() -> Bool {
        guard let now = Self.snapshot(pid), now.id == self, now.priority == 31 else { return false }
        return setpriority(PRIO_DARWIN_PROCESS, UInt32(pid), PRIO_DARWIN_BG) == 0
    }

    func restore() -> Bool {
        guard let now = Self.snapshot(pid) else {
            // A transient read failure should be retried. Signal 0 only checks existence.
            return Darwin.kill(pid, 0) == -1 && errno == ESRCH
        }
        guard now.id == self else { return true }
        return setpriority(PRIO_DARWIN_PROCESS, UInt32(pid), 0) == 0
    }
}

func candidates(_ browser: pid_t) -> [TaskIdentity] {
    guard browser > 1, pathOf(browser) == operaPath + "MacOS/Opera" else { return [] }
    var ids = [pid_t](repeating: 0, count: 512)
    let n = proc_listchildpids(browser, &ids, Int32(ids.count * MemoryLayout<pid_t>.stride))
    guard n > 0 else { return [] }
    return ids.prefix(Int(n)).compactMap { pid in
        guard let s = TaskIdentity.snapshot(pid), s.priority == 31, s.id.isGXRenderer(of: browser) else { return nil }
        return s.id
    }
}

// The helper owns all priority changes. EOF on the launcher's private pipe
// restores the tasks even if the launcher is quit unexpectedly.
func runGuard() {
    var changed = [TaskIdentity]()
    func unwind() {
        for _ in 0..<3 {
            changed = changed.filter { !$0.restore() }
            if changed.isEmpty { return }
            usleep(40_000)
        }
    }
    defer { unwind() }
    while let line = readLine() {
        if let browser = pid_t(line), browser > 1 {
            for id in candidates(browser) where !changed.contains(id) {
                if id.lower() { changed.append(id) }
            }
        } else {
            unwind()
        }
        print(changed.count)
        fflush(stdout)
    }
}

@MainActor
final class BrowserGuard {
    private let helper = Process()
    private let requests = Pipe()
    private let replies = Pipe()
    private var active = false
    private weak var game: NSRunningApplication?
    private let status: NSMenuItem
    private var timer: Timer?

    init(game: NSRunningApplication, status: NSMenuItem) throws {
        self.game = game
        self.status = status
        helper.executableURL = Bundle.main.executableURL
        helper.arguments = ["--gx-priority-guard"]
        helper.standardInput = requests
        helper.standardOutput = replies
        replies.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            guard let count = String(decoding: data, as: UTF8.self).split(separator: "\n").last.flatMap({ Int($0) }) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.status.title = self.active ? "Opera GX 降低優先權的程序數　\(count)" :
                    (count == 0 ? "Opera GX 已還原" : "Opera GX 部分程序尚未還原")
            }
        }
        try helper.run()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(update),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        timer?.tolerance = 2
        update()
    }

    @objc private func update() { refresh() }

    private func refresh() {
        guard helper.isRunning else { status.title = "背景調整未執行"; return }
        let front = NSWorkspace.shared.frontmostApplication
        let inGame = game?.isTerminated == false && front?.processIdentifier == game?.processIdentifier
        let pid = inGame ? NSRunningApplication.runningApplications(withBundleIdentifier: operaID).first?.processIdentifier : nil
        if pid == nil && !active { return }
        active = pid != nil
        do { try requests.fileHandleForWriting.write(contentsOf: Data("\(pid ?? 0)\n".utf8)) }
        catch { stop(); status.title = "背景調整已停止" }
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        timer?.invalidate()
        timer = nil
        try? requests.fileHandleForWriting.close()
    }
}

@MainActor
final class Launcher: NSObject, NSApplicationDelegate {
    private var starting = false
    private var background: BrowserGuard?
    private var exitObservation: NSKeyValueObservation?
    private var statusItem: NSStatusItem?
    private var game: NSRunningApplication?
    private let icon = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "鳴潮啟動器")

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.dropFirst().first == "--attach-game" {
            guard CommandLine.arguments.count == 3, let pid = pid_t(CommandLine.arguments[2]), pid > 1 else {
                return NSApp.terminate(nil)
            }
            attachForNotification(pid: pid, tries: 15)
            return
        }
        guard Bundle(url: gameURL)?.bundleIdentifier == gameID else {
            return fail("請先將 Mac 版《鳴潮》安裝到「應用程式」檔案夾。")
        }
        guard !attachIfRunning() else { return }
        NSApp.activate()
        let choices = displayChoices()
        let alert = NSAlert()
        alert.icon = icon
        alert.messageText = "鳴潮啟動器"
        alert.informativeText = choices.count > 1
            ? "啟用自動模式後，直接打開《鳴潮》會優先套用「流暢」。在這裡可另選本次設定，退出遊戲後桌面會還原。背景調整可能影響網頁播放。"
            : "使用目前的顯示設定啟動《鳴潮》。"
        let menu = NSPopUpButton()
        menu.addItems(withTitles: choices.map(\.name))
        menu.setAccessibilityLabel("顯示模式")
        let hud = NSButton(checkboxWithTitle: "顯示 FPS 並在本機記錄 Metal 效能", target: nil, action: nil)
        let quiet = NSButton(checkboxWithTitle: "遊戲在前景時降低 Opera GX 分頁優先權", target: nil, action: nil)
        quiet.state = .on
        quiet.toolTip = "只調整一般優先權的網頁程序。保留分頁和 Discord 通話。"
        let stack = NSStackView(views: [menu, quiet, hud])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.frame = NSRect(x: 0, y: 0, width: 330, height: 94)
        menu.widthAnchor.constraint(equalToConstant: 330).isActive = true
        alert.accessoryView = stack
        alert.addButton(withTitle: "啟動")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        let result = alert.runModal()
        alert.window.orderOut(nil)
        guard !attachIfRunning() else { return }
        guard result == .alertFirstButtonReturn else { return NSApp.terminate(nil) }
        let choice = choices[menu.indexOfSelectedItem]
        if let mode = choice.mode, !switchTemporarily(to: mode) {
            return fail("無法切換螢幕。請退出其他全螢幕程式，再重新啟動。")
        }
        let config = NSWorkspace.OpenConfiguration()
        if hud.state == .on {
            config.environment = [
                "MTL_HUD_ENABLED": "1",
                "MTL_HUD_LOG_ENABLED": "1",
                "MTL_HUD_LOG_SHADER_ENABLED": "1"
            ]
        }
        let modeLabel = choice.name
        let lowerPriority = quiet.state == .on
        starting = true
        NSWorkspace.shared.openApplication(at: gameURL, configuration: config) { [self] app, error in
            DispatchQueue.main.async { [self] in
                guard let app else { return fail(error?.localizedDescription ?? "無法啟動《鳴潮》。") }
                starting = false
                monitor(app, modeName: modeLabel, lowerPriority: lowerPriority)
            }
        }
    }

    // Shortcuts may send a second open event when the game regains focus.
    // Never open a second game, or reactivate it from the automation.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if game == nil, !starting, NSApp.modalWindow != nil, currentGame() != nil {
            NSApp.abortModal()
        }
        return false
    }

    // A will-launch notification can arrive just before LaunchServices exposes
    // the running application. Only retry this game PID, never open the game.
    private func attachForNotification(pid: pid_t, tries: Int) {
        if currentGame()?.processIdentifier == pid, attachIfRunning() { return }
        guard tries > 0 else { return NSApp.terminate(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
            self?.attachForNotification(pid: pid, tries: tries - 1)
        }
    }

    private func currentGame() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: gameID).first {
            !$0.isTerminated && $0.bundleURL?.standardizedFileURL == gameURL.standardizedFileURL
        }
    }

    private func keyForRun(_ app: NSRunningApplication) -> String? {
        guard let id = TaskIdentity.snapshot(app.processIdentifier)?.id else { return nil }
        return "\(id.pid)-\(id.seconds)-\(id.micros)"
    }

    private func attachIfRunning() -> Bool {
        if game != nil || starting { return true }
        guard let app = currentGame() else { return false }
        if let key = keyForRun(app), UserDefaults.standard.string(forKey: "skipRun") == key {
            NSApp.terminate(nil)
            return true
        }
        let mode = displayChoices().first {
            $0.mode?.pixelWidth == 2048 && $0.mode?.pixelHeight == 1332
        }
        var name = "自動套用　沿用目前顯示設定"
        if let selected = mode?.mode {
            name = switchTemporarily(to: selected) ? "自動套用　流暢 2048 × 1332" : "自動套用　顯示模式未切換"
        } else if let display = singleInternalDisplay(), let m = CGDisplayCopyDisplayMode(display),
                  m.pixelWidth == 2048 && m.pixelHeight == 1332 {
            name = "自動套用　流暢 2048 × 1332"
        }
        monitor(app, modeName: name, lowerPriority: true)
        return true
    }

    @objc private func endSession() {
        if let game, let key = keyForRun(game) {
            UserDefaults.standard.set(key, forKey: "skipRun")
        }
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) { background?.stop() }

    private func monitor(_ app: NSRunningApplication, modeName: String, lowerPriority: Bool) {
        guard game == nil else { return }
        game = app
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = icon
        item.button?.toolTip = "鳴潮啟動器"
        let menu = NSMenu()
        menu.addItem(withTitle: modeName, action: nil, keyEquivalent: "")
        if lowerPriority {
            let status = menu.addItem(withTitle: "Opera GX 等待遊戲進入前景", action: nil, keyEquivalent: "")
            do { background = try BrowserGuard(game: app, status: status) }
            catch { status.title = "無法調整 Opera GX 優先權" }
        }
        menu.addItem(withTitle: "本次停用並還原設定", action: #selector(endSession), keyEquivalent: "").target = self
        item.menu = menu
        statusItem = item
        exitObservation = app.observe(\.isTerminated, options: [.initial, .new]) { running, _ in
            if running.isTerminated {
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
    }

    private func fail(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "無法啟動《鳴潮》"
        alert.informativeText = message
        alert.addButton(withTitle: "關閉")
        alert.runModal()
        NSApp.terminate(nil)
    }
}

if CommandLine.arguments.dropFirst().first == "--gx-priority-guard" {
    signal(SIGPIPE, SIG_IGN)
    runGuard()
    exit(0)
}
signal(SIGPIPE, SIG_IGN)
let launcher = Launcher()
NSApplication.shared.delegate = launcher
NSApplication.shared.run()
