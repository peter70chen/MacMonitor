import CShims
import Darwin
import Foundation

public enum ArgsState: Equatable, Sendable {
    case notFetched
    case unavailable
    case value(String)
}

public struct ProcEntry: Equatable, Sendable {
    public var pid: pid_t
    public var uid: uid_t
    public var comm: String
    public var path: String?
    public var args: ArgsState
    public var matchedMask: UInt64
    public var generation: UInt32
    public var lastSeenScan: UInt32
    public var rusageFailed: Bool
    public var lastCpuTicks: UInt64?
    public var lastRusageNs: UInt64?
    public var lastCpuPercent: Double?
    public var lastMemoryBytes: UInt64?

    public init(
        pid: pid_t,
        uid: uid_t,
        comm: String,
        path: String?,
        args: ArgsState = .notFetched,
        matchedMask: UInt64 = 0,
        generation: UInt32 = 0,
        lastSeenScan: UInt32 = 0,
        rusageFailed: Bool = false
    ) {
        self.pid = pid
        self.uid = uid
        self.comm = comm
        self.path = path
        self.args = args
        self.matchedMask = matchedMask
        self.generation = generation
        self.lastSeenScan = lastSeenScan
        self.rusageFailed = rusageFailed
    }
}

public protocol ProcessInspecting: AnyObject {
    var currentUID: uid_t { get }
    var currentPID: pid_t { get }
    func listAllPIDs(into buffer: inout [pid_t]) -> Int
    func shortInfo(pid: pid_t) -> (uid: uid_t, comm: String)?
    func pidPath(pid: pid_t) -> String?
    func readJoinedArgs(pid: pid_t) -> String?
    func readRusage(pid: pid_t) -> (cpuTicks: UInt64, physFootprint: UInt64)?
}

public final class LiveProcessInspector: ProcessInspecting {
    public let currentUID: uid_t = getuid()
    public let currentPID: pid_t = getpid()
    private let argsReader: ProcArgsReader?
    private var pathBuffer: [CChar]

    public init() {
        self.argsReader = ProcArgsReader()
        let maxLen = Int(cs_proc_pidpath_maxsize())
        self.pathBuffer = [CChar](repeating: 0, count: max(4096, maxLen))
    }

    public func listAllPIDs(into buffer: inout [pid_t]) -> Int {
        if buffer.count < 2048 {
            buffer = [pid_t](repeating: 0, count: 2048)
        }
        for _ in 0..<2 {
            let byteSize = Int32(buffer.count * MemoryLayout<pid_t>.stride)
            let count = Int(cs_proc_listallpids(&buffer, byteSize))
            if count < 0 { return 0 }
            if count >= buffer.count {
                buffer = [pid_t](repeating: 0, count: buffer.count * 2)
                continue
            }
            return count
        }
        return 0
    }

    public func shortInfo(pid: pid_t) -> (uid: uid_t, comm: String)? {
        var info = cs_proc_short_info()
        guard cs_proc_get_short_info(pid, &info) == 0 else { return nil }
        let comm = withUnsafeBytes(of: info.comm) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return (info.uid, comm)
    }

    public func pidPath(pid: pid_t) -> String? {
        let len = cs_proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard len > 0 else { return nil }
        let bytes = pathBuffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    public func readJoinedArgs(pid: pid_t) -> String? {
        argsReader?.readJoined(pid: pid)
    }

    public func readRusage(pid: pid_t) -> (cpuTicks: UInt64, physFootprint: UInt64)? {
        var ri = cs_proc_rusage_info()
        guard cs_proc_get_rusage(pid, &ri) == 0 else { return nil }
        return (ri.user_time &+ ri.system_time, ri.phys_footprint)
    }
}

/// Incremental process table; strictly confined to the sampling serial queue.
public final class ProcessTable {
    private let inspector: ProcessInspecting
    private let timebase: MachTimebase
    private var pidBuffer: [pid_t] = [pid_t](repeating: 0, count: 2048)
    public private(set) var entries: [pid_t: ProcEntry] = [:]
    private var scanNumber: UInt32 = 0

    public init(
        inspector: ProcessInspecting = LiveProcessInspector(),
        timebase: MachTimebase = .current()
    ) {
        self.inspector = inspector
        self.timebase = timebase
    }

    public func resetUsageBaselines() {
        for pid in entries.keys {
            entries[pid]?.lastCpuTicks = nil
            entries[pid]?.lastRusageNs = nil
            entries[pid]?.lastCpuPercent = nil
        }
    }

    public func scan(
        matcher: ServiceMatcher,
        collectRusage: Bool,
        nowNs: UInt64 = MonotonicClock.uptimeNanoseconds()
    ) {
        scanNumber &+= 1
        let currentScan = scanNumber
        let generation = matcher.configGeneration
        let myUID = inspector.currentUID
        let myPID = inspector.currentPID

        let count = inspector.listAllPIDs(into: &pidBuffer)
        for idx in 0..<count {
            let pid = pidBuffer[idx]
            guard pid > 0, pid != myPID else { continue }
            guard let info = inspector.shortInfo(pid: pid) else { continue }

            var entry: ProcEntry
            if let existing = entries[pid], existing.uid == info.uid, existing.comm == info.comm {
                entry = existing
                entry.lastSeenScan = currentScan
            } else {
                let path = inspector.pidPath(pid: pid)
                entry = ProcEntry(
                    pid: pid,
                    uid: info.uid,
                    comm: info.comm,
                    path: path,
                    args: .notFetched,
                    matchedMask: 0,
                    generation: 0,
                    lastSeenScan: currentScan,
                    rusageFailed: false
                )
            }

            if entry.generation != generation {
                entry.matchedMask = matcher.evaluate(
                    path: entry.path,
                    comm: entry.comm,
                    argsProvider: {
                        guard entry.uid == myUID else { return nil }
                        switch entry.args {
                        case .value(let s):
                            return s
                        case .unavailable:
                            return nil
                        case .notFetched:
                            if let joined = self.inspector.readJoinedArgs(pid: pid) {
                                entry.args = .value(joined)
                                return joined
                            } else {
                                entry.args = .unavailable
                                return nil
                            }
                        }
                    }
                )
                entry.generation = generation
            }

            if collectRusage, entry.matchedMask != 0, !entry.rusageFailed {
                if let usage = inspector.readRusage(pid: pid) {
                    entry.lastMemoryBytes = usage.physFootprint
                    if let prevTicks = entry.lastCpuTicks,
                       let prevNs = entry.lastRusageNs,
                       nowNs > prevNs,
                       usage.cpuTicks >= prevTicks {
                        let cpuSec = timebase.ticksToSeconds(usage.cpuTicks - prevTicks)
                        let wallSec = Double(nowNs - prevNs) / 1_000_000_000.0
                        entry.lastCpuPercent = wallSec > 0 ? (cpuSec / wallSec) * 100.0 : nil
                    }
                    entry.lastCpuTicks = usage.cpuTicks
                    entry.lastRusageNs = nowNs
                } else {
                    // EPERM (e.g. root process): hide resource detail only, do not retry while cached
                    entry.rusageFailed = true
                    entry.lastCpuPercent = nil
                    entry.lastMemoryBytes = nil
                }
            }

            entries[pid] = entry
        }

        // Prune exited processes without allocating a Set
        for (pid, entry) in entries where entry.lastSeenScan != currentScan {
            entries.removeValue(forKey: pid)
        }
    }
}
