// The stage: one extra display that only exists in software, and its place next to the real ones.
import AppKit

func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
}

/// English, or Chinese where the system is set to it.
func say(_ english: String, _ chinese: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? chinese : english
}

@MainActor
final class Stage {
    private(set) var id: CGDirectDisplayID = 0
    private var display: Any?
    private var placed = 0.0
    private var before = CGPoint.zero
    private var watchers: [Any] = []
    /// The viewer moves the pointer here on purpose; every other way in is an accident.
    var pointerIsInvited = false

    var bounds: CGRect { CGDisplayBounds(id) }
    var ready: Bool { id != 0 && !bounds.isEmpty }

    init() {
        display = PSCreateDisplay("PeekStage", Self.fittingSize(), &id) {
            NSLog("PeekStage: macOS took the display away")
            exit(1)
        }
        guard display != nil else { return }
        place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let w = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] in self?.pointerMoved(to: $0.cgEvent?.location) }) { watchers.append(w) }
    }

    /// The part of the built-in screen a full-screen window can use, so the picture fills it without bars.
    private static func fittingSize() -> CGSize {
        for s in NSScreen.screens where CGDisplayIsBuiltin(displayID(s)) != 0 {
            return CGSize(width: s.frame.width, height: ((s.frame.height - s.safeAreaInsets.top) / 2).rounded(.down) * 2)
        }
        return CGSize(width: 1512, height: 944)
    }

    static func displays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0, ids = [CGDirectDisplayID](repeating: 0, count: 32)
        CGGetOnlineDisplayList(32, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    /// The four places where a display touches `main` in a single point. The pointer then stops at
    /// every edge of the real screen as if there were no second one. macOS ignores a hot corner that
    /// touches another display, so corners in use come last, as do corners next to other displays.
    static func corners(main: CGRect, size: CGSize, others: [CGRect], hot: Set<String>) -> [(name: String, origin: CGPoint)] {
        let all = [("br", CGPoint(x: main.maxX, y: main.maxY)), ("bl", CGPoint(x: main.minX - size.width, y: main.maxY)),
                   ("tr", CGPoint(x: main.maxX, y: main.minY - size.height)), ("tl", CGPoint(x: main.minX - size.width, y: main.minY - size.height))]
        let free = all.filter { corner in
            let here = CGRect(origin: corner.1, size: size).insetBy(dx: -1, dy: -1)
            return !others.contains { $0.intersects(here) }
        }
        return (free.filter { !hot.contains($0.0) } + free.filter { hot.contains($0.0) }).map { (name: $0.0, origin: $0.1) }
    }

    private static func hotCorners() -> Set<String> {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        return Set(["br", "bl", "tr", "tl"].filter { (dock?.integer(forKey: "wvous-\($0)-corner") ?? 0) > 1 })
    }

    private func place() {
        guard ready else { return }
        let others = Self.displays().filter { $0 != id }
        guard let real = others.first(where: { CGDisplayIsMain($0) != 0 }) ?? others.first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? others.first else { return }
        let mirrored = CGDisplayIsInMirrorSet(id) != 0, isMain = CGDisplayIsMain(id) != 0
        let main = isMain ? CGRect(origin: .zero, size: CGDisplayBounds(real).size) : CGDisplayBounds(real)
        let corners = Self.corners(main: main, size: bounds.size, others: others.filter { $0 != real }.map(CGDisplayBounds), hot: Self.hotCorners())
        guard let corner = corners.first else { return }
        if !mirrored, !isMain, corners.contains(where: { $0.origin == bounds.origin }) { return }
        guard ProcessInfo.processInfo.systemUptime - placed > 2 else { return }  // macOS wants it elsewhere: do not insist
        placed = ProcessInfo.processInfo.systemUptime
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        if mirrored {
            CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
            others.forEach { CGConfigureDisplayMirrorOfDisplay(config, $0, kCGNullDirectDisplay) }
        }
        if isMain { CGConfigureDisplayOrigin(config, real, 0, 0) }
        CGConfigureDisplayOrigin(config, id, Int32(corner.origin.x), Int32(corner.origin.y))
        CGCompleteDisplayConfiguration(config, .forSession)
    }

    /// A push exactly into the shared corner can still slip through: put the pointer back.
    private func pointerMoved(to point: CGPoint?) {
        guard let p = point else { return }
        defer { before = p }
        guard !pointerIsInvited, bounds.contains(p), !bounds.contains(before),
              let home = Self.displays().first(where: { $0 != id && CGDisplayBounds($0).contains(before) }).map(CGDisplayBounds) else { return }
        let back = CGPoint(x: min(max(p.x, home.minX), home.maxX - 1), y: min(max(p.y, home.minY), home.maxY - 1))
        CGWarpMouseCursorPosition(back)
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}
