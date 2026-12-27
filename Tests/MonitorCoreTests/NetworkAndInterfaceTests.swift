import CShims
import Foundation
import Testing
@testable import MonitorCore

@Suite("NetworkMath, InterfaceClassifier, and NET_RT_IFLIST2 Parser Tests")
struct NetworkAndInterfaceTests {
    @Test("64-bit delta, reset, 32-bit wrap, and implausible spike clamping")
    func counterDeltas() {
        #expect(abs(NetworkMath.delta64(previous: 1_000, current: 3_000, dtSeconds: 2.0) - 1_000.0) < 0.001)
        // Counter decrease (reset) -> 0
        #expect(NetworkMath.delta64(previous: 5_000, current: 100, dtSeconds: 2.0) == 0)
        // 32-bit wrap: old = 4294967000, new = 500 -> diff = 796
        let wrapped = NetworkMath.delta32(previous: 4_294_967_000, current: 500, dtSeconds: 1.0)
        #expect(abs(wrapped - 796.0) < 0.001)
        // Implausible spike (> 5 GB/s) -> 0
        #expect(NetworkMath.delta64(previous: 0, current: 20_000_000_000, dtSeconds: 1.0) == 0)
    }

    @Test("Interface classification separates en*, tailscale utun, and excluded interfaces")
    func interfaceClassification() throws {
        let classifier = InterfaceClassifier(config: .default)
        let ip = try #require(IPv4CIDR.parseIPv4("100.101.102.103"))
        let lanIP = try #require(IPv4CIDR.parseIPv4("192.168.1.10"))

        let tsList = classifier.detectTailscaleInterfaces(ipv4Interfaces: [
            ("utun0", lanIP),
            ("utun4", ip),
            ("en0", ip)
        ])
        #expect(tsList.count == 1)
        #expect(tsList[0].name == "utun4")
        #expect(tsList[0].ipv4 == "100.101.102.103")

        let tsSet: Set<String> = ["utun4"]
        #expect(classifier.classify(name: "en0", tailscaleInterfaces: tsSet) == .physical)
        #expect(classifier.classify(name: "en5", tailscaleInterfaces: tsSet) == .physical)
        #expect(classifier.classify(name: "utun4", tailscaleInterfaces: tsSet) == .tailscale)
        #expect(classifier.classify(name: "utun0", tailscaleInterfaces: tsSet) == .ignored)
        for excluded in ["lo0", "awdl0", "llw0", "bridge100", "anpi0", "ap1", "gif0", "stf0"] {
            #expect(classifier.classify(name: excluded, tailscaleInterfaces: tsSet) == .ignored)
        }
    }

    @Test("cs_iflist2_parse handles deliberately unaligned offset 4 and skips non-IFINFO2 records")
    func unalignedIfList2Parsing() {
        let cap = 2048
        let raw = UnsafeMutableRawPointer.allocate(byteCount: cap, alignment: 8)
        defer { raw.deallocate() }
        let base = raw.assumingMemoryBound(to: UInt8.self)
        base.initialize(repeating: 0, count: cap)

        // Start at offset 4 (4-byte aligned, NOT 8-byte aligned) to test arm64 unaligned safety
        var pos = 4
        pos += "en0".withCString { namePtr in
            cs_test_write_ifinfo2(base + pos, cap - pos, 4, cs_iff_up() | cs_iff_running(), namePtr, 123_456_789, 987_654_321)
        }
        pos += cs_test_write_newmaddr2(base + pos, cap - pos)
        pos += "bridge100xxxxxx".withCString { namePtr in
            cs_test_write_ifinfo2(base + pos, cap - pos, 9, cs_iff_up(), namePtr, 42, 84)
        }

        var out = [cs_if_counters](repeating: cs_if_counters(), count: 8)
        let n = cs_iflist2_parse(base + 4, pos - 4, &out, 8)
        #expect(n == 2)

        let name0 = withUnsafeBytes(of: out[0].name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let name1 = withUnsafeBytes(of: out[1].name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #expect(name0 == "en0")
        #expect(out[0].ibytes == 123_456_789)
        #expect(out[0].obytes == 987_654_321)
        #expect(name1 == "bridge100xxxxxx")
        #expect(out[1].ibytes == 42)
        #expect(out[1].obytes == 84)

        // Cap = 1 writes only 1 entry
        let limited = cs_iflist2_parse(base + 4, pos - 4, &out, 1)
        #expect(limited == 1)

        // Truncated/corrupted msglen = 0 stops safely
        var corrupt = [UInt8](repeating: 0, count: 16)
        let nCorrupt = cs_iflist2_parse(&corrupt, corrupt.count, &out, 8)
        #expect(nCorrupt == 0)
    }

    @Test("Live InterfaceCounterReader returns interfaces that are a subset of if_nameindex()")
    func liveIfList2MatchesIfNameIndex() throws {
        let reader = try #require(InterfaceCounterReader())
        var namesFromSysctl = Set<String>()
        let ok = reader.read { entries in
            for i in 0..<entries.count {
                let s = withUnsafeBytes(of: entries[i].name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                if !s.isEmpty { namesFromSysctl.insert(s) }
            }
        }
        #expect(ok)
        #expect(namesFromSysctl.contains("lo0"))

        var table = [cs_if_name_entry](repeating: cs_if_name_entry(), count: 128)
        let count = Int(cs_list_if_names(&table, Int32(table.count)))
        var namesFromIndex = Set<String>()
        for i in 0..<max(0, count) {
            let s = withUnsafeBytes(of: table[i].name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if !s.isEmpty { namesFromIndex.insert(s) }
        }
        #expect(namesFromSysctl.isSubset(of: namesFromIndex))
    }
}
