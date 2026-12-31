// The clean desktop of the demo: a plain backdrop, a caption and an editor somebody types in.
// The caption is read from the file given as the first argument.
import AppKit

final class Desk: NSObject, NSApplicationDelegate {
    let caption = NSTextField(labelWithString: ""), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 704, height: 441))
    var back: NSWindow!, editor: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.screens[0].frame
        back = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
        back.collectionBehavior = [.moveToActiveSpace]
        let v = NSView(frame: screen); v.wantsLayer = true
        let g = CAGradientLayer(); g.frame = v.bounds
        g.colors = [NSColor(red: 0.10, green: 0.12, blue: 0.20, alpha: 1).cgColor, NSColor(red: 0.20, green: 0.17, blue: 0.33, alpha: 1).cgColor]
        v.layer!.addSublayer(g)
        caption.font = .systemFont(ofSize: 38, weight: .semibold); caption.textColor = .white; caption.alignment = .center
        caption.frame = NSRect(x: 0, y: screen.height - 134, width: screen.width, height: 52)
        v.addSubview(caption)
        back.contentView = v
        back.orderFront(nil)
        editor = NSWindow(contentRect: NSRect(x: 36, y: 250, width: 704, height: 441), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        editor.title = "My report"
        editor.appearance = NSAppearance(named: .aqua)
        text.font = .systemFont(ofSize: 29); text.textContainerInset = NSSize(width: 26, height: 24)
        text.isAutomaticSpellingCorrectionEnabled = false; text.isContinuousSpellCheckingEnabled = false
        text.isAutomaticTextCompletionEnabled = false; text.inlinePredictionType = .no
        text.autoresizingMask = [.width, .height]
        editor.contentView = text
        editor.makeKeyAndOrderFront(nil)
        editor.makeFirstResponder(text)
        NSApp.activate(ignoringOtherApps: true)
        let file = CommandLine.arguments[1]
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let now = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
            if now == "quit" { NSApp.terminate(nil) }
            let shown = now.replacingOccurrences(of: "clear ", with: "")
            if self.caption.stringValue != shown {
                self.caption.stringValue = shown
                if now.hasPrefix("clear ") { self.text.string = "" }
            }
        }
    }
}
let desk = Desk()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = desk
NSApplication.shared.run()
