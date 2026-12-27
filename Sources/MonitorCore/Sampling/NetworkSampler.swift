import CShims
import Darwin
import Foundation
import SystemConfiguration

/// Preallocated NET_RT_IFLIST2 reader; performs zero heap allocations per 2s tick in steady state.
public final class InterfaceCounterReader {
    private var buf: UnsafeMutableRawPointer
    private var bufCap: Int
    private var entries: UnsafeMutablePointer<cs_if_counters>
    private var entryCap = 128
    private var mib: [Int32]

    public init?() {
        var m: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, cs_net_rt_iflist2(), 0]
        var need = 0
        guard sysctl(&m, 6, nil, &need, nil, 0) == 0, need > 0 else { return nil }
        self.mib = m
        self.bufCap = max(4096, need * 5 / 4)
        self.buf = .allocate(byteCount: self.bufCap, alignment: 8)
        self.entries = .allocate(capacity: self.entryCap)
    }

    deinit {
        buf.deallocate()
        entries.deallocate()
    }

    public func read(_ body: (UnsafeBufferPointer<cs_if_counters>) -> Void) -> Bool {
        for _ in 0..<2 {
            var len = bufCap
            if sysctl(&mib, 6, buf, &len, nil, 0) != 0 {
                guard errno == ENOMEM else { return false }
                var need = 0
                guard sysctl(&mib, 6, nil, &need, nil, 0) == 0, need > 0 else { return false }
                buf.deallocate()
                bufCap = max(4096, need * 5 / 4)
                buf = .allocate(byteCount: bufCap, alignment: 8)
                continue
            }
            let n = cs_iflist2_parse(
                buf.assumingMemoryBound(to: UInt8.self),
                len,
                entries,
                Int32(entryCap)
            )
            guard n >= 0 else { return false }
            if Int(n) == entryCap {
                entries.deallocate()
                entryCap *= 2
                entries = .allocate(capacity: entryCap)
                continue
            }
            body(UnsafeBufferPointer(start: entries, count: Int(n)))
            return true
        }
        return false
    }
}

/// Used strictly on the sampling serial queue.
public final class NetworkSampler {
    private let counterReader: InterfaceCounterReader?
    private var classifier: InterfaceClassifier
    private var indexNameCache: [UInt32: String] = [:]
    private var previous64: [String: (ibytes: UInt64, obytes: UInt64)] = [:]
    private var previous32: [String: (ibytes: UInt32, obytes: UInt32)] = [:]
    private var previousTimestampNs: UInt64?

    private var cachedPrimaryInterface: String?
    private var cachedTailscale: (name: String, ipv4: String)?
    private var lastMetadataRefreshNs: UInt64 = 0
    private var metadataDirty = true

    private let iffUp = cs_iff_up()
    private let iffRunning = cs_iff_running()
    private let iffLoopback = cs_iff_loopback()

    private var dynamicStore: SCDynamicStore?

    public init(config: NetworkConfig = .default, queue: DispatchQueue? = nil) {
        self.counterReader = InterfaceCounterReader()
        self.classifier = InterfaceClassifier(config: config)
        rebuildIndexNameCache()
        if let queue {
            startDynamicStore(queue: queue)
        }
    }

    deinit {
        if let store = dynamicStore {
            SCDynamicStoreSetDispatchQueue(store, nil)
        }
    }

    public func updateConfig(_ config: NetworkConfig) {
        classifier = InterfaceClassifier(config: config)
        metadataDirty = true
    }

    public func resetBaseline() {
        previous64.removeAll(keepingCapacity: true)
        previous32.removeAll(keepingCapacity: true)
        previousTimestampNs = nil
    }

    public func markNetworkChanged() {
        metadataDirty = true
        rebuildIndexNameCache()
    }

    public var hasTailnetInterface: Bool {
        if metadataDirty {
            refreshNetworkMetadata(nowNs: MonotonicClock.uptimeNanoseconds())
        }
        return cachedTailscale != nil
    }

