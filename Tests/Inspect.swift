import AppKit

@main struct Inspect {
  @MainActor static func main() {
    print("perf cores", Sample.performanceCores ?? -1, "tick", Sample.secondsPerTick)
    print("game present", Game.running() != nil, "legacy launcher present", Game.oldLauncherOpen())
    let active = Audio.protectedApps()
    print("audio check available", active != nil)
    for f in Family.allowed {
      let owners = f.owners()
      let renderers = owners.flatMap { owner in
        Sample.children(of: owner.pid).filter { f.matches(child: $0.id, owner: owner) }
      }
      let groups = Dictionary(grouping: renderers, by: \.priority).mapValues(\.count)
      print(
        f.name, "background families", owners.count, "renderers by priority", groups,
        "audio protected", active?.contains(f.id) ?? true)
    }
  }
}
