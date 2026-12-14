import CoreAudio
import Foundation

// Only Core Audio process activity flags are read. Never create an audio tap,
// access audio samples or request recording permissions.
enum Audio {
  private static func address(_ key: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: key, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }
  private static func property(_ object: AudioObjectID, _ key: AudioObjectPropertySelector)
    -> UInt32?
  {
    var a = address(key)
    var result: UInt32 = 0
    var bytes: UInt32 = 4
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &bytes, &result) == noErr,
      bytes == 4
    else { return nil }
    return result
  }

  static func protectedApps() -> Set<String>? {
    var a = address(kAudioHardwarePropertyProcessObjectList)
    let root = AudioObjectID(kAudioObjectSystemObject)
    var bytes: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(root, &a, 0, nil, &bytes) == noErr,
      bytes >= 4, bytes % 4 == 0, bytes <= 1024 * 1024
    else { return nil }
    var objects = [AudioObjectID](repeating: 0, count: Int(bytes) / 4)
    let rc = objects.withUnsafeMutableBytes {
      AudioObjectGetPropertyData(root, &a, 0, nil, &bytes, $0.baseAddress!)
    }
    guard rc == noErr, bytes >= 4, bytes % 4 == 0, Int(bytes) / 4 <= objects.count else {
      return nil
    }
    var active = Set<String>()
    for object in objects.prefix(Int(bytes) / 4) {
      guard let rawPID = property(object, kAudioProcessPropertyPID) else { return nil }
      guard rawPID > 1, rawPID < UInt32(Int32.max) else { continue }
      let exe = Sample.path(pid_t(rawPID))
      let family = exe.flatMap { path in Family.allowed.first { path.hasPrefix($0.root) } }
      if exe != nil && family == nil { continue }
      guard let input = property(object, kAudioProcessPropertyIsRunningInput),
        let output = property(object, kAudioProcessPropertyIsRunningOutput)
      else { return nil }
      if input == 0 && output == 0 { continue }
      guard let family else { return nil }
      active.insert(family.id)
    }
    return active
  }
}