    public func sample(nowNs: UInt64 = MonotonicClock.uptimeNanoseconds()) -> NetworkReading {
        if metadataDirty || (nowNs >= lastMetadataRefreshNs && nowNs - lastMetadataRefreshNs >= 60_000_000_000) {
            refreshNetworkMetadata(nowNs: nowNs)
        }

        let tailscaleSet: Set<String> = cachedTailscale.map { [$0.name] } ?? []

        if let reader = counterReader {
            var snapshot: [String: (ibytes: UInt64, obytes: UInt64, category: InterfaceCategory)] = [:]
            let ok = reader.read { entries in
                for i in 0..<entries.count {
                    let e = entries[i]
                    let active = (e.flags & iffUp) != 0 && (e.flags & iffRunning) != 0 && (e.flags & iffLoopback) == 0
                    guard active else { continue }
                    let name = resolveName(from: e)
                    guard !name.isEmpty else { continue }
                    let category = classifier.classify(name: name, tailscaleInterfaces: tailscaleSet)
                    guard category != .ignored else { continue }
                    snapshot[name] = (e.ibytes, e.obytes, category)
                }
            }
            if ok {
                return computeReading64(snapshot: snapshot, nowNs: nowNs)
            }
        }

        return sampleFallback32(tailscaleSet: tailscaleSet, nowNs: nowNs)
    }

    private func computeReading64(
        snapshot: [String: (ibytes: UInt64, obytes: UInt64, category: InterfaceCategory)],
        nowNs: UInt64
    ) -> NetworkReading {
        defer {
            var nextPrev: [String: (ibytes: UInt64, obytes: UInt64)] = [:]
            nextPrev.reserveCapacity(snapshot.count)
            for (k, v) in snapshot {
                nextPrev[k] = (v.ibytes, v.obytes)
            }
            previous64 = nextPrev
            previousTimestampNs = nowNs
        }

        guard let prevTs = previousTimestampNs, nowNs > prevTs else {
            return NetworkReading(
                primaryInterface: cachedPrimaryInterface,
                tailscaleInterface: cachedTailscale?.name,
                tailscaleIPv4: cachedTailscale?.ipv4
            )
        }

        let dt = Double(nowNs - prevTs) / 1_000_000_000.0
        var physRx = 0.0
        var physTx = 0.0
        var hasPhys = false
        var tsRx: Double?
        var tsTx: Double?

        for (name, cur) in snapshot {
            guard let prev = previous64[name] else { continue }
            let rx = NetworkMath.delta64(previous: prev.ibytes, current: cur.ibytes, dtSeconds: dt)
            let tx = NetworkMath.delta64(previous: prev.obytes, current: cur.obytes, dtSeconds: dt)
            switch cur.category {
            case .physical:
                physRx += rx
                physTx += tx
                hasPhys = true
            case .tailscale:
                tsRx = (tsRx ?? 0) + rx
                tsTx = (tsTx ?? 0) + tx
            case .ignored:
                break
            }
        }

        return NetworkReading(
            rxBytesPerSec: hasPhys ? physRx : nil,
            txBytesPerSec: hasPhys ? physTx : nil,
            primaryInterface: cachedPrimaryInterface,
            tailscaleInterface: cachedTailscale?.name,
            tailscaleIPv4: cachedTailscale?.ipv4,
            tailscaleRxBytesPerSec: tsRx,
            tailscaleTxBytesPerSec: tsTx
        )
    }

