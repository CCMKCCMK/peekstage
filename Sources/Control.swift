// The `peekstage` command and the running app talk over a socket only this user can open:
// one line of JSON there, one line back. So the permissions belong to the app alone, and
// terminals and agents need none.
import AppKit

let bundleID = "local.peekstage"
private let folder = NSHomeDirectory() + "/Library/Application Support/PeekStage"
private let socketPath = folder + "/control"

private func address() -> sockaddr_un {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &a.sun_path) { room in socketPath.utf8.prefix(room.count - 1).enumerated().forEach { room[$0.offset] = $0.element } }
    return a
}
private func withAddress<T>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    var a = address()
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
}
private func line(_ value: [String: Any]) -> Data {
    ((try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{\"ok\":false}".utf8)) + Data("\n".utf8)
}
private func readLine(_ fd: Int32) -> Data {
    var all = Data(), part = [UInt8](repeating: 0, count: 65536)
    while !all.contains(10), all.count < 1 << 20 {
        let n = read(fd, &part, part.count)
        if n <= 0 { break }
        all.append(contentsOf: part.prefix(n))
    }
    return all
}
private func send(_ fd: Int32, _ data: Data) {
    data.withUnsafeBytes { raw in
        var at = 0
        while at < raw.count { let n = write(fd, raw.baseAddress! + at, raw.count - at); if n <= 0 { return }; at += n }
    }
}

final class ControlServer {
    private var source: DispatchSourceRead?

    /// False when another PeekStage already answers.
    func start(_ answer: @escaping @MainActor ([String]) async -> [String: Any]) -> Bool {
        signal(SIGPIPE, SIG_IGN)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(probe) }
        if withAddress({ connect(probe, $0, $1) }) == 0 { return false }
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        let mask = umask(0o177)
        let bound = withAddress { bind(fd, $0, $1) }
        umask(mask)
        guard bound == 0, listen(fd, 8) == 0 else { return true }
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global())
        s.setEventHandler {
            let peer = accept(fd, nil, nil)
            guard peer >= 0 else { return }
            DispatchQueue.global().async {
                let words = (try? JSONSerialization.jsonObject(with: readLine(peer))) as? [String: Any]
                let arguments = words?["arguments"] as? [String] ?? []
                Task { @MainActor in
                    let reply = line(await answer(arguments))
                    send(peer, reply)
                    close(peer)
                    if arguments.first == "off" { NSApp.terminate(nil) }
                }
            }
        }
        s.resume()
        source = s
        return true
    }
}

let help = """
PeekStage: a second screen for your agent, and a window for you to look in.

  peekstage on                      add the stage (starts the app)
  peekstage open <app> [files]      start an app on the stage, without a flash on your screen
      [-- arguments]                give the app these arguments
  peekstage put <app>               move a running app there; its new windows follow
      [--title <text>]              only the windows with this text in their title
  peekstage back [<app>]            bring its windows back, or everybody's
  peekstage shot <file.png>         picture of the stage, one pixel per point
  peekstage view [close]            open (or close) the window that shows the stage
  peekstage status                  where the stage is, who is on it, what is not allowed yet
  peekstage login on|off            start by itself when you sign in to this Mac
  peekstage setup                   ask macOS for the two permissions
  peekstage off                     bring everything back and remove the stage

<app> is a name, a bundle id, a path or (for put and back) a process id.
open and put take --allow-focus for an app that has to be in front.
Every answer is one line of JSON with "ok"; a failure also ends with exit code 1.
"""

func runCommand(_ words: [String]) -> Int32 {
    guard let first = words.first, !["help", "--help", "-h"].contains(first) else { print(help); return 0 }
    // A mistyped command must not start the app.
    guard ["on", "open", "put", "back", "shot", "view", "status", "login", "setup", "off"].contains(first) else {
        FileHandle.standardError.write(Data("Unknown command \"\(first)\".\n\n\(help)\n".utf8)); return 2
    }
    func call() -> Data? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        guard withAddress({ connect(fd, $0, $1) }) == 0 else { return nil }
        // Paths are meant from here, not from where the app runs.
        let here = FileManager.default.currentDirectoryPath
        var plain = false
        let arguments = words.enumerated().map { i, word -> String in
            if word == "--" { plain = true }
            let isPath = !plain && !word.hasPrefix("/") && !word.hasPrefix("-") && (first == "shot" ? i == 1 : first == "open" && i > 0 && (word.contains("/") || i > 1))
            return isPath ? URL(fileURLWithPath: (word as NSString).expandingTildeInPath, relativeTo: URL(fileURLWithPath: here)).standardizedFileURL.path : word
        }
        send(fd, line(["arguments": arguments]))
        return readLine(fd)
    }
    var reply = call()
    if reply == nil {
        if first == "off" || first == "status" { print("{\"ok\":true,\"running\":false}"); return 0 }
        let start = Process()
        start.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        start.arguments = ["-g", Bundle.main.bundlePath]
        try? start.run()
        start.waitUntilExit()
        for _ in 0..<100 where reply == nil { usleep(100_000); reply = call() }
    }
    guard let reply, let value = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] else {
        print("{\"ok\":false,\"error\":\"PeekStage did not answer. Is somebody signed in at this Mac?\"}"); return 1
    }
    FileHandle.standardOutput.write(reply)
    return value["ok"] as? Bool == true ? 0 : 1
}
