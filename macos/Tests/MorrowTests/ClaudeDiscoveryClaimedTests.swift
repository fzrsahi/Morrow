import XCTest
@testable import Morrow
import MorrowCore

/// A claimed transcript must be skipped while scanning, not rejected after the
/// newest file has already been picked. Otherwise the newest transcript claimed
/// by another process or config root hides every older unclaimed session.
final class ClaudeDiscoveryClaimedTests: XCTestCase {
    private let cwd = "/Users/u/project"
    private let oldest = "aaaaaaaa-0000-4000-8000-000000000001"
    private let middle = "bbbbbbbb-0000-4000-8000-000000000002"
    private let newest = "cccccccc-0000-4000-8000-000000000003"
    private var root: String!
    private var now: Date!
    private var process: ClaudeDiscovery.ClaudeDiscoveryProcess!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-claimed-\(UUID().uuidString)").path
        now = Date()
        process = .init(
            pid: 101,
            cwd: cwd,
            startTime: Date(timeIntervalSince1970: (now.timeIntervalSince1970 - 3600).rounded(.down))
        )
        try writeTranscript(oldest, modified: now.addingTimeInterval(-120))
        try writeTranscript(middle, modified: now.addingTimeInterval(-60))
        try writeTranscript(newest, modified: now.addingTimeInterval(-30))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: root)
    }

    private func writeTranscript(_ sessionId: String, modified: Date) throws {
        let dir = "\(root!)/projects/\(cwd.claudeProjectDirEncoded())"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = "\(dir)/\(sessionId).jsonl"
        let line = #"{"type":"user","message":{"role":"user","content":"<prompt>"}}"#
        try (line + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: path)
    }

    private func discover(
        _ processes: [ClaudeDiscovery.ClaudeDiscoveryProcess],
        claimed: Set<String> = []
    ) -> [pid_t: String] {
        let sessions = ClaudeDiscovery.claudeSessions(
            for: processes,
            root: root,
            claimed: claimed,
            transcripts: { ClaudeDiscovery.claudeTranscriptFiles(in: $0, fm: .default) },
            recordedSessionId: { _ in nil }
        )
        var pairs: [pid_t: String] = [:]
        for session in sessions {
            if let pid = session.pid { pairs[pid] = session.sessionId }
        }
        return pairs
    }

    func testANewestClaimedTranscriptFallsBackToTheNextUnclaimedOne() {
        XCTAssertEqual(discover([process], claimed: [newest]), [process.pid: middle])
    }

    func testSeveralClaimedNewestTranscriptsFallBackToTheOldestUnclaimedOne() {
        XCTAssertEqual(discover([process], claimed: [newest, middle]), [process.pid: oldest])
    }

    func testAllTranscriptsClaimedYieldsNoSession() {
        XCTAssertEqual(discover([process], claimed: [newest, middle, oldest]), [:])
    }

    func testTwoProcessesDoNotDuplicateTheOldestUnclaimedTranscript() {
        let second = ClaudeDiscovery.ClaudeDiscoveryProcess(
            pid: 102,
            cwd: cwd,
            startTime: process.startTime
        )
        XCTAssertEqual(discover([process, second], claimed: [newest]), [process.pid: middle])
        XCTAssertEqual(discover([second, process], claimed: [newest]), [second.pid: middle])
    }
}
