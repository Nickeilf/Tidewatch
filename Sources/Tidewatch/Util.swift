import AppKit
import Foundation
import SQLite3
import SwiftUI

// MARK: - Colors from the design

/// Every colour has a light and a dark value and follows the system appearance.
enum Theme {
    static let surface = Color.adaptive(light: 0xF4F4F6, dark: 0x1C1C1F)
    static let panel = Color.adaptive(light: 0xFFFFFF, dark: 0x242428)
    static let control = Color.adaptive(light: 0xE6E6EA, dark: 0x2A2A2E)
    static let controlOn = Color.adaptive(light: 0xFFFFFF, dark: 0x45454C)
    static let hairline = Color.adaptive(light: 0xE0E0E5, dark: 0x2E2E33)
    static let track = Color.adaptive(light: 0xE4E4E9, dark: 0x3A3A40)
    static let trackUnused = Color.adaptive(light: 0xCDCDD3, dark: 0x5A5A62)
    static let text = Color.adaptive(light: 0x1D1D1F, dark: 0xF2F2F4)
    static let textLabel = Color.adaptive(light: 0x3C3C43, dark: 0xC8C8CE)
    static let textTab = Color.adaptive(light: 0x5C5C64, dark: 0xB4B4BC)
    static let textSecondary = Color.adaptive(light: 0x66666E, dark: 0xA1A1AA)
    static let textMuted = Color.adaptive(light: 0x86868E, dark: 0x8E8E96)
    static let green = Color.adaptive(light: 0x20A857, dark: 0x5BD68C)
    static let amber = Color.adaptive(light: 0xE09B1F, dark: 0xF5B544)
    static let amberText = Color.adaptive(light: 0xB87400, dark: 0xF5B544)
    static let amberRow = Color.adaptive(light: 0xFFF5DD, dark: 0x2A2517)
    static let red = Color.adaptive(light: 0xE5543F, dark: 0xFF7A6B)
    static let redText = Color.adaptive(light: 0xD03F2C, dark: 0xFF9A8E)
    static let redBorder = Color.adaptive(light: 0xF0C2BB, dark: 0x6B3A34)
    static let hover = Color.adaptive(light: 0x000000, dark: 0xFFFFFF).opacity(0.04)
    /// The popover background as an AppKit colour, for the window behind the SwiftUI content.
    static let surfaceNS = NSColor.adaptive(light: 0xF4F4F6, dark: 0x1C1C1F)
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// Resolves to `light` or `dark` with the appearance it is drawn in.
    static func adaptive(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        }
    }
}

extension Color {
    static func adaptive(light: UInt32, dark: UInt32) -> Color { Color(nsColor: .adaptive(light: light, dark: dark)) }

    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

// MARK: - Paths

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// Tidewatch's own data (history, Claude status line cache): `~/.tidewatch`, or `$TIDEWATCH_HOME` if set.
    /// Under XCTest it is always a throwaway folder in the temp directory, so tests can never read or overwrite
    /// the real data, whatever they do.
    static let dataDir: String = {
        if isTesting { return NSTemporaryDirectory() + "tidewatch-tests-\(getpid())/data" }
        if let custom = ProcessInfo.processInfo.environment["TIDEWATCH_HOME"], !custom.isEmpty { return expand(custom) }
        return home + "/.tidewatch"
    }()

    static let isTesting = NSClassFromString("XCTestCase") != nil

    static func expand(_ p: String) -> String { p.hasPrefix("~") ? home + p.dropFirst() : p }

    /// GUI apps start with a minimal PATH, so look in the usual install locations.
    static let searchDirs = [
        "~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "~/.npm-global/bin", "~/.bun/bin", "/usr/bin",
    ].map(expand)

    static func executable(_ name: String) -> String? {
        for dir in searchDirs {
            let p = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    static var childEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (searchDirs + [env["PATH"] ?? ""]).joined(separator: ":")
        return env
    }

    static func modDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }
}

// MARK: - Running child processes