    private func sampleFallback32(tailscaleSet: Set<String>, nowNs: UInt64) -> NetworkReading {
        var raw = [cs_if_link32_entry](repeating: cs_if_link32_entry(), count: 128)
        let count = Int(cs_list_link32_counters(&raw, Int32(raw.count)))
        guard count > 0 else {
            return NetworkReading(
                primaryInterface: cachedPrimaryInterface,
                tailscaleInterface: cachedTailscale?.name,
                tailscaleIPv4: cachedTailscale?.ipv4
            )
        }

        var snapshot: [String: (ibytes: UInt32, obytes: UInt32, category: InterfaceCategory)] = [:]
        for i in 0..<count {
            let e = raw[i]
            let active = (e.flags & iffUp) != 0 && (e.flags & iffRunning) != 0 && (e.flags & iffLoopback) == 0
            guard active else { continue }
            let name = Self.cString(e.name)
            let category = classifier.classify(name: name, tailscaleInterfaces: tailscaleSet)
            guard category != .ignored else { continue }
            snapshot[name] = (e.ibytes32, e.obytes32, category)
        }

        defer {
            var nextPrev: [String: (ibytes: UInt32, obytes: UInt32)] = [:]
            for (k, v) in snapshot { nextPrev[k] = (v.ibytes, v.obytes) }
            previous32 = nextPrev
            previousTimestampNs = nowNs
        }

        guard let prevTs = previousTimestampNs, nowNs > prevTs else {
            return NetworkReading(
                primaryInterface: cachedPrimaryInterface,
                tailscaleInterface: cachedTailscale?.name,
                tailscaleIPv4: cachedTailscale?.ipv4
            )
        }

        let dt = Double(nowNs - prevTs) / 1_000_000_000.0
        var physRx = 0.0
        var physTx = 0.0
        var hasPhys = false
        var tsRx: Double?
        var tsTx: Double?

        for (name, cur) in snapshot {
            guard let prev = previous32[name] else { continue }
            let rx = NetworkMath.delta32(previous: prev.ibytes, current: cur.ibytes, dtSeconds: dt)
            let tx = NetworkMath.delta32(previous: prev.obytes, current: cur.obytes, dtSeconds: dt)
            switch cur.category {
            case .physical:
                physRx += rx
                physTx += tx
                hasPhys = true
            case .tailscale:
                tsRx = (tsRx ?? 0) + rx
                tsTx = (tsTx ?? 0) + tx
            case .ignored:
                break
            }
        }

        return NetworkReading(
            rxBytesPerSec: hasPhys ? physRx : nil,
            txBytesPerSec: hasPhys ? physTx : nil,
            primaryInterface: cachedPrimaryInterface,
            tailscaleInterface: cachedTailscale?.name,
            tailscaleIPv4: cachedTailscale?.ipv4,
            tailscaleRxBytesPerSec: tsRx,
            tailscaleTxBytesPerSec: tsTx
        )
    }

    private func resolveName(from entry: cs_if_counters) -> String {
        let direct = Self.cString(entry.name)
        if !direct.isEmpty {
            return direct
        }
        if let cached = indexNameCache[entry.index] {
            return cached
        }
        rebuildIndexNameCache()
        return indexNameCache[entry.index] ?? ""
    }

    private func rebuildIndexNameCache() {
        var list = [cs_if_name_entry](repeating: cs_if_name_entry(), count: 128)
        let n = Int(cs_list_if_names(&list, Int32(list.count)))
        guard n > 0 else { return }
        var map: [UInt32: String] = [:]
        map.reserveCapacity(n)
        for i in 0..<n {
            let name = Self.cString(list[i].name)
            if !name.isEmpty {
                map[list[i].index] = name
            }
        }
        indexNameCache = map
    }

    private func refreshNetworkMetadata(nowNs: UInt64) {
        metadataDirty = false
        lastMetadataRefreshNs = nowNs

        // Primary interface from SCDynamicStore
        if let store = dynamicStore ?? SCDynamicStoreCreate(nil, "MBPServerMonitor" as CFString, nil, nil),
           let val = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           let primary = val["PrimaryInterface"] as? String {
            cachedPrimaryInterface = primary
        }

        // Tailscale utun interface via AF_INET scan (only on change or every 60s)
        var ipv4List = [cs_if_ipv4_entry](repeating: cs_if_ipv4_entry(), count: 128)
        let n = Int(cs_list_ipv4_interfaces(&ipv4List, Int32(ipv4List.count)))
        if n > 0 {
            var pairs: [(name: String, ipv4HostOrder: UInt32)] = []
            pairs.reserveCapacity(n)
            for i in 0..<n {
                pairs.append((Self.cString(ipv4List[i].name), ipv4List[i].ipv4_host_order))
            }
            cachedTailscale = classifier.detectTailscaleInterfaces(ipv4Interfaces: pairs).first
        } else {
            cachedTailscale = nil
        }
    }

    private func startDynamicStore(queue: DispatchQueue) {
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: SCDynamicStoreCallBack = { _, _, info in
            guard let info else { return }
            let sampler = Unmanaged<NetworkSampler>.fromOpaque(info).takeUnretainedValue()
            sampler.markNetworkChanged()
        }
        guard let store = SCDynamicStoreCreate(nil, "com.peter.mbp-server-monitor.net" as CFString, callback, &context) else {
            return
        }
        let keys = [
            "State:/Network/Global/IPv4" as CFString
        ] as CFArray
        let patterns = [
            "State:/Network/Interface/.*/IPv4" as CFString
        ] as CFArray
        SCDynamicStoreSetNotificationKeys(store, keys, patterns)
        SCDynamicStoreSetDispatchQueue(store, queue)
        self.dynamicStore = store
    }

    private static func cString<T>(_ tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}
