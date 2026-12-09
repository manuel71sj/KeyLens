import AppKit

@main
struct KeyLensApp {
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hudController: HUDPanelController?
    private var hotKeyRegistrar: HotKeyRegistrar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let hudController = HUDPanelController()
        self.hudController = hudController

        let registrar = HotKeyRegistrar { [weak hudController] in
            hudController?.toggle()
        }
        registrar.register()
        hotKeyRegistrar = registrar

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "KeyLens")
        }

        let menu = NSMenu()

        let openItem = NSMenuItem(title: "HUD 열기 (⌘⇧/)", action: #selector(openHUD), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "종료", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyRegistrar?.unregister()
        hudController?.close()
    }

    @objc private func openHUD() {
        hudController?.toggle()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
