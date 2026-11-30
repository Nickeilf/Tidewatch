import Darwin
import Foundation

enum CodexTerminal {
    /// Resolves the terminal at click time. A shared app-server can own locks for many terminals.
    static func writerPID(for link: URL) -> Int32? {
        let id = link.lastPathComponent
        guard ThreadLink.codex(id: id) == link else { return nil }
        let lock = "\(CodexThreads.locksDir)/\(id).lock"
        guard Liveness.isLockHeld(lock) else { return nil }
        let holders = Liveness.holderPids(of: lock)
        guard holders.count == 1, let pid = holders.first,
              TerminalFocus.hasTTY(pid),
              let command = commandLine(of: pid),
              isCLI(executable: command.executable, arguments: command.arguments),
              Liveness.isLockHeld(lock)
        else { return nil }
        return pid
    }

    static func isCLI(executable: String, arguments: [String]) -> Bool {
        let name = URL(fileURLWithPath: executable).lastPathComponent
        guard ["codex", "codex-aarch64-apple-darwin", "codex-x86_64-apple-darwin"].contains(name) else { return false }
        let options = arguments.dropFirst().prefix { $0 != "--" }
        let serverCommands = ["app-server", "exec-server", "mcp-server", "remote-control"]
        return !options.contains(where: serverCommands.contains)
    }

    private static func commandLine(of pid: Int32) -> (executable: String, arguments: [String])? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 else { return nil }
        return decodeCommandLine(bytes.prefix(size))
    }

    /// macOS returns argc, the executable path, NUL padding, argv, then the environment.
    static func decodeCommandLine(_ bytes: ArraySlice<UInt8>) -> (executable: String, arguments: [String])? {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return nil }
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let paths = bytes.dropFirst(countSize)
        guard count > 0, count < paths.count,
              let pathEnd = paths.firstIndex(of: 0), pathEnd > paths.startIndex
        else { return nil }
        let arguments = paths[paths.index(after: pathEnd)...].drop(while: { $0 == 0 })
            .split(separator: 0, maxSplits: count, omittingEmptySubsequences: false)
        guard arguments.count > count else { return nil }
        return (String(decoding: paths[..<pathEnd], as: UTF8.self),
                arguments.prefix(count).map { String(decoding: $0, as: UTF8.self) })
    }
}
