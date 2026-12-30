// The viewer: an ordinary window that shows the stage and lets you reach into it.
// The window server hands over each changed frame as an IOSurface, and that same
// surface becomes the layer's contents: no copy, no encoding, no drawing code.
// Nothing is captured while the window cannot be seen.
// Moving the pointer onto the picture moves the real pointer to the stage, so
// clicks, scrolling and typing are the system's own.
@preconcurrency import AppKit
@preconcurrency import ScreenCaptureKit
@preconcurrency import IOSurface

final class PictureView: NSView {
    let picture = CALayer()
    let border = CALayer()
    let pointer = CALayer()
    var pointerImage: NSImage?
    var hotSpot = CGPoint.zero
    var shown = CGSize.zero { didSet { if shown != oldValue { needsLayout = true } } }  // size of the display
    let message = NSTextField(wrappingLabelWithString: "")
    var onResize: () -> Void = {}
    var onClick: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer!.backgroundColor = NSColor(white: 0.22, alpha: 1).cgColor  // never mistaken for the picture
        picture.contentsGravity = .resizeAspect
        picture.isOpaque = true
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer!.addSublayer(picture)
        let still: [String: CAAction] = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull(), "borderColor": NSNull(), "borderWidth": NSNull()]
        border.actions = still
        border.borderWidth = 1
        border.borderColor = NSColor(white: 0.45, alpha: 1).cgColor
        pointer.actions = still.merging(["contents": NSNull()]) { a, _ in a }
        pointer.isHidden = true
        layer!.addSublayer(border)
        layer!.addSublayer(pointer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        picture.frame = pictureRect
        border.frame = pictureRect
        let size = message.sizeThatFits(NSSize(width: max(bounds.width - 40, 100), height: 400))
        message.frame = NSRect(x: 20, y: (bounds.height - size.height) / 2, width: bounds.width - 40, height: size.height)
        onResize()
    }
    override func mouseUp(with event: NSEvent) { onClick() }

    var pictureRect: CGRect {
        guard shown.width > 0 else { return bounds }
        let scale = min(bounds.width / shown.width, bounds.height / shown.height)
        let size = CGSize(width: shown.width * scale, height: shown.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// While the pointer is on the display shown here it is drawn in this window, at its
    /// normal size and without the delay of the captured picture. `at` is its place on that
    /// display, 0...1 from the top left corner, or nil when it is not there.
    func drawPointer(at: CGPoint?) {
        guard let at else { pointer.isHidden = true; return }
        if let cursor = NSCursor.currentSystem, cursor.image != pointerImage {
            pointerImage = cursor.image
            hotSpot = cursor.hotSpot
            pointer.bounds.size = cursor.image.size
            pointer.contents = cursor.image.layerContents(forContentsScale: window?.backingScaleFactor ?? 2)
        }
        let r = pictureRect, size = pointer.bounds.size
        pointer.position = CGPoint(x: r.minX + at.x * r.width - hotSpot.x + size.width / 2,
                                   y: r.maxY - at.y * r.height + hotSpot.y - size.height / 2)
        pointer.isHidden = false
    }

    func say(_ text: String) {
        message.stringValue = text
        if !text.isEmpty { picture.contents = nil }
        border.isHidden = !text.isEmpty
        needsLayout = true
    }
}

@MainActor
final class Viewer: NSObject, NSWindowDelegate, SCStreamDelegate, SCStreamOutput {
    struct Wanted: Equatable { var display: CGDirectDisplayID; var width: Int; var height: Int; var operated: Bool }

    let view = PictureView(frame: NSRect(x: 0, y: 0, width: 960, height: 540))
    let frames = DispatchQueue(label: "frames", qos: .userInteractive)
    let stage: Stage
    var window: NSWindow!
    var stream: SCStream?
    var running: Wanted?
    var busy = false
    var stoppedByUser = false
    var needsAccess = false
    var portal = Portal()
    var shield: NSPanel?
    var watchers: [Any] = []
    var viewOnly: Bool {
        get { UserDefaults.standard.bool(forKey: "viewOnly") }
        set { UserDefaults.standard.set(newValue, forKey: "viewOnly") }
    }
    // Without separate Spaces a full-screen window turns every other display black,
    // also the one shown here. The window then fills the desktop instead.
    // Only true once NSApplication exists, so it must not be read earlier.
    lazy var ownSpace = NSScreen.screensHaveSeparateSpaces
    var guardian: Timer?

    init(stage: Stage) {
        self.stage = stage
        super.init()
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "PeekStage"
        window.contentView = view
        window.backgroundColor = .black
        window.collectionBehavior = ownSpace ? [.fullScreenPrimary] : [.fullScreenNone]
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("main")
        // macOS ignores the mouse for a quarter of a second after each jump unless told otherwise.
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
        if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSetLocalEventsSuppressionInterval") {
            _ = unsafeBitCast(f, to: (@convention(c) (Double) -> Int32).self)(0)
        }
        view.onResize = { [weak self] in self?.settleSoon() }
        view.onClick = { [weak self] in self?.clicked() }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    var isOpen: Bool { window.isVisible }

    func show() {
        leaveStage()
        NSApp.setActivationPolicy(.regular)  // with a Dock icon as long as the window is open
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        settle()
    }

    func windowWillClose(_ note: Notification) {
        bringPointerBack()
        NSApp.setActivationPolicy(.accessory)
        settleSoon()
    }
    func windowDidChangeOcclusionState(_ note: Notification) {
        if !window.occlusionState.contains(.visible) { bringPointerBack() }
        settle()
    }
    func windowWillEnterFullScreen(_ note: Notification) { window.contentResizeIncrements = NSSize(width: 1, height: 1) }  // ends the fixed shape
    func windowDidExitFullScreen(_ note: Notification) { fitWindow() }

    // MARK: which display

    var target: NSScreen? { NSScreen.screens.first { displayID($0) == stage.id } }

    func leaveStage() {
        guard let target, let here = window.screen, displayID(here) == displayID(target),
              let other = NSScreen.screens.first(where: { $0 != target }) else { return }
        let area = other.visibleFrame, size = window.frame.size
        window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
    }

    @objc func screensChanged() { leaveStage(); settle() }

    // MARK: capture

    func wanted() -> Wanted? {
        guard !stoppedByUser, window.occlusionState.contains(.visible), let target else { return nil }
        let id = displayID(target)
        let full = CGDisplayCopyDisplayMode(id).map { CGSize(width: $0.pixelWidth, height: $0.pixelHeight) } ?? target.frame.size
        let room = view.convertToBacking(view.bounds).size
        // Never more pixels than the window shows, and never more than the display has.
        let scale = min(1, room.width / full.width, room.height / full.height)
        guard scale > 0 else { return nil }
        return Wanted(display: id, width: Int(full.width * scale) & ~1, height: Int(full.height * scale) & ~1,
                      operated: portal.inside)
    }

    /// Gives the window the shape of the display, so that its edges are the display's edges.
    func fitWindow() {
        guard let running else { return }
        let size = CGDisplayBounds(running.display).size
        view.shown = size
        guard !window.styleMask.contains(.fullScreen), window.contentAspectRatio != size else { return }
        window.contentAspectRatio = size
        let width = view.frame.width, top = window.frame.maxY
        window.setContentSize(NSSize(width: width, height: (width * size.height / size.width).rounded()))
        window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
    }

    /// macOS moves all windows away when the wallpaper is clicked, this window too. A panel
    /// just above the wallpaper of the operated display takes those clicks and does nothing.
    func placeShield() {
        guard let running, !viewOnly, window.screen.map(displayID) != running.display,
              let screen = NSScreen.screens.first(where: { displayID($0) == running.display }) else {
            shield?.orderOut(nil)
            return
        }
        let panel = shield ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.backgroundColor = NSColor(white: 0, alpha: 0.01)
            p.isOpaque = false
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = false
            shield = p
            return p
        }()
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    // MARK: pointer

    /// The picture and the two displays, or nil while there is nothing to operate.
    func places() -> (picture: CGRect, screen: CGRect, home: CGRect)? {
        guard !viewOnly, let running, let here = window.screen, displayID(here) != running.display else { return nil }
        let screen = CGDisplayBounds(running.display), room = window.convertToScreen(view.convert(view.pictureRect, to: nil))
        let top = CGDisplayBounds(CGMainDisplayID()).height  // AppKit counts from the bottom of the main display
        return (CGRect(x: room.minX, y: top - room.maxY, width: room.width, height: room.height),
                screen, CGDisplayBounds(displayID(here)))
    }

    /// Mouse movement is only watched while the picture is on screen.
    func watchPointer(_ on: Bool) {
        if on, watchers.isEmpty {
            let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            if let w = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] in self?.pointerMoved($0) }) { watchers.append(w) }
            if let w = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] in self?.pointerMoved($0); return $0 }) { watchers.append(w) }
        } else if !on {
            watchers.forEach(NSEvent.removeMonitor)
            watchers = []
        }
    }

    func pointerMoved(_ event: NSEvent) {
        guard let places = places(), let now = event.cgEvent?.location ?? CGEvent(source: nil)?.location else { return }
        // Another window may lie over the picture.
        let onPicture = !portal.inside && places.picture.contains(now)
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
        let raw = CGVector(dx: event.cgEvent?.getDoubleValueField(CGEventField(rawValue: 170)!) ?? 0,  // unaccelerated movement
                           dy: event.cgEvent?.getDoubleValueField(CGEventField(rawValue: 171)!) ?? 0)
        let was = portal.inside
        if let place = portal.moved(to: now, raw: raw, dragging: event.type != .mouseMoved,
                                    onPicture: onPicture, picture: places.picture, screen: places.screen, home: places.home) { warp(place) }
        if portal.inside { draw(places.picture) }
        if portal.inside != was { changedSides() }
    }

    func draw(_ picture: CGRect) {
        view.drawPointer(at: CGPoint(x: (portal.seen.x - picture.minX) / picture.width, y: (portal.seen.y - picture.minY) / picture.height))
        CATransaction.flush()  // show it with the next refresh, not one later
    }

    func changedSides() {
        stage.pointerIsInvited = portal.inside
        if !portal.inside { view.drawPointer(at: nil) }
        guardian?.invalidate()
        guardian = nil
        if portal.inside {
            // The pointer changes its shape without moving, for example over a text field.
            guardian = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.portal.inside, let places = self.places() { self.draw(places.picture) } }
            }
        }
        settle()
    }

    func bringPointerBack() {
        guard portal.inside, let places = places() else { return }
        warp(portal.leave(picture: places.picture, home: places.home))
        changedSides()
    }

    func warp(_ p: CGPoint) {
        CGWarpMouseCursorPosition(p)
        CGAssociateMouseAndMouseCursorPosition(1)  // otherwise the mouse is ignored for a quarter of a second
    }

    var pending: DispatchWorkItem?
    func settleSoon() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.settle() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    func settle() {
        guard !busy else { return }
        let goal = wanted()
        if goal == nil, target == nil { view.say(say("There is no stage right now.", "现在没有虚拟屏。")) }
        guard goal != running else { return }
        busy = true
        Task {
            var retry = false
            do { try await apply(goal) } catch {
                retry = true
                stream = nil
                running = nil
                needsAccess = !CGPreflightScreenCaptureAccess()
                view.say(needsAccess
                    ? say("PeekStage needs Screen Recording to show the stage.\nClick here, turn on PeekStage, then start it again.", "需要“录屏与系统录音”权限才能看到虚拟屏。\n点这里打开系统设置，打开 PeekStage，然后重新打开本应用。")
                    : say("No picture at the moment: ", "暂时读不到画面：") + error.localizedDescription)
            }
            busy = false
            watchPointer(running != nil)
            fitWindow()
            placeShield()
            if !retry { settle() } else if !needsAccess { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.settle() } }
        }
    }

    func apply(_ goal: Wanted?) async throws {
        if let stream, let goal, goal.display == running?.display {
            try await stream.updateConfiguration(configuration(goal))
            running = goal
            return
        }
        if let old = stream {
            stream = nil
            running = nil
            try? await old.stopCapture()
        }
        guard let goal else { return }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == goal.display }) else {
            throw NSError(domain: "PeekStage", code: 1, userInfo: [NSLocalizedDescriptionKey: say("The stage just went away.", "虚拟屏刚刚断开。")])
        }
        // Leaving this app out prevents an endless mirror if its window is moved there.
        let me = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let fresh = SCStream(filter: filter, configuration: configuration(goal), delegate: self)
        try fresh.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
        try await fresh.startCapture()
        stream = fresh
        running = goal
        needsAccess = false
        view.say("")
    }

    func configuration(_ goal: Wanted) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = goal.width
        c.height = goal.height
        c.minimumFrameInterval = CMTime(value: 1, timescale: goal.operated ? 60 : 30)
        c.queueDepth = 3
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.showsCursor = !goal.operated  // drawn by PictureView then
        c.capturesAudio = false
        return c
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, raw == SCFrameStatus.complete.rawValue,
              let pixels = sample.imageBuffer, let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { self.view.picture.contents = surface }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let byUser = (error as NSError).code == SCStreamError.Code.userStopped.rawValue
        DispatchQueue.main.async {
            guard stream === self.stream else { return }
            self.stream = nil
            self.running = nil
            self.stoppedByUser = byUser
            if byUser { self.view.say(say("Stopped. Click to go on.", "已停止。点一下继续。")) } else { self.settleSoon() }
        }
    }

    func clicked() {
        if needsAccess {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        stoppedByUser = false
        settle()
    }

    // MARK: menu

    @objc func toggleUse() { bringPointerBack(); viewOnly.toggle(); placeShield(); settle() }
}
