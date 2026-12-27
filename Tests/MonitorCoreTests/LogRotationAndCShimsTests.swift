import CShims
import Darwin
import Foundation
import Testing
@testable import MonitorCore

@Suite("LogRotation and CShims Tests")
struct LogRotationAndCShimsTests {
    @Test("CShims mach task self, cached host port stability, and page size")
    func cShimsSanity() {
        #expect(cs_verify_mach_task_self() == 1)
        let first = cs_mach_host_self_cached()
        #expect(first != MACH_PORT_NULL)
        for _ in 0..<1000 {
            #expect(cs_mach_host_self_cached() == first)
        }
        let pageSize = cs_vm_kernel_page_size()
        #expect(pageSize == 4096 || pageSize == 16384)
    }

    @Test("LogRotation truncates owned regular file above limit, resets offset, and rejects non-regular/mismatch")
    func logRotationCases() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mbpmon-log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let logPath = dir.appendingPathComponent("stderr.log").path
        let otherPath = dir.appendingPathComponent("other.log").path
        let backupPath = logPath + ".1"

        // 1) Below limit -> .belowLimit
        let fd = open(logPath, O_CREAT | O_RDWR | O_TRUNC, 0o644)
        #expect(fd >= 0)
        defer { close(fd) }

        let small = [UInt8](repeating: 0x41, count: 512)
        _ = small.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        #expect(LogRotation.truncateIfOwned(fd: fd, expectedPath: logPath, maxBytes: 1024) == .belowLimit)

        // 2) Above limit (non-O_APPEND fd) -> .truncated, backup created, offset reset so no sparse hole
        let extra = [UInt8](repeating: 0x42, count: 1024)
        _ = extra.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        let outcome = LogRotation.truncateIfOwned(fd: fd, expectedPath: logPath, maxBytes: 1024, backupPath: backupPath)
        #expect(outcome == .truncated)
        #expect(FileManager.default.fileExists(atPath: backupPath))

        let post = [UInt8](repeating: 0x43, count: 10)
        _ = post.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        var st = stat()
        #expect(fstat(fd, &st) == 0)
        #expect(st.st_size == 10)

        // 3) Mismatching target file -> .mismatch
        FileManager.default.createFile(atPath: otherPath, contents: Data(repeating: 0x44, count: 2048))
        #expect(LogRotation.truncateIfOwned(fd: fd, expectedPath: otherPath, maxBytes: 1024) == .mismatch)

        // 4) Non-existent path -> .error(ENOENT)
        let missingPath = dir.appendingPathComponent("missing.log").path
        #expect(LogRotation.truncateIfOwned(fd: fd, expectedPath: missingPath, maxBytes: 1024) == .error(ENOENT))

        // 5) Renamed & recreated (inode changed) -> .mismatch
        let movedPath = dir.appendingPathComponent("moved.log").path
        try FileManager.default.moveItem(atPath: logPath, toPath: movedPath)
        FileManager.default.createFile(atPath: logPath, contents: Data(repeating: 0x45, count: 2048))
        #expect(LogRotation.truncateIfOwned(fd: fd, expectedPath: logPath, maxBytes: 1024) == .mismatch)

        // 6) Pipe write end -> .notRegularFile
        var fds: [Int32] = [0, 0]
        #expect(pipe(&fds) == 0)
        defer { close(fds[0]); close(fds[1]) }
        #expect(LogRotation.truncateIfOwned(fd: fds[1], expectedPath: logPath, maxBytes: 1024) == .notRegularFile)

        // 7) /dev/null -> .notRegularFile
        let devNull = open("/dev/null", O_WRONLY)
        #expect(devNull >= 0)
        defer { close(devNull) }
        #expect(LogRotation.truncateIfOwned(fd: devNull, expectedPath: logPath, maxBytes: 1024) == .notRegularFile)
    }
}