enum Shell {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Runs a command and returns stdout. Writes `input` to stdin, then keeps reading
    /// until `until` matches the output so far (then stops the process), the process exits, or the timeout.
    /// `withErrors` adds stderr to the result, for commands that explain a failure there.
    static func run(_ exe: String, _ args: [String], input: String? = nil, withErrors: Bool = false,
                    timeout: TimeInterval = 30, until: ((String) -> Bool)? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                p.environment = Paths.childEnvironment
                p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
                let out = Pipe(), inp = Pipe()
                p.standardOutput = out
                if withErrors { p.standardError = out } else { p.standardError = FileHandle.nullDevice }
                p.standardInput = inp
                do { try p.run() } catch {
                    cont.resume(throwing: Failure(description: L.f("Could not start %@", URL(fileURLWithPath: exe).lastPathComponent)))
                    return
                }
                if let input { inp.fileHandleForWriting.write(Data(input.utf8)) }
                // Reads below block, so a watchdog ends a silent process at the deadline (EOF unblocks the loop).
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }

                var data = Data()
                let deadline = Date().addingTimeInterval(timeout)
                let reader = out.fileHandleForReading
                var matched = false
                while Date() < deadline {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break } // EOF
                    data.append(chunk)
                    if let until, until(String(decoding: data, as: UTF8.self)) { matched = true; break }
                }
                try? inp.fileHandleForWriting.close()
                if p.isRunning { p.terminate() }
                let text = String(decoding: data, as: UTF8.self)
                if until != nil && !matched {
                    cont.resume(throwing: Failure(description: L.f("%@ did not respond", URL(fileURLWithPath: exe).lastPathComponent)))
                } else {
                    cont.resume(returning: text)
                }
            }
        }
    }
}

// MARK: - Reading large log files

enum FileTail {
    /// Last `bytes` of a file, split into complete lines.
    static func lines(_ path: String, bytes: Int = 256 * 1024) -> [String] {
        guard let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? h.seek(toOffset: start)
        let data = (try? h.readToEnd()) ?? Data()
        var parts = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
        if start > 0, !parts.isEmpty { parts.removeFirst() } // partial first line
        return parts.map(String.init)
    }

    /// For each type, the last line in the first `before` bytes of a JSONL file whose top-level
    /// `payload.type` (or `type`) is that type, oldest first. It searches the raw bytes and parses only
    /// the lines that match, so it stays cheap on files of many megabytes. Text quoted inside other
    /// lines is escaped (`\"type\"`), so it is not mistaken for a match; any match is still checked.
    static func lastLines(_ path: String, types: [String], before: UInt64) -> [String] {
        guard before > 0, let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        guard let data = try? h.read(upToCount: Int(before)), !data.isEmpty else { return [] }
        let newline = Data("\n".utf8)
        var found: [(offset: Int, line: String)] = []
        for type in types {
            let needle = Data("\"type\":\"\(type)\"".utf8)
            var end = data.endIndex
            while let hit = data.range(of: needle, options: .backwards, in: data.startIndex..<end) {
                let start = data.range(of: newline, options: .backwards, in: data.startIndex..<hit.lowerBound)?.upperBound ?? data.startIndex
                guard let stop = data.range(of: newline, in: hit.upperBound..<data.endIndex)?.lowerBound else {
                    end = start; continue   // a partial last line
                }
                let line = String(decoding: data[start..<stop], as: UTF8.self)
                if let o = json(line), ((o["payload"] as? [String: Any])?["type"] as? String ?? o["type"] as? String) == type {
                    found.append((start, line)); break
                }
                end = hit.lowerBound
            }
        }
        return found.sorted { $0.offset < $1.offset }.map(\.line)
    }

    static func firstLine(_ path: String, maxBytes: Int = 64 * 1024) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let data = (try? h.read(upToCount: maxBytes)) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").first.map(String.init)
    }

    static func json(_ line: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
    }
}

// MARK: - Read-only SQLite

enum SQLiteReader {
    /// Runs a query and returns rows as column-name → string maps.
    /// Opens the live database read-only; if that fails (e.g. WAL locking), queries a temporary copy.
    static func query(_ path: String, _ sql: String) -> [[String: String]] {
        if let rows = run(path, sql) { return rows }
        let tmp = NSTemporaryDirectory() + "tidewatch-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        let base = tmp + "/db.sqlite"
        for suffix in ["", "-wal", "-shm"] where FileManager.default.fileExists(atPath: path + suffix) {
            try? FileManager.default.copyItem(atPath: path + suffix, toPath: base + suffix)
        }
        // The copy is ours, so open it read-write: a WAL database can't be opened read-only without its -shm file.
        return run(base, sql, flags: SQLITE_OPEN_READWRITE) ?? []
    }

