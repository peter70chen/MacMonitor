import Darwin
import Foundation

public struct ProcArgs: Equatable, Sendable {
    public var execPath: String
    public var argv: [String]

    public init(execPath: String, argv: [String]) {
        self.execPath = execPath
        self.argv = argv
    }

    public var joined: String {
        let full = argv.joined(separator: " ")
        if full.utf8.count <= 4096 {
            return full
        }
        return Self.truncateUTF8(full, maxBytes: 4096)
    }

    public static func truncateUTF8(_ string: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        let utf8 = Array(string.utf8)
        guard utf8.count > maxBytes else { return string }
        var end = maxBytes
        // Back up past any UTF-8 continuation bytes (10xxxxxx) so we never split a scalar.
        while end > 0 && (utf8[end] & 0xC0) == 0x80 {
            end -= 1
        }
        return String(decoding: utf8[0..<end], as: UTF8.self)
    }
}

public enum ProcArgsParser {
    public static let maxArgc: Int32 = 4096

    /// Pure parser for XNU `KERN_PROCARGS2` buffer layout:
    /// `[int32 argc][exec_path\0][\0 ... \0 alignment padding][argv[0]\0]...[argv[argc-1]\0][envp...]`
    public static func parse(_ buf: UnsafeRawBufferPointer) -> ProcArgs? {
        let n = buf.count
        guard n >= 4 else { return nil }
        let argc = buf.loadUnaligned(fromByteOffset: 0, as: Int32.self)
        guard argc >= 0, argc <= maxArgc else { return nil }

        var i = 4
        let pathStart = i
        while i < n, buf[i] != 0 {
            i += 1
        }
        guard i < n else { return nil } // Missing NUL terminator for exec_path
        let execPath = String(decoding: buf[pathStart..<i], as: UTF8.self)

        // Skip ALL consecutive NUL alignment padding bytes after exec_path
        while i < n, buf[i] == 0 {
            i += 1
        }

        var argv: [String] = []
        argv.reserveCapacity(Int(argc))
        while argv.count < Int(argc), i < n {
            let start = i
            while i < n, buf[i] != 0 {
                i += 1
            }
            argv.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1 // Skip trailing NUL of this argument
        }
        return ProcArgs(execPath: execPath, argv: argv)
    }
}

public protocol ProcessArgsReading: AnyObject {
    func readJoined(pid: pid_t) -> String?
}

/// Used strictly on the sampling serial queue. Allocates a single reusable KERN_ARGMAX buffer.
public final class ProcArgsReader: ProcessArgsReading {
    private let argmax: Int
    private let buffer: UnsafeMutableRawBufferPointer

    public init?() {
        var mib: [Int32] = [CTL_KERN, KERN_ARGMAX]
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctl(&mib, 2, &value, &size, nil, 0) == 0, value > 0 else {
            return nil
        }
        self.argmax = Int(value)
        self.buffer = .allocate(byteCount: self.argmax, alignment: 8)
    }

    deinit {
        buffer.deallocate()
    }

    public func readParsed(pid: pid_t) -> ProcArgs? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = argmax
        guard sysctl(&mib, 3, buffer.baseAddress, &size, nil, 0) == 0, size >= 4 else {
            return nil
        }
        return ProcArgsParser.parse(UnsafeRawBufferPointer(rebasing: buffer[0..<size]))
    }

    public func readJoined(pid: pid_t) -> String? {
        readParsed(pid: pid)?.joined
    }
}
