import Darwin
import XCTest
@testable import MorrowCore

final class IslandLockTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("island-lock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    private var path: String { directory.appendingPathComponent("single-island.lock").path }

    func testSecondAcquireIsRefusedWhileTheFirstIsHeld() throws {
        let fd = try acquired(path)
        defer { close(fd) }

        XCTAssertEqual(IslandLock.acquire(path: path), .heldByAnother)
    }

    func testLockIsReleasedWhenTheDescriptorCloses() throws {
        let first = try acquired(path)
        close(first)

        close(try acquired(path))
    }

    func testAnUnopenablePathStartsUnlocked() {
        // A directory cannot be opened O_RDWR; a lock that cannot be made must
        // not stop the app from starting.
        XCTAssertEqual(IslandLock.acquire(path: directory.path), .unavailable)
    }

    func testRecordedOwnerIsTheHoldingPid() throws {
        let fd = try acquired(path)
        defer { close(fd) }
        ftruncate(fd, 0)
        let text = "\(getpid())\n"
        _ = text.withCString { write(fd, $0, strlen($0)) }

        XCTAssertEqual(IslandLock.recordedOwner(path: path), getpid())
    }

    private func acquired(_ path: String) throws -> Int32 {
        guard case .acquired(let fd) = IslandLock.acquire(path: path) else {
            throw LockError.notFree
        }
        return fd
    }

    private enum LockError: Error {
        case notFree
    }
}
