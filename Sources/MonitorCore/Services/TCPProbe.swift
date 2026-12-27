import CShims
import Foundation

public enum TCPProbe {
    /// Non-blocking localhost probe using BSD socket + poll. Default timeout 300 ms.
    public static func probeLocalhost(port: UInt16, timeoutMs: Int32 = 300) -> Bool {
        cs_tcp_probe_localhost(port, timeoutMs) == 1
    }

    public static func evaluateProbes(for rules: [CompiledServiceRule], timeoutMs: Int32 = 300) -> [String: Bool] {
        var results: [String: Bool] = [:]
        for compiled in rules {
            let probes = compiled.rule.checks.tcpProbes
            guard !probes.isEmpty else { continue }
            var allOK = true
            for probe in probes {
                if probe.host == "127.0.0.1" || probe.host == "localhost" {
                    if !probeLocalhost(port: probe.port, timeoutMs: timeoutMs) {
                        allOK = false
                        break
                    }
                }
            }
            results[compiled.rule.id] = allOK
        }
        return results
    }
}
