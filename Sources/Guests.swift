// The apps on the stage. Their windows are moved there, new ones follow, and none of them
// may take the front of the real screen by itself.
import AppKit
import ApplicationServices

struct Refusal: Error { let text: String; init(_ text: String) { self.text = text } }

@MainActor
final class Guests {
    private struct Moved { let window: AXUIElement; let frame: CGRect }
    private final class Guest {
        let app: NSRunningApplication
        let element: AXUIElement
        var observer: AXObserver?
        var moved: [Moved] = []
        var mayTakeFocus = false
        init(_ app: NSRunningApplication) { self.app = app; element = AXUIElementCreateApplication(app.processIdentifier) }
    }

    private let stage: Stage
    private var guests: [pid_t: Guest] = [:]
    /// Apps that come back to the stage when they are started again, with their right to the focus.
    private var returning: [String: Bool] = [:]
    private var lastOwn: NSRunningApplication?
    private(set) var focusKept = 0
    /// True while the user works on the stage through the viewer.
    var userIsHere: () -> Bool = { false }

    init(stage: Stage) {
        self.stage = stage
        lastOwn = NSWorkspace.shared.frontmostApplication
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ body: @escaping @MainActor (NSRunningApplication) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                MainActor.assumeIsolated { body(app) }
            }
        }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.activated($0) }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] in self?.guests[$0.processIdentifier] = nil }
        on(NSWorkspace.willLaunchApplicationNotification) { [weak self] in self?.welcomeBack($0) }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] in self?.welcomeBack($0) }
    }

    /// An app that belongs on the stage was started again, by a build script for example.
    private func welcomeBack(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let focus = returning[id], guests[app.processIdentifier] == nil else { return }
        app.hide()
        let guest = adopt(app, mayTakeFocus: focus)
        Task { await settle(guest) }
    }

    // MARK: commands

    /// Starts an app hidden, moves its windows and only then shows it, so nothing flashes up on the real screen.
    func open(_ name: String, documents: [URL], arguments: [String], mayTakeFocus: Bool) async throws -> [String: Any] {
        try needAccess()
        guard let url = Self.find(name) else { throw Refusal("No app called \"\(name)\" was found. Give its name, bundle id or path.") }
        let id = Bundle(url: url)?.bundleIdentifier
        if let id, let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first, guests[running.processIdentifier] == nil {
            throw Refusal("\(running.localizedName ?? name) is already running, so its windows may be the user's. Ask, then use: peekstage put \"\(name)\"")
        }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        how.hides = true
        how.addsToRecentItems = false
        how.arguments = arguments
        let app = documents.isEmpty ? try await NSWorkspace.shared.openApplication(at: url, configuration: how)
            : try await NSWorkspace.shared.open(documents, withApplicationAt: url, configuration: how)
        let guest = adopt(app, mayTakeFocus: mayTakeFocus)
        await settle(guest)
        if app.isTerminated { throw Refusal("\(name) ended right after it was started.") }
        return describe(guest)
    }

    /// Moves a running app over. With `title` only the windows whose title contains it, and later ones do not follow.
    func put(_ name: String, title: String?, mayTakeFocus: Bool) throws -> [String: Any] {
        try needAccess()
        let app = try running(name)
        if let title {
            let guest = guests[app.processIdentifier] ?? Guest(app)
            let chosen = windows(guest).filter { (Self.value($0, kAXTitleAttribute) as? String)?.localizedCaseInsensitiveContains(title) == true }
            if chosen.isEmpty { throw Refusal("\(name) has no window with \"\(title)\" in its title.") }
            chosen.forEach { move($0, of: guest) }
            guests[app.processIdentifier] = guest
            return describe(guest)
        }
        return describe(adopt(app, mayTakeFocus: mayTakeFocus))
    }

    func back(_ name: String?) throws -> [String] {
        try needAccess()
        let leaving: [Guest]
        if let name {
            if let id = returning.keys.first(where: { $0 == name || $0 == Self.find(name).flatMap(Bundle.init(url:))?.bundleIdentifier }),
               NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                returning[id] = nil  // it has quit and shall not come back here
                return []
            }
            let app = try running(name)
            guard let guest = guests[app.processIdentifier] else { throw Refusal("\(name) is not on the stage.") }
            leaving = [guest]
        } else {
            leaving = Array(guests.values)
            returning = [:]  // also apps that have quit since
        }
        for guest in leaving {
            guests[guest.app.processIdentifier] = nil
            if let id = guest.app.bundleIdentifier { returning[id] = nil }
            stopWatching(guest)
            let home = CGDisplayBounds(CGMainDisplayID())
            for window in windows(guest) where Self.frame(window).map({ stage.bounds.intersects($0) }) == true {
                if let old = guest.moved.first(where: { CFEqual($0.window, window) })?.frame { Self.set(window, old); continue }
                guard let size = Self.frame(window)?.size else { continue }
                Self.set(window, CGRect(x: home.midX - size.width / 2, y: max(home.midY - size.height / 2, home.minY + 40), width: size.width, height: size.height))
            }
        }
        return leaving.map { $0.app.localizedName ?? "?" }
    }

    var list: [[String: Any]] { guests.values.sorted { $0.app.processIdentifier < $1.app.processIdentifier }.map(describe) }

    // MARK: moving

    /// Waits for the first window of a hidden app, moves it and shows the app.
    private func settle(_ guest: Guest) async {
        for _ in 0..<500 where windows(guest).isEmpty && !guest.app.isTerminated { try? await Task.sleep(nanoseconds: 20_000_000) }
        gather(guest)
        guest.app.unhide()
        try? await Task.sleep(nanoseconds: 150_000_000)
        gather(guest)  // some apps restore their old place when they are shown
    }

    @discardableResult
    private func adopt(_ app: NSRunningApplication, mayTakeFocus: Bool) -> Guest {
        let guest = guests[app.processIdentifier] ?? Guest(app)
        guest.mayTakeFocus = mayTakeFocus
        guests[app.processIdentifier] = guest
        if let id = app.bundleIdentifier { returning[id] = mayTakeFocus }
        AXUIElementSetMessagingTimeout(guest.element, 2)
        watch(guest, tries: 40)
        gather(guest)
        return guest
    }

    private func gather(_ guest: Guest) { windows(guest).forEach { move($0, of: guest) } }

    private func move(_ window: AXUIElement, of guest: Guest) {
        guard stage.ready, let old = Self.frame(window), !stage.bounds.insetBy(dx: -1, dy: -1).contains(old) else { return }
        if Self.value(window, "AXFullScreen") as? Bool == true { return }
        let wasElsewhere = !stage.bounds.intersects(old)
        if wasElsewhere, !guest.moved.contains(where: { CFEqual($0.window, window) }) { guest.moved.append(Moved(window: window, frame: old)) }
        let room = stage.bounds.insetBy(dx: 16, dy: 16).offsetBy(dx: 0, dy: 12)  // below the menu bar
        let size = CGSize(width: min(old.width, room.width), height: min(old.height, room.height - 12))
        // Each further window a little lower, so that none hides another completely.
        let step = CGFloat(guests.values.reduce(0) { $0 + $1.moved.count } % 8) * 24
        let origin = CGPoint(x: min(room.minX + step, room.maxX - size.width), y: min(room.minY + 12 + step, room.maxY - size.height))
        Self.set(window, CGRect(origin: wasElsewhere ? origin : CGPoint(x: min(max(old.minX, room.minX), room.maxX - size.width), y: min(max(old.minY, room.minY), room.maxY - size.height)), size: size))
    }

    private func watch(_ guest: Guest, tries: Int) {
        guard guest.observer == nil, tries > 0, !guest.app.isTerminated else { return }
        var made: AXObserver?
        let heard: AXObserverCallback = { _, element, _, context in
            guard let context else { return }
            let guests = Unmanaged<Guests>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { guests.appeared(element) }
        }
        if AXObserverCreate(guest.app.processIdentifier, heard, &made) == .success, let made,
           AXObserverAddNotification(made, guest.element, kAXWindowCreatedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success {
            guest.observer = made
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
            gather(guest)
            return
        }
        // An app that is still starting does not answer yet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak guest] in if let guest { self?.watch(guest, tries: tries - 1) } }
    }

    private func stopWatching(_ guest: Guest) {
        guard let observer = guest.observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        guest.observer = nil
    }

    private func appeared(_ window: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, let guest = guests[pid] else { return }
        move(window, of: guest)
    }

    // MARK: focus

    /// An app on the stage came to the front. Unless the user did that, the app they were in gets the keyboard back.
    private func activated(_ app: NSRunningApplication) {
        welcomeBack(app)  // the news of its start may come later than this
        guard let guest = guests[app.processIdentifier] else { lastOwn = app; return }
        guard !guest.mayTakeFocus, !userIsHere(), !Self.userSwitched(), let own = lastOwn, !own.isTerminated else { return }
        focusKept += 1
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(own.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// A click (window, Dock) or a shortcut with Command just now.
    private static func userSwitched() -> Bool {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown) < 0.6
            || CGEventSource.flagsState(.hidSystemState).contains(.maskCommand)
            || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .flagsChanged) < 0.4
    }

    // MARK: helpers

    private func needAccess() throws {
        guard stage.ready else { throw Refusal("This version of macOS did not allow a virtual display.") }
        guard AXIsProcessTrusted() else { throw Refusal("PeekStage may not move windows yet. Run: peekstage setup") }
    }

    private func running(_ name: String) throws -> NSRunningApplication {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited && $0.processIdentifier != getpid() }
        if let pid = pid_t(name), let app = NSRunningApplication(processIdentifier: pid) { return app }
        let found = apps.filter { $0.bundleIdentifier == name || $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame || $0.bundleURL?.path == name
            || $0.bundleURL?.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }
        guard let app = found.first else { throw Refusal("No running app is called \"\(name)\".") }
        guard found.count == 1 else { throw Refusal("\(found.count) running apps are called \"\(name)\". Give the process id: \(found.map { String($0.processIdentifier) }.joined(separator: ", "))") }
        return app
    }

    private static func find(_ name: String) -> URL? {
        let files = FileManager.default
        if name.contains("/") { return files.fileExists(atPath: name) ? URL(fileURLWithPath: name).standardizedFileURL : nil }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
        let folders = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities"]
        return folders.map { "\($0)/\(name).app" }.first(where: files.fileExists).map { URL(fileURLWithPath: $0) }
    }

    private func windows(_ guest: Guest) -> [AXUIElement] {
        (Self.value(guest.element, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter { Self.frame($0) != nil }
    }

    private func describe(_ guest: Guest) -> [String: Any] {
        ["app": guest.app.localizedName ?? "?", "bundle_id": guest.app.bundleIdentifier ?? "", "pid": Int(guest.app.processIdentifier),
         "follows": guest.observer != nil,
         "windows": windows(guest).map { w -> [String: Any] in
            let f = Self.frame(w) ?? .zero
            return ["title": Self.value(w, kAXTitleAttribute) as? String ?? "", "x": Int(f.minX), "y": Int(f.minY), "width": Int(f.width), "height": Int(f.height), "on_stage": stage.bounds.contains(CGPoint(x: f.midX, y: f.midY))]
         }]
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
    private static func frame(_ window: AXUIElement) -> CGRect? {
        guard let p = value(window, kAXPositionAttribute), let s = value(window, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &origin)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }
    private static func set(_ window: AXUIElement, _ frame: CGRect) {
        var origin = frame.origin, size = frame.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return }
        // A size is limited by the screen a window is on, so it is set again after the move.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
    }
}
