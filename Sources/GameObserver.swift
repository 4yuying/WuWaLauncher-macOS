import AppKit

// Per-user login helper. Idle until macOS notifies us of a launch or exit.
// It doesn't start the game, watch for keystrokes, or collect a history.
@MainActor
final class GameObserver: NSObject {
    private let gameID = "com.kurogame.wutheringwaves.global"
    private let gamePath = "/Applications/WutheringWaves.app"
    private let launcherID = "local.wuwa.TemporaryDisplayLauncher"
    private let launcher = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/鳴潮啟動器.app", isDirectory: true)
    private var handled: pid_t?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(event(_:)), name: name, object: nil)
        }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: gameID) { attach(app) }
    }

    @objc private func event(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == gameID else { return }
        if note.name == NSWorkspace.didTerminateApplicationNotification {
            if handled == app.processIdentifier { handled = nil }
        } else {
            attach(app)
        }
    }

    private func attach(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid > 1, pid != handled, !app.isTerminated, app.bundleURL?.standardizedFileURL.path == gamePath,
              Bundle(url: launcher)?.bundleIdentifier == launcherID else { return }
        // Manual launches already own the chosen mode. Never replace it.
        if NSRunningApplication.runningApplications(withBundleIdentifier: launcherID).contains(where: {
            !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == launcher.path
        }) {
            handled = pid
            return
        }
        handled = pid
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        config.arguments = ["--attach-game", String(pid)]
        NSWorkspace.shared.openApplication(at: launcher, configuration: config) { [weak self] app, error in
            if app == nil || error != nil {
                DispatchQueue.main.async { [weak self] in
                    if self?.handled == pid { self?.handled = nil }
                }
            }
        }
    }
}

let observer = GameObserver()
observer.start()
RunLoop.main.run()
