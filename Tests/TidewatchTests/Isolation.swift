import XCTest
@testable import Tidewatch

/// Base class for every test. Test data never sits next to real data:
/// - Tidewatch's own data folder points at a throwaway temp folder for the whole test run (see `Paths.dataDir`);
/// - fixture files go in a per-test temp folder, deleted after the test.
class IsolatedTestCase: XCTestCase {
    private(set) var fixtureDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        fixtureDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tidewatch-tests-\(getpid())/fixtures/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: fixtureDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: fixtureDir)
        try super.tearDownWithError()
    }

    /// Creates a file in this test's fixture folder and returns its path.
    func fixture(_ name: String, contents: String? = nil) throws -> String {
        let path = fixtureDir.appendingPathComponent(name).path
        if let contents { try contents.write(toFile: path, atomically: true, encoding: .utf8) }
        return path
    }
}

final class IsolationTests: IsolatedTestCase {
    func testTestsNeverUseTheRealDataFolder() {
        XCTAssertTrue(Paths.isTesting)
        let real = Paths.home + "/.tidewatch"
        for path in [Paths.dataDir, QuotaHistory.path, ClaudeQuota.cachePath] {
            XCTAssertFalse(path.hasPrefix(real), "\(path) is real user data")
            XCTAssertTrue(path.hasPrefix(NSTemporaryDirectory()), "\(path) should be in the temp folder")
        }
    }
}
