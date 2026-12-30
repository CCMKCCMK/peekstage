// Watches the main display: prints every time a window of the named app is visible there.
import AppKit
let name = CommandLine.arguments[1], secs = Double(CommandLine.arguments[2])!, main = CGDisplayBounds(CGMainDisplayID())
var seen = 0, total = 0, samples = 0, first = "", front: [String: Int] = [:]; let t0 = CFAbsoluteTimeGetCurrent()
while CFAbsoluteTimeGetCurrent() - t0 < secs {
  samples += 1
  for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]] where w["kCGWindowOwnerName"] as? String == name && w["kCGWindowLayer"] as? Int == 0 {
    total += 1; let r = CGRect(dictionaryRepresentation: w["kCGWindowBounds"] as! CFDictionary)!
    if r.intersects(main), (w["kCGWindowAlpha"] as? Double ?? 1) > 0 { seen += 1; if first.isEmpty { first = String(format: "%.0f ms %@", (CFAbsoluteTimeGetCurrent() - t0) * 1000, "\(r)") } }
  }
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002)); if let f = NSWorkspace.shared.frontmostApplication?.localizedName { front[f, default: 0] += 1 }
}
print("watched \(name): \(samples) samples, visible \(total), on the main display \(seen) \(first); front: \(front.map { "\($0.key) \($0.value * 100 / samples)%" }.joined(separator: ", "))")
