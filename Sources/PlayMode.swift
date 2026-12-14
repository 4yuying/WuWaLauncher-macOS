import AppKit
import Darwin
import Foundation

@main struct PlayMode {
  @MainActor static func main() {
    signal(SIGPIPE, SIG_IGN)
    if CommandLine.arguments.dropFirst().first == "--private-lease" {
      exit(Rollback.worker())
    }
    if CommandLine.arguments.dropFirst().first == "--check" {
      let installed = FileManager.default.isExecutableFile(atPath: Game.executable)
      let audio = Audio.protectedApps()
      print(
        "gameInstalled=\(installed) gameRunning=\(Game.running() != nil) oldLauncher=\(Game.oldLauncherOpen())"
      )
      print(
        "performanceCores=\(Sample.performanceCores ?? 0) audioCheck=\(audio != nil) manualOnly=true"
      )
      exit(0)
    }
    if let id = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
        $0.processIdentifier != getpid() && !$0.isTerminated
      })
    {
      return
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let controller = Controller()
    application.delegate = controller
    withExtendedLifetime(controller) { application.run() }
  }
}
