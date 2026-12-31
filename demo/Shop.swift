// The app under test: a small order form.
import AppKit

final class Shop: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let name = NSTextField(string: ""), cups = NSTextField(labelWithString: "0"), done = NSTextField(labelWithString: " ")
    var count = 0 { didSet { cups.stringValue = "\(count)" } }
    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Coffee Shop (app under test)"
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(red: 1, green: 0.95, blue: 0.86, alpha: 1)
        func big(_ f: NSTextField, _ size: CGFloat) -> NSTextField { f.font = .systemFont(ofSize: size, weight: .medium); return f }
        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action); b.controlSize = .large; b.font = .systemFont(ofSize: 30)
            if #available(macOS 26, *) { b.controlSize = .extraLarge }; return b
        }
        name.placeholderString = "Your name"
        name.setAccessibilityLabel("Name")
        _ = big(name, 34); name.widthAnchor.constraint(equalToConstant: 540).isActive = true
        let row = NSStackView(views: [button("Less", #selector(less)), big(cups, 62), button("More", #selector(more))]); row.spacing = 24
        done.textColor = NSColor(red: 0.1, green: 0.5, blue: 0.25, alpha: 1)
        let all = NSStackView(views: [big(NSTextField(labelWithString: "How many cups?"), 46), name, row, button("Order", #selector(order)), big(done, 40)])
        all.orientation = .vertical; all.spacing = 26
        all.edgeInsets = NSEdgeInsets(top: 22, left: 20, bottom: 18, right: 20)
        window.contentView = all
        let s = NSScreen.screens[0].frame
        window.setFrameOrigin(NSPoint(x: s.midX - 430, y: 225))
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(name)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func less() { count = max(0, count - 1) }
    @objc func more() { count += 1 }
    @objc func order() { done.stringValue = "\(count) cup\(count == 1 ? "" : "s") for \(name.stringValue.isEmpty ? "nobody" : name.stringValue) ✓" }
}
let shop = Shop()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = shop
NSApplication.shared.run()
