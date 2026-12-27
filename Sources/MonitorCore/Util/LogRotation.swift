import Darwin
import Foundation

public enum LogRotation {
    public enum Outcome: Equatable, Sendable {
        case truncated
        case belowLimit
        case notRegularFile
        case mismatch
        case error(Int32)
    }

    public static let defaultMaxBytes: off_t = 1_048_576

    /// Truncates `fd` to 0 bytes only if `fd` is a regular file matching `expectedPath`'s (st_dev, st_ino)
    /// and its current size exceeds `maxBytes`. If `backupPath` is provided, copies the file there before truncating.
    @discardableResult
    public static func truncateIfOwned(
        fd: Int32,
        expectedPath: String,
        maxBytes: off_t = defaultMaxBytes,
        backupPath: String? = nil
    ) -> Outcome {
        var fdSt = stat()
        guard fstat(fd, &fdSt) == 0 else {
            return .error(errno)
        }
        guard (fdSt.st_mode & S_IFMT) == S_IFREG else {
            return .notRegularFile
        }

        var pathSt = stat()
        guard stat(expectedPath, &pathSt) == 0 else {
            return .error(errno)
        }
        guard (pathSt.st_mode & S_IFMT) == S_IFREG,
              pathSt.st_dev == fdSt.st_dev,
              pathSt.st_ino == fdSt.st_ino else {
            return .mismatch
        }

        guard fdSt.st_size > maxBytes else {
            return .belowLimit
        }

        if let backupPath {
            let fm = FileManager.default
            try? fm.removeItem(atPath: backupPath)
            try? fm.copyItem(atPath: expectedPath, toPath: backupPath)
        }

        guard ftruncate(fd, 0) == 0 else {
            return .error(errno)
        }

        let flags = fcntl(fd, F_GETFL)
        if flags >= 0, (flags & O_APPEND) == 0 {
            _ = lseek(fd, 0, SEEK_SET)
        }
        return .truncated
    }

    public static func rotateStandardStreams(logDirectory: String, maxBytes: off_t = defaultMaxBytes) {
        let stdoutPath = (logDirectory as NSString).appendingPathComponent("stdout.log")
        let stderrPath = (logDirectory as NSString).appendingPathComponent("stderr.log")
        _ = truncateIfOwned(fd: STDOUT_FILENO, expectedPath: stdoutPath, maxBytes: maxBytes, backupPath: stdoutPath + ".1")
        _ = truncateIfOwned(fd: STDERR_FILENO, expectedPath: stderrPath, maxBytes: maxBytes, backupPath: stderrPath + ".1")
    }
}
