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
            button.image = makeStatusBarIcon()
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

    private func makeStatusBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let s = min(rect.width, rect.height)
            let u = s / 18.0
            let cx = rect.midX - 1.2 * u
            let cy = rect.midY + 1.2 * u
            let r = 6.5 * u
            let ringRect = NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)

            NSColor.black.setStroke()

            let ring = NSBezierPath(ovalIn: ringRect)
            ring.lineWidth = 1.55 * u
            ring.stroke()

            let handle = NSBezierPath()
            handle.lineWidth = 2.1 * u
            handle.lineCapStyle = .round
            handle.move(to: NSPoint(x: cx + r * 0.72, y: cy - r * 0.72))
            handle.line(to: NSPoint(x: rect.maxX - 1.3 * u, y: rect.minY + 1.3 * u))
            handle.stroke()

            // Geometric macOS Command symbol (⌘) centered inside the loupe
            let cmdRect = ringRect.insetBy(dx: 3.1 * u, dy: 3.1 * u)
            let cmdSize = min(cmdRect.width, cmdRect.height)
            let inner = cmdSize * 0.20
            let loopR = cmdSize * 0.16
            let lineWidth = 1.15 * u

            let bars = NSBezierPath()
            bars.lineWidth = lineWidth
            bars.lineCapStyle = .round
            bars.move(to: NSPoint(x: cmdRect.midX - inner, y: cmdRect.midY - inner - loopR))
            bars.line(to: NSPoint(x: cmdRect.midX - inner, y: cmdRect.midY + inner + loopR))
            bars.move(to: NSPoint(x: cmdRect.midX + inner, y: cmdRect.midY - inner - loopR))
            bars.line(to: NSPoint(x: cmdRect.midX + inner, y: cmdRect.midY + inner + loopR))
            bars.move(to: NSPoint(x: cmdRect.midX - inner - loopR, y: cmdRect.midY + inner))
            bars.line(to: NSPoint(x: cmdRect.midX + inner + loopR, y: cmdRect.midY + inner))
            bars.move(to: NSPoint(x: cmdRect.midX - inner - loopR, y: cmdRect.midY - inner))
            bars.line(to: NSPoint(x: cmdRect.midX + inner + loopR, y: cmdRect.midY - inner))
            bars.stroke()

            let loopSpecs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (-1, 1, 0, 270),
                (1, 1, 270, 180),
                (1, -1, 180, 90),
                (-1, -1, 90, 0),
            ]
            for (sx, sy, startAngle, endAngle) in loopSpecs {
                let arc = NSBezierPath()
                arc.lineWidth = lineWidth
                arc.appendArc(
                    withCenter: NSPoint(
                        x: cmdRect.midX + sx * (inner + loopR),
                        y: cmdRect.midY + sy * (inner + loopR)
                    ),
                    radius: loopR,
                    startAngle: startAngle,
                    endAngle: endAngle,
                    clockwise: false
                )
                arc.stroke()
            }

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "KeyLens"
        return image
    }
}
