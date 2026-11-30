import AppKit
import Darwin

/// Brings forward the terminal tab that runs a process: finds the process's tty, then asks Terminal or
/// iTerm2 to select the tab on that tty. Any other host (Ghostty, VS Code, an app's own terminal pane)
/// is brought forward as a whole.
enum TerminalFocus {
    static let terminalBundleID = "com.apple.Terminal"
    static let iTermBundleID = "com.googlecode.iterm2"

    /// What to try for one process, in order.
    enum Step: Equatable {
        /// Select the tab on the process's tty with this terminal's script.
        case script(String)
        /// Bring forward the app the process runs under.
        case activateHost
    }

    /// Scripts run only for the terminal that hosts the process, so a session in another app never makes
    /// macOS ask to let Tidewatch control Terminal or iTerm2. iTerm2's session servers are detached from the
    /// app, so a tty with no host app is tried in iTerm2 when it is running.
    static func steps(hasTTY: Bool, hostBundleID: String?, iTermRunning: Bool) -> [Step] {
        guard let host = hostBundleID else {
            return hasTTY && iTermRunning ? [.script(iTermBundleID)] : []
        }
        if hasTTY, host == terminalBundleID || host == iTermBundleID { return [.script(host), .activateHost] }
        return [.activateHost]
    }

    /// True once one of the processes' terminals came forward. Waits on scripts and on macOS's permission
    /// prompt, so call it off the main thread.
    @discardableResult
    static func focus(pids: [Int32]) -> Bool {
        dispatchPrecondition(condition: .notOnQueue(.main))
        for pid in pids {
            guard let info = procInfo(pid) else { continue }
            let tty = ttyName(info)
            let host = hostApp(of: pid)
            for step in steps(hasTTY: tty != nil, hostBundleID: host?.bundleIdentifier, iTermRunning: isRunning(iTermBundleID)) {
                switch step {
                case .script(let bundleID):
                    guard let tty else { continue }
                    let source = bundleID == iTermBundleID ? iTermScript(tty: tty) : terminalScript(tty: tty)
                    if runBool(source) { return true }
                case .activateHost:
                    guard let host else { continue }
                    DispatchQueue.main.async { host.activate() }
                    return true
                }
            }
        }
        return false
    }

    /// When the process started, to tell it apart from a later process given the same id.
    static func startTime(of pid: Int32) -> TimeInterval? {
        guard let info = procInfo(pid) else { return nil }
        let t = info.kp_proc.p_un.__p_starttime
        return TimeInterval(t.tv_sec) + TimeInterval(t.tv_usec) / 1_000_000
    }

    // MARK: Scripts

    /// Only a plain tty name ("ttys003") is ever put into a script.
    static func isValidTTY(_ name: String) -> Bool {
        name.range(of: "^ttys?[0-9]{1,4}$", options: .regularExpression) != nil
    }

    static func terminalScript(tty: String) -> String {
        """
        tell application id "\(terminalBundleID)"
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is "/dev/\(tty)" then
                        if miniaturized of w then set miniaturized of w to false
                        set selected of t to true
                        set index of w to 1
                        activate
                        return true
                    end if
                end repeat
            end repeat
        end tell
        return false
        """
    }

    static func iTermScript(tty: String) -> String {
        """
        tell application id "\(iTermBundleID)"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if tty of s is "/dev/\(tty)" then
                            select w
                            tell t to select
                            tell s to select
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        return false
        """
    }

    /// Runs the script in `osascript`, so a script waiting on a permission prompt never holds a lock in this
    /// process. macOS still asks on Tidewatch's behalf, as the app that started it.
    static func runBool(_ source: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let out = Pipe(), err = Pipe(), input = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = input
        guard (try? p.run()) != nil else { return false }
        input.fileHandleForWriting.write(Data(source.utf8))
        try? input.fileHandleForWriting.close()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let message = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            log.error("Terminal focus script failed: \(String(decoding: message, as: UTF8.self), privacy: .public)")
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "true"
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: Processes

    static func hasTTY(_ pid: Int32) -> Bool {
        procInfo(pid).flatMap(ttyName) != nil
    }

    private static func procInfo(_ pid: Int32) -> kinfo_proc? {
        guard pid > 1 else { return nil }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        return info
    }

    /// The controlling terminal's name, e.g. "ttys003", or nil if the process has none.
    private static func ttyName(_ info: kinfo_proc) -> String? {
        let dev = info.kp_eproc.e_tdev
        guard dev != -1, let raw = devname(dev, S_IFCHR) else { return nil }
        let name = String(cString: raw)
        return isValidTTY(name) ? name : nil
    }

    /// The nearest ancestor that is a regular app, e.g. the terminal or editor the agent runs in.
    private static func hostApp(of pid: Int32) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<32 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
            guard let info = procInfo(current) else { return nil }
            let parent = info.kp_eproc.e_ppid
            guard parent > 1, parent != current else { return nil }
            current = parent
        }
        return nil
    }
}
