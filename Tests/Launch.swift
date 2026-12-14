import AppKit
import Darwin
import Foundation

// Exercise Finder's launch path with the installed copy, then quit only that copy.
@main struct LaunchTest {
  @MainActor static func main() async throws {
    let ws = NSWorkspace.shared
    let appURL = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Applications/鳴潮效能模式.app", isDirectory: true)
    let bundleID = "local.wuwa.ManualPlayMode"
    let live = {
      NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
        !$0.isTerminated
      }
    }
    let game = {
      NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.kurogame.wutheringwaves.global")
    }
    guard live().isEmpty, game().isEmpty, Bundle(url: appURL)?.bundleIdentifier == bundleID else {
      exit(2)
    }
    let cold = ws.frontmostApplication
    try await Task.sleep(nanoseconds: 600_000_000)
    let focus = ws.frontmostApplication?.processIdentifier
    print(
      "Initial focus available", cold != nil, "active after startup",
      ws.frontmostApplication?.isActive == true,
      "stable before launch", cold?.processIdentifier == focus)
    let watch = ws.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { n in
      let isMode =
        (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
        == bundleID
      print("Received app activation. Target was our mode:", isMode)
    }
    defer { ws.notificationCenter.removeObserver(watch) }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    let app = try await ws.openApplication(at: appURL, configuration: config)
    guard app.bundleURL?.standardizedFileURL == appURL.standardizedFileURL,
      app.bundleIdentifier == bundleID
    else { exit(3) }
    try await Task.sleep(nanoseconds: 900_000_000)
    let accessory = app.activationPolicy == .accessory
    let background = !app.isActive
    let ready = app.isFinishedLaunching && !app.isTerminated
    let single = live().count == 1
    let focusStayed = focus == ws.frontmostApplication?.processIdentifier
    print(
      "LaunchServices ready=\(ready) accessory=\(accessory) stayedInBackground=\(background) foregroundPreserved=\(focusStayed) unique=\(single)"
    )
    guard app.terminate() else { exit(4) }
    for _ in 0..<50 {
      if app.isTerminated { break }
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    print(
      "Normal stop=\(app.isTerminated) gameClosed=\(game().isEmpty) noResidentMode=\(live().isEmpty)"
    )
    if !accessory || !background || !single || !ready || !app.isTerminated || !game().isEmpty
      || !live().isEmpty
    {
      exit(5)
    }
  }
}
