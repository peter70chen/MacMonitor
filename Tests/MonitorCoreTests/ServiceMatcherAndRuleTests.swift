import Foundation
import Testing
@testable import MonitorCore

final class FakeProcessInspector: ProcessInspecting {
    var currentUID: uid_t = 501
    var currentPID: pid_t = 99999
    var procs: [pid_t: (uid: uid_t, comm: String, path: String?, args: String?, rusage: (UInt64, UInt64)?)] = [:]
    var argsReadCounts: [pid_t: Int] = [:]

    func listAllPIDs(into buffer: inout [pid_t]) -> Int {
        let pids = Array(procs.keys)
        if buffer.count < pids.count { buffer = [pid_t](repeating: 0, count: pids.count + 16) }
        for (idx, p) in pids.enumerated() { buffer[idx] = p }
        return pids.count
    }

    func shortInfo(pid: pid_t) -> (uid: uid_t, comm: String)? {
        procs[pid].map { ($0.uid, $0.comm) }
    }

    func pidPath(pid: pid_t) -> String? {
        procs[pid]?.path
    }

    func readJoinedArgs(pid: pid_t) -> String? {
        argsReadCounts[pid, default: 0] += 1
        return procs[pid]?.args
    }

    func readRusage(pid: pid_t) -> (cpuTicks: UInt64, physFootprint: UInt64)? {
        procs[pid]?.rusage
    }
}

