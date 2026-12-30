// Pushy: the kind of app nobody wants on their screen. It opens a window in the middle,
// two seconds later another one, and one second after that it pushes itself to the front.
import AppKit
final class Pushy: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    func show(_ title: String) {
        let w = NSWindow(contentRect: NSRect(x: 400, y: 300, width: 480, height: 320), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = title
        w.contentView = NSTextField(labelWithString: "\n   " + title)
        w.isReleasedWhenClosed = false
        w.orderFront(nil)
        windows.append(w)
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        show("Pushy")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.show("Look at me!") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NSApp.activate(ignoringOtherApps: true); self.windows.last?.makeKeyAndOrderFront(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { NSApp.terminate(nil) }
    }
}
let pushy = Pushy()
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.delegate = pushy
NSApplication.shared.run()
