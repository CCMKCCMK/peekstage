// Real keyboard and mouse events for the demo, only while the demo's own apps are in front.
//   hands type "text" | move x y [seconds] | by dx dy [seconds] | click | where
//   hands into <pid> <button> <stage x> <stage y> <width> <height> [seconds]
//                        moves to a button of an app on the stage, by way of the picture
//   hands watch <pid>    ends the demo as soon as a person touches the mouse or the keyboard
import AppKit
let a = CommandLine.arguments, source = CGEventSource(stateID: .hidSystemState)
let touched = "/tmp/psdemo/touched"
func stopIfTouched() { if FileManager.default.fileExists(atPath: touched) { exit(3) } }
func safe() {
    stopIfTouched()
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    if !front.hasPrefix("local.demo.") && front != "local.peekstage" { print("stopped: \(front) is in front"); exit(3) }
}
func nap(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
func glide(_ dx: Double, _ dy: Double, _ seconds: Double) {
    let steps = max(1, Int(seconds * 60)); var last = 0.0, restX = 0.0, restY = 0.0
    for i in 1...steps {
        stopIfTouched()
        let t = Double(i) / Double(steps), k = t * t * (3 - 2 * t)
        // Like a mouse: whole steps, relative to where the pointer is now, wherever somebody has put it.
        let wantX = dx * (k - last) + restX, wantY = dy * (k - last) + restY, stepX = wantX.rounded(), stepY = wantY.rounded()
        restX = wantX - stepX; restY = wantY - stepY; last = k
        let here = CGEvent(source: nil)!.location, next = CGPoint(x: here.x + stepX, y: here.y + stepY)
        let e = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: next, mouseButton: .left)!
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(stepX)); e.setIntegerValueField(.mouseEventDeltaY, value: Int64(stepY))
        e.post(tap: .cghidEventTap); nap(1.0 / 60)
    }
}
func button(_ e: AXUIElement, _ name: String) -> CGRect? {
    func get(_ k: String) -> CFTypeRef? { var r: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &r); return r }
    if get("AXRole") as? String == "AXButton", get("AXTitle") as? String == name, let f = get("AXFrame") {
        var r = CGRect.zero; AXValueGetValue(f as! AXValue, .cgRect, &r); return r
    }
    for k in get("AXChildren") as? [AXUIElement] ?? [] { if let r = button(k, name) { return r } }
    return nil
}
switch a[1] {
case "type":
    for c in a[2] {
        safe()
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)!
            var u = Array(String(c).utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u)
            e.flags = []; e.post(tap: .cghidEventTap)
        }
        nap(c == " " ? 0.075 : 0.055)
    }
case "move", "by":
    let from = CGEvent(source: nil)!.location, x = Double(a[2])!, y = Double(a[3])!, seconds = a.count > 4 ? Double(a[4])! : 1
    let dx = a[1] == "by" ? x : x - from.x, dy = a[1] == "by" ? y : y - from.y
    glide(dx, dy, seconds)
case "into":
    let n = a[4...7].map { Double($0)! }, windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
    guard let r = button(AXUIElementCreateApplication(pid_t(a[2])!), a[3]),
          let w = windows.first(where: { $0["kCGWindowOwnerName"] as? String == "PeekStage" && $0["kCGWindowLayer"] as? Int == 0 }),
          let f = CGRect(dictionaryRepresentation: w["kCGWindowBounds"] as! CFDictionary) else { print("no button or no picture"); exit(5) }
    let high = f.width * n[3] / n[2], here = CGEvent(source: nil)!.location  // the picture without the title bar
    glide(f.minX + (r.midX - n[0]) / n[2] * f.width - here.x, f.maxY - high + (r.midY - n[1]) / n[3] * high - here.y, a.count > 8 ? Double(a[8])! : 1)
case "where":
    let p = CGEvent(source: nil)!.location; print(Int(p.x), Int(p.y))
case "watch":
    // Events of a person come from the hardware, without a sending process; the demo's own have one.
    let demo = pid_t(a[2])!, kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
    let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: kinds.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) }, callback: { _, type, event, info in
        // PeekStage's own jumps of the pointer have no counts of a mouse in them.
        let jump = type == .mouseMoved && event.getDoubleValueField(CGEventField(rawValue: 170)!) == 0 && event.getDoubleValueField(CGEventField(rawValue: 171)!) == 0
        if type.rawValue < 100, !jump, event.getIntegerValueField(.eventSourceUnixProcessID) == 0 {
            FileManager.default.createFile(atPath: touched, contents: Data("\(type.rawValue)".utf8))
            for app in NSWorkspace.shared.runningApplications where (app.bundleIdentifier ?? "").hasPrefix("local.demo.") { app.forceTerminate() }
            kill(info!.load(as: pid_t.self), SIGTERM); exit(0)
        }
        return Unmanaged.passUnretained(event)
    }, userInfo: { let p = UnsafeMutablePointer<pid_t>.allocate(capacity: 1); p.pointee = demo; return UnsafeMutableRawPointer(p) }())
    guard let tap else { print("no event tap"); exit(4) }
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes); print("watching"); fflush(stdout); CFRunLoopRun()
case "click":
    let p = CGEvent(source: nil)!.location
    for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!; e.setIntegerValueField(.mouseEventClickState, value: 1); e.post(tap: .cghidEventTap); nap(0.08) }
default: exit(2)
}
