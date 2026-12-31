// PeekStage: a second screen for your agent, and a window for you to look in.
import AppKit
import ScreenCaptureKit
import ServiceManagement

@MainActor
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let server = ControlServer()
    var stage: Stage!
    var guests: Guests!
    var viewer: Viewer!
    var item: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        guard server.start({ [weak self] in await self?.answer($0) ?? ["ok": false] }) else { exit(0) }  // one is enough
        stage = Stage()
        guests = Guests(stage: stage)
        viewer = Viewer(stage: stage)
        guests.userIsHere = { [weak self] in self?.stage.pointerIsInvited == true }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: stage.ready ? "theatermasks" : "exclamationmark.triangle", accessibilityDescription: "PeekStage")
        item.menu = NSMenu()
        item.menu?.delegate = self
        buildMainMenu()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { viewer?.show(); return false }
    func applicationWillTerminate(_ note: Notification) {
        viewer?.bringPointerBack()
        _ = try? guests?.back(nil)
    }

    // MARK: commands

    func answer(_ words: [String]) async -> [String: Any] {
        guard stage != nil else { return ["ok": false, "error": "PeekStage is still starting."] }
        do { return try await perform(words).merging(["ok": true]) { a, _ in a } } catch {
            return ["ok": false, "error": (error as? Refusal)?.text ?? error.localizedDescription]
        }
    }

    private func perform(_ words: [String]) async throws -> [String: Any] {
        var rest = Array(words.dropFirst()), after: [String] = []
        if let i = rest.firstIndex(of: "--") { after = Array(rest[(i + 1)...]); rest = Array(rest[..<i]) }
        let focus = rest.contains("--allow-focus")
        rest.removeAll { $0 == "--allow-focus" }
        var title: String?
        if let i = rest.firstIndex(of: "--title") {
            guard i + 1 < rest.count else { throw Refusal("--title needs a text.") }
            title = rest[i + 1]
            rest.removeSubrange(i...(i + 1))
        }
        if let unknown = rest.first(where: { $0.hasPrefix("--") }) { throw Refusal("Unknown option \(unknown).") }
        func name() throws -> String {
            guard let first = rest.first else { throw Refusal("Which app? Give a name, a bundle id or a path.") }
            return first
        }
        switch words.first {
        case "on", "status": return status
        case "off": return ["running": false]
        case "open":
            let files = rest.dropFirst().map { URL(fileURLWithPath: $0) }
            if let missing = files.first(where: { !FileManager.default.fileExists(atPath: $0.path) }) { throw Refusal("There is no file \(missing.path).") }
            return try await guests.open(name(), documents: files, arguments: after, mayTakeFocus: focus)
        case "put": return try guests.put(name(), title: title, mayTakeFocus: focus)
        case "back": return ["back": try guests.back(rest.first)]
        case "view":
            guard rest.isEmpty || rest == ["close"] else { throw Refusal("Only: peekstage view, peekstage view close") }
            if rest.isEmpty { viewer.show() } else { viewer.window.close() }
            return [:]
        case "login":
            guard rest == ["on"] || rest == ["off"] else { throw Refusal("Only: peekstage login on, peekstage login off") }
            return try login(rest == ["on"])
        case "setup": return setup()
        case "shot": return try await shot(to: name())
        default: throw Refusal("Unknown command.")
        }
    }

    private var status: [String: Any] {
        let b = stage.bounds
        var missing: [String] = []
        if !AXIsProcessTrusted() { missing.append("Accessibility") }
        if !CGPreflightScreenCaptureAccess() { missing.append("Screen Recording") }
        var value: [String: Any] = ["running": true, "apps": guests.list, "missing_permissions": missing, "viewer_open": viewer.isOpen, "at_login": SMAppService.mainApp.status == .enabled, "focus_kept": guests.focusKept]
        value["stage"] = stage.ready ? ["display_id": Int(stage.id), "x": Int(b.minX), "y": Int(b.minY), "width": Int(b.width), "height": Int(b.height)] : NSNull()
        if !stage.ready { value["error"] = "This version of macOS did not allow a virtual display." }
        return value
    }

    /// Only asks: the switches are for the person at the Mac.
    private func setup() -> [String: Any] {
        let access = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        let picture = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        return ["accessibility": access, "screen_recording": picture,
                "next": access && picture ? "Nothing, all set." : "The person at this Mac turns on PeekStage in System Settings > Privacy & Security, under Accessibility and under Screen & System Audio Recording. Then run: peekstage off; peekstage on"]
    }

    private func shot(to path: String) async throws -> [String: Any] {
        guard stage.ready else { throw Refusal("There is no stage.") }
        guard CGPreflightScreenCaptureAccess() else { throw Refusal("PeekStage may not take pictures yet. Run: peekstage setup") }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == stage.id }) else { throw Refusal("macOS does not show the stage to PeekStage.") }
        let how = SCStreamConfiguration()
        how.width = Int(stage.bounds.width)
        how.height = Int(stage.bounds.height)
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: how)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Refusal("The picture could not be written.") }
        try png.write(to: URL(fileURLWithPath: path))
        return ["file": path, "width": image.width, "height": image.height, "x": Int(stage.bounds.minX), "y": Int(stage.bounds.minY)]
    }

    // MARK: menus

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, target: AnyObject? = nil, on: Bool = false) {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = target ?? self
            i.state = on ? .on : .off
        }
        guard stage.ready else {
            add(say("This version of macOS does not allow a virtual display", "这个版本的 macOS 不让创建虚拟屏"), nil)
            add(say("Quit", "退出"), #selector(NSApplication.terminate(_:)), target: NSApp)
            return
        }
        add(say("Show the stage", "查看虚拟屏"), #selector(look))
        add(say("Reach in with the mouse", "鼠标移入画面时操作虚拟屏"), #selector(Viewer.toggleUse), target: viewer, on: !viewer.viewOnly)
        menu.addItem(.separator())
        let names = guests.list.compactMap { $0["app"] as? String }
        add(names.isEmpty ? say("No apps on the stage", "虚拟屏上没有 App") : say("On the stage: ", "在虚拟屏上：") + names.joined(separator: ", "), nil)
        if !names.isEmpty { add(say("Bring all windows back", "把窗口都拿回来"), #selector(bringBack)) }
        menu.addItem(.separator())
        if !AXIsProcessTrusted() || !CGPreflightScreenCaptureAccess() { add(say("Allow PeekStage…", "授权 PeekStage…"), #selector(allow)) }
        add(say("Open at Login", "登录时打开"), #selector(atLogin), on: SMAppService.mainApp.status == .enabled)
        add(say("Remove the stage and quit", "关掉虚拟屏并退出"), #selector(NSApplication.terminate(_:)), target: NSApp)
    }
    @objc func look() { viewer.show() }
    @objc func bringBack() { _ = try? guests.back(nil) }
    @objc func allow() { _ = setup() }
    @objc func atLogin() {
        do { _ = try login(SMAppService.mainApp.status != .enabled) } catch { SMAppService.openSystemSettingsLoginItems() }
    }
    private func login(_ on: Bool) throws -> [String: Any] {
        let me = SMAppService.mainApp
        if on, me.status != .enabled { try me.register() }
        if !on, me.status == .enabled { try me.unregister() }
        guard me.status != .requiresApproval else { throw Refusal("macOS wants the person at this Mac to allow it: System Settings > General > Login Items.") }
        return ["at_login": me.status == .enabled]
    }

    private func buildMainMenu() {
        let bar = NSMenu()
        func add(_ menu: NSMenu) { let i = NSMenuItem(); i.submenu = menu; bar.addItem(i) }
        let app = NSMenu()
        app.addItem(withTitle: say("Hide PeekStage", "隐藏 PeekStage"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: say("Close the window", "关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: say("Remove the stage and quit", "关掉虚拟屏并退出"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        add(app)
        let win = NSMenu(title: say("Window", "窗口"))
        win.addItem(withTitle: say("Minimize", "最小化"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let full = win.addItem(withTitle: say("Full Screen", "全屏"), action: viewer.ownSpace ? #selector(NSWindow.toggleFullScreen(_:)) : #selector(NSWindow.performZoom(_:)), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]
        add(win)
        NSApp.mainMenu = bar
        NSApp.windowsMenu = win
    }
}

let words = Array(CommandLine.arguments.dropFirst())
if words.first == "cli" { exit(runCommand(Array(words.dropFirst()))) }
let delegate = MainActor.assumeIsolated { App() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
