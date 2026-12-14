import Foundation

// Keep observation separate from control. The packaged app passes only native macOS inputs.
@MainActor struct Inputs {
  var running: @MainActor () -> TaskID? = Game.running
  var inFront: @MainActor (TaskID) -> Bool = Game.inFront
  var hasConflict: @MainActor () -> Bool = Game.oldLauncherOpen
  var capture: @MainActor (TaskID, Request?) -> Frame? = Frame.capture
}
