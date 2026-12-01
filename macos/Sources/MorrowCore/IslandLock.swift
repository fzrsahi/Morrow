import Darwin
import Foundation

/// The per-user lock that keeps one island running.
///
/// A `flock` is atomic where a check of running processes is not: two copies
/// launched in the same instant both see nobody, but only one takes the lock.
/// The kernel drops it when the holder dies, so a crash leaves no stale lock
/// to clean up.
public enum IslandLock {
    public enum Outcome: Equatable {
        /// Held for as long as this descriptor stays open. The kernel releases
        /// it on exit; closing the descriptor releases it early.
        case acquired(Int32)
        /// Another process holds the lock: it is the island to keep.
        case heldByAnother
        /// The lock file could not be opened. Starting unlocked beats refusing
        /// to start, so the caller carries on.
        case unavailable
    }

    /// Opens `path` and takes an exclusive, non-blocking `flock` on it.
    public static func acquire(path: String) -> Outcome {
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return .unavailable }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return .heldByAnother
        }
        return .acquired(fd)
    }

    /// The pid written into the lock file by the current holder, if any.
    public static func recordedOwner(path: String) -> Int32? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
