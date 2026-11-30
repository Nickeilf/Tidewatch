import XCTest
@testable import Tidewatch

final class CodexTerminalTests: IsolatedTestCase {
    func testCodexCLIArgumentsPreservePathsAndPromptsWithSpaces() throws {
        let path = "/Users/test user/bin/codex"
        let arguments = ["codex", "--no-daemon", "Check the app-server status", ""]
        var count = Int32(arguments.count)
        let bytes = withUnsafeBytes(of: &count) { Array($0) }
            + Array(([path, "", ""] + arguments + ["IGNORED=app-server", ""]).joined(separator: "\0").utf8)
        let command = try XCTUnwrap(CodexTerminal.decodeCommandLine(bytes[...]))
        XCTAssertEqual(command.executable, path)
        XCTAssertEqual(command.arguments, arguments)
        XCTAssertTrue(CodexTerminal.isCLI(executable: command.executable, arguments: command.arguments))
    }

    func testServerAndNonCodexProcessesCannotIdentifyATerminal() {
        let path = "/some/path/codex"
        XCTAssertTrue(CodexTerminal.isCLI(executable: path, arguments: ["codex", "resume", "thread-id"]))
        XCTAssertTrue(CodexTerminal.isCLI(executable: path, arguments: ["codex", "--", "app-server"]))
        XCTAssertFalse(CodexTerminal.isCLI(executable: path, arguments: ["codex", "-c", "x=1", "app-server", "--managed-daemon"]))
        XCTAssertFalse(CodexTerminal.isCLI(executable: path, arguments: ["codex", "app-server", "--stdio"]))
        XCTAssertFalse(CodexTerminal.isCLI(executable: path, arguments: ["codex", "remote-control"]))
        XCTAssertFalse(CodexTerminal.isCLI(executable: "/some/path/python", arguments: ["codex"]))
    }

    func testIncompleteCommandLineCannotIdentifyATerminal() {
        var count: Int32 = 2
        let bytes = withUnsafeBytes(of: &count) { Array($0) } + Array("/some/path/codex\0\0codex\0".utf8)
        XCTAssertNil(CodexTerminal.decodeCommandLine(bytes[...]))
    }
}