@Suite("ServiceMatcher, ProcessTable, and Rule Decoding Tests")
struct ServiceMatcherAndRuleTests {
    @Test("Default rules match mbp-facts.txt real paths and brew-upgraded Tart path")
    func defaultRulesMatchFacts() {
        let matcher = ServiceMatcher(rules: MonitorConfig.default.services, missThresholdForStopped: 2)
        let inspector = FakeProcessInspector()
        inspector.procs = [
            631: (501, "Tailscale", "/Applications/Tailscale.app/Contents/MacOS/Tailscale", nil, (100, 50_000_000)),
            681: (0, "io.tailscale.ip", "/Library/SystemExtensions/UUID/io.tailscale.ipn.macsys.network-extension.systemextension/Contents/MacOS/io.tailscale.ipn.macsys.network-extension", nil, nil),
            4807: (501, "qemu-system-aar", "/opt/homebrew/share/android-commandlinetools/emulator/qemu/darwin-aarch64/qemu-system-aarch64", nil, (500, 3_000_000_000)),
            78342: (501, "tart", "/opt/homebrew/Cellar/tart/2.50.0/libexec/tart.app/Contents/MacOS/tart", nil, (200, 8_000_000_000))
        ]

        let table = ProcessTable(inspector: inspector)
        table.scan(matcher: matcher, collectRusage: true, nowNs: 1_000_000_000)

        let readings = matcher.buildReadings(entries: table.entries, hasTailnetInterface: true, tcpProbeResults: [:])
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.id, $0) })

        #expect(byID["tailscale"]?.status == .running)
        #expect(byID["tailscale"]?.pids == [631, 681])
        #expect(byID["android-emulator"]?.status == .running)
        #expect(byID["tart-mac-v"]?.status == .running)
        // LiveDub is now verified -> first miss is unknown, second miss transitions to stopped
        #expect(byID["livedub"]?.status == .unknown)

        // Tailscale without tailnet interface -> degraded; LiveDub hits second miss -> stopped
        let noTailnet = matcher.buildReadings(entries: table.entries, hasTailnetInterface: false, tcpProbeResults: [:])
        #expect(noTailnet.first { $0.id == "tailscale" }?.status == .degraded)
        #expect(noTailnet.first { $0.id == "livedub" }?.status == .stopped)
    }

    @Test("LiveDub rule matches livedub-probe.txt YTTranslateServer main process and Python worker")
    func liveDubMatchesProbeProcesses() throws {
        let liveDubRule = try #require(MonitorConfig.default.services.first { $0.id == "livedub" })
        #expect(liveDubRule.verified)
        #expect(liveDubRule.launchdLabel == "com.peter.yt-live-translate")

        let matcher = ServiceMatcher(rules: [liveDubRule], missThresholdForStopped: 2)
        let inspector = FakeProcessInspector()
        inspector.procs = [
            1317: (
                501,
                "YTTranslateServe",
                "/Users/peter/yt-live-translate/app/YTTranslateServer.app/Contents/MacOS/YTTranslateServer",
                "/Users/peter/yt-live-translate/app/YTTranslateServer.app/Contents/MacOS/YTTranslateServer --root /Users/peter/yt-live-translate",
                (120, 90_000_000)
            ),
            1321: (
                501,
                "Python",
                "/opt/homebrew/Cellar/python@3.12/3.12.14/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python",
                "/opt/homebrew/Cellar/python@3.12/3.12.14/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python -u -m server.worker --models /Users/peter/yt-live-translate/models --mt mt_8bit",
                (800, 1_500_000_000)
            ),
            1399: (
                501,
                "Python",
                "/usr/bin/python3",
                "python3 unrelated.py",
                nil
            )
        ]

        let table = ProcessTable(inspector: inspector)
        table.scan(matcher: matcher, collectRusage: true, nowNs: 1_000_000_000)

        let readings = matcher.buildReadings(entries: table.entries, hasTailnetInterface: true, tcpProbeResults: [:])
        let livedub = try #require(readings.first { $0.id == "livedub" })
        #expect(livedub.status == .running)
        #expect(livedub.pids == [1317, 1321])
        // YTTranslateServer matches by cheap path predicate without reading KERN_PROCARGS2.
        #expect(inspector.argsReadCounts[1317, default: 0] == 0)
        // Worker args are read once and cached.
        #expect(inspector.argsReadCounts[1321] == 1)
    }

    @Test("OR across anyOf clauses and AND within a single clause; Python LiveDub matches fallback clause")
    func orAndClauseSemantics() {
        let matcher = ServiceMatcher(rules: MonitorConfig.default.services)
        let inspector = FakeProcessInspector()
        inspector.procs = [
            592: (501, "Python", "/Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python", "Python /opt/livedub/server.py", nil),
            593: (501, "Python", "/usr/bin/python3", "python3 unrelated.py", nil)
        ]

        let table = ProcessTable(inspector: inspector)
        table.scan(matcher: matcher, collectRusage: false, nowNs: 1_000_000_000)
        let readings = matcher.buildReadings(entries: table.entries, hasTailnetInterface: true, tcpProbeResults: [:])
        let livedub = readings.first { $0.id == "livedub" }
        #expect(livedub?.status == .running)
        #expect(livedub?.pids == [592])
    }

    @Test("Args-only clause evaluates same-UID once and never reads other-UID; path mismatch skips args read")
    func lazyArgsAndCaching() {
        let rules = [
            ServiceRule(
                id: "dummy-args",
                displayName: "Dummy A",
                shortLabel: "DA",
                match: MatchSpec(anyOf: [MatchClause(argumentsContain: ["mbpmon-dummy-7f3a", "--mode=test"])])
            ),
            ServiceRule(
                id: "path-gated",
                displayName: "Path Gated",
                shortLabel: "PG",
                match: MatchSpec(anyOf: [MatchClause(executablePathPrefix: "/only/here/", argumentsRegex: "secret")])
            )
        ]
        let matcher = ServiceMatcher(rules: rules, missThresholdForStopped: 2)
        let inspector = FakeProcessInspector()
        inspector.procs = [
            100: (501, "python3", "/usr/bin/python3", "python3 script.py mbpmon-dummy-7f3a --mode=test", nil),
            101: (0, "rootproc", "/usr/sbin/rootproc", "rootproc mbpmon-dummy-7f3a --mode=test", nil)
        ]

        let table = ProcessTable(inspector: inspector)
        for scan in 1...10 {
            table.scan(matcher: matcher, collectRusage: false, nowNs: UInt64(scan) * 10_000_000_000)
        }
        // Same UID PID read exactly once across 10 scans; root PID read 0 times
        #expect(inspector.argsReadCounts[100] == 1)
        #expect(inspector.argsReadCounts[101, default: 0] == 0)

        let readings = matcher.buildReadings(entries: table.entries, hasTailnetInterface: true, tcpProbeResults: [:])
        #expect(readings.first { $0.id == "dummy-args" }?.pids == [100])

        // Config reload re-evaluates without re-reading args
        _ = matcher.reload(rules: rules)
        table.scan(matcher: matcher, collectRusage: false, nowNs: 120_000_000_000)
        #expect(inspector.argsReadCounts[100] == 1)

        // Changing comm (exec) triggers 1 re-read
        inspector.procs[100] = (501, "python3.12", "/usr/bin/python3.12", "python3.12 new.py", nil)
        table.scan(matcher: matcher, collectRusage: false, nowNs: 130_000_000_000)
        #expect(inspector.argsReadCounts[100] == 2)

        // Path-gated only rule must NOT call argsReader when path fails
        let pathOnlyMatcher = ServiceMatcher(rules: [rules[1]])
        let inspector2 = FakeProcessInspector()
        inspector2.procs = [200: (501, "bash", "/bin/bash", "bash secret", nil)]
        let table2 = ProcessTable(inspector: inspector2)
        table2.scan(matcher: pathOnlyMatcher, collectRusage: false, nowNs: 1_000_000_000)
        #expect(inspector2.argsReadCounts[200, default: 0] == 0)
    }

    @Test("Expected always requires 2 misses before stopped; unverified is notConfigured; scheduled missing is idle")
    func hysteresisAndScheduled() {
        let rules = [
            ServiceRule(id: "always-svc", displayName: "Always", shortLabel: "AL", expected: .always, verified: true, match: MatchSpec(anyOf: [MatchClause(executableNameRegex: "^never$")])),
            ServiceRule(id: "unverified-svc", displayName: "Unverified", shortLabel: "UV", expected: .always, verified: false, match: MatchSpec(anyOf: [MatchClause(executableNameRegex: "^never$")])),
            ServiceRule(id: "sched-svc", displayName: "Sched", shortLabel: "SC", expected: .scheduled, verified: true, match: MatchSpec(anyOf: [MatchClause(executableNameRegex: "^never$")]))
        ]
        let matcher = ServiceMatcher(rules: rules, missThresholdForStopped: 2)
        let r1 = matcher.buildReadings(entries: [:], hasTailnetInterface: true, tcpProbeResults: [:])
        #expect(r1.first { $0.id == "always-svc" }?.status == .unknown)
        #expect(r1.first { $0.id == "unverified-svc" }?.status == .notConfigured)
        #expect(r1.first { $0.id == "sched-svc" }?.status == .idle)

        let r2 = matcher.buildReadings(entries: [:], hasTailnetInterface: true, tcpProbeResults: [:])
        #expect(r2.first { $0.id == "always-svc" }?.status == .stopped)
        #expect(r2.first { $0.id == "unverified-svc" }?.status == .notConfigured)
    }

    @Test("Rule decoding supports legacy single-object match, string argumentsContain, LiveDub JSON, and validation rejects bad rules")
    func ruleDecodingAndValidation() throws {
        let json = #"""
        {
          "version": 2,
          "services": [
            {
              "id": "legacy",
              "displayName": "Legacy",
              "shortName": "LG",
              "match": { "argumentsContain": "single-needle" }
            },
            {
              "id": "livedub",
              "displayName": "LiveDub",
              "shortLabel": "LD",
              "enabled": true,
              "expected": "always",
              "verified": true,
              "launchdLabel": "com.peter.yt-live-translate",
              "match": {
                "anyOf": [
                  { "executablePathRegex": "/YTTranslateServer\\.app/Contents/MacOS/YTTranslateServer$" },
                  { "executableNameRegex": "^YTTranslateServer$" },
                  {
                    "executablePathRegex": "/(Python|python3(\\.[0-9]+)?)$",
                    "argumentsContain": ["server.worker", "yt-live-translate"]
                  }
                ]
              }
            },
            {
              "id": "bad-regex",
              "displayName": "Bad Regex",
              "shortLabel": "BR",
              "match": { "anyOf": [{ "argumentsRegex": "(" }] }
            },
            {
              "id": "empty-clause",
              "displayName": "Empty",
              "shortLabel": "EM",
              "match": { "anyOf": [{}] }
            },
            {
              "id": "bad-label",
              "displayName": "Bad Label",
              "shortLabel": "toolong",
              "match": { "anyOf": [{ "executableNameRegex": "^foo$" }] }
            }
          ]
        }
        """#
        let decoded = try JSONDecoder().decode(MonitorConfig.self, from: Data(json.utf8))
        #expect(decoded.services.count == 5)
        #expect(decoded.services[0].shortLabel == "LG")
        #expect(decoded.services[0].match.anyOf.first?.argumentsContain == ["single-needle"])
        #expect(decoded.services[1].id == "livedub")
        #expect(decoded.services[1].verified)
        #expect(decoded.services[1].launchdLabel == "com.peter.yt-live-translate")
        #expect(decoded.services[1].match.anyOf.last?.argumentsContain == ["server.worker", "yt-live-translate"])

        let matcher = ServiceMatcher()
        let report = matcher.reload(rules: decoded.services)
        #expect(report.activeCount == 2)
        #expect(report.rejectedRules.count == 3)

        // > 64 enabled rules rejects extras
        let many = (0..<70).map { i in
            ServiceRule(
                id: "s\(i)",
                displayName: "Service \(i)",
                shortLabel: "S\(i % 10)",
                match: MatchSpec(anyOf: [MatchClause(executableNameRegex: "^s\(i)$")])
            )
        }
        let manyReport = matcher.reload(rules: many)
        #expect(manyReport.activeCount == 64)
        #expect(manyReport.rejectedRules.count == 6)
    }
}