    private static func run(_ path: String, _ sql: String, flags: Int32 = SQLITE_OPEN_READONLY) -> [[String: String]]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            sqlite3_close(db); return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        var rows: [[String: String]] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { return nil }
            var row: [String: String] = [:]
            for i in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, i))
                if let c = sqlite3_column_text(stmt, i) { row[name] = String(cString: c) }
            }
            rows.append(row)
        }
        return rows
    }
}

// MARK: - Dates and text

enum Fmt {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    static func parseISO(_ s: String?) -> Date? {
        guard let s else { return nil }
        if let d = iso.date(from: s) ?? isoPlain.date(from: s) { return d }
        // SQLite style: "2026-11-27 23:30:08.44006+00:00"
        var t = s.replacingOccurrences(of: " ", with: "T")
        if let r = t.range(of: #"\.\d+"#, options: .regularExpression) { t.removeSubrange(r) }
        return isoPlain.date(from: t)
    }

    /// "12m", "1h05m", "3d"
    static func short(_ interval: TimeInterval) -> String {
        let m = max(0, Int(interval / 60))
        if m < 60 { return "\(m)m" }
        if m < 60 * 24 { return String(format: "%dh%02dm", m / 60, m % 60) }
        return "\(m / 1440)d"
    }

    /// Reset time shown relative when soon, otherwise as weekday + time.
    static func reset(_ date: Date?) -> String {
        guard let date else { return "" }
        let left = date.timeIntervalSinceNow
        if left <= 0 { return L.t("Reset") }
        if left < 24 * 3600 { return L.f("resets in %@", short(left)) }
        let f = DateFormatter()
        f.locale = L.locale
        f.setLocalizedDateFormatFromTemplate("EEEHHmm")
        return L.f("resets %@", f.string(from: date))
    }

    static func oneLine(_ s: String, max: Int = 120) -> String {
        let line = s.split(whereSeparator: \.isNewline).first.map(String.init) ?? s
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count > max ? String(trimmed.prefix(max)) + "…" : trimmed
    }

    /// Shortens a path relative to the working directory or home.
    static func path(_ p: String, cwd: String?) -> String {
        if let cwd, p.hasPrefix(cwd + "/") { return String(p.dropFirst(cwd.count + 1)) }
        if p.hasPrefix(Paths.home) { return "~" + p.dropFirst(Paths.home.count) }
        return p
    }
}

// MARK: - Is an agent still there?

/// Logs keep saying "running" or "waiting" after an agent is closed. Codex and the agy CLI hold a lock file
/// per open thread, so whether anyone still holds it tells whether the thread is really alive.
enum Liveness {
    /// True if a live process holds a flock on the file. Probes with a shared, non-blocking lock and releases it at once.
    static func isLockHeld(_ path: String) -> Bool {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if flock(fd, LOCK_SH | LOCK_NB) == 0 {
            flock(fd, LOCK_UN)
            return false
        }
        return errno == EWOULDBLOCK
    }

    /// Ids of the processes that have the file open.
    static func holderPids(of path: String) -> [Int32] {
        run("/usr/sbin/lsof", ["-t", path]).split(separator: "\n").compactMap { Int32($0) }
    }

    /// Command lines of the processes that have the file open.
    static func holders(of path: String) -> [String] {
        let pids = holderPids(of: path)
        guard !pids.isEmpty else { return [] }
        return run("/bin/ps", ["-o", "command=", "-p", pids.map(String.init).joined(separator: ",")])
            .split(separator: "\n").map(String.init)
    }

    struct Proc { let pid: String; let started: Date; let command: String }

    /// All running processes with their start time (one `ps` call).
    static func processes() -> [Proc] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return run("/bin/ps", ["-axo", "pid=,lstart=,command="]).split(separator: "\n").compactMap { raw in
            // "  123 Fri Nov 28 01:58:00 2026 /path/to/cmd args"
            let parts = raw.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 7, let date = f.date(from: parts[1...5].joined(separator: " ")) else { return nil }
            return Proc(pid: parts[0], started: date, command: parts[6...].joined(separator: " "))
        }
    }

    /// The working directory of a process.
    static func cwd(of pid: String) -> String? {
        run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pid, "-Fn"])
            .split(separator: "\n").first { $0.hasPrefix("n") }.map { String($0.dropFirst()) }
    }

    private static func run(_ exe: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
