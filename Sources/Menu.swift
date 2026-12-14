import AppKit
import Foundation

@MainActor
final class Menu: NSObject {
  private var item: NSStatusItem!
  private let title = NSMenuItem()
  private let detail = NSMenuItem()
  private let count = NSMenuItem()
  private let pressure = NSMenuItem()
  private let meter = Meter()
  private var previousUpdate = -Double.infinity
  private weak var counted: Lease?
  private let launch = NSMenuItem()
  private var lastCaption = ""
  private var lastSymbol = ""
  private(set) var adjustments = 0

  func install() {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    pressure.isHidden = true
    for line in [title, detail, pressure, count] { menu.addItem(line) }
    menu.addItem(.separator())
    launch.title = "開啟原版《鳴潮》"
    launch.target = self
    launch.action = #selector(openGame)
    menu.addItem(launch)
    let quit = NSMenuItem(title: "立即還原並退出", action: #selector(quitMode), keyEquivalent: "q")
    quit.target = self
    menu.addItem(quit)
    item.menu = menu
    display("待命", "從 Dock 或下方選單開啟《鳴潮》", gameOpen: false)
  }

  func didAdjust(_ lease: Lease) {
    guard counted !== lease else { return }
    counted = lease
    adjustments += 1
  }

  func updatePressure() {
    let now = ProcessInfo.processInfo.systemUptime
    guard now - previousUpdate >= 5 else { return }
    previousUpdate = now
    let gpu = meter.gpu().map { String($0) + "%" } ?? "無資料"
    let line = "上次前景取樣  ·  整機 GPU " + gpu + "  ·  熱狀態" + meter.heat()
    if pressure.title != line { pressure.title = line }
    pressure.isHidden = false
  }

  func display(_ caption: String, _ explanation: String, gameOpen: Bool = true) {
    let symbol =
      caption == "調整中"
      ? "gauge.with.dots.needle.100percent" : caption == "暫停" ? "pause.circle" : "speedometer"
    if symbol != lastSymbol {
      let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "鳴潮效能模式")
      image?.isTemplate = true
      item.button?.image = image
      item.button?.imagePosition = .imageLeading
      lastSymbol = symbol
    }
    if caption != lastCaption {
      item.button?.title = " 鳴潮·" + caption
      title.title = "鳴潮效能模式  ·  " + caption
      lastCaption = caption
    }
    if detail.title != explanation {
      detail.title = explanation
      item.button?.toolTip = explanation
    }
    let stats = "本次已介入 \(adjustments) 次，最多同時調整 1 個程序"
    if count.title != stats { count.title = stats }
    launch.isHidden = gameOpen
  }

  @objc private func openGame() {
    let path = URL(fileURLWithPath: Game.root, isDirectory: true)
    guard let bundle = Bundle(url: path), bundle.bundleIdentifier == Game.bundleID,
      bundle.executableURL?.path == Game.executable
    else {
      display("待命", "找不到原版遊戲，請由 Dock 開啟", gameOpen: false)
      return
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    NSWorkspace.shared.openApplication(at: path, configuration: config) { [weak self] _, error in
      if error != nil {
        DispatchQueue.main.async {
          self?.display("待命", "開啟遊戲失敗，請由 Dock 開啟", gameOpen: false)
        }
      }
    }
  }

  @objc private func quitMode() { NSApp.terminate(nil) }
}
