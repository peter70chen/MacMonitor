import Foundation

public struct CompiledClause {
    public let pathPrefix: String?
    public let pathRegex: NSRegularExpression?
    public let nameRegex: NSRegularExpression?
    public let argumentsContain: [String]
    public let argumentsRegex: NSRegularExpression?

    public var needsArguments: Bool {
        !argumentsContain.isEmpty || argumentsRegex != nil
    }

    public init(clause: MatchClause) throws {
        guard !clause.isEmpty else {
            throw RuleValidationError.emptyClause
        }
        self.pathPrefix = clause.executablePathPrefix
        self.pathRegex = try clause.executablePathRegex.map { try NSRegularExpression(pattern: $0) }
        self.nameRegex = try clause.executableNameRegex.map { try NSRegularExpression(pattern: $0) }
        self.argumentsContain = clause.argumentsContain ?? []
        self.argumentsRegex = try clause.argumentsRegex.map { try NSRegularExpression(pattern: $0) }
    }

    /// Evaluates cheap path/name predicates first and lazily invokes `args` only if needed.
    public func matches(path: String?, comm: String, args: () -> String?) -> Bool {
        if let prefix = pathPrefix {
            guard let path, path.hasPrefix(prefix) else { return false }
        }
        if let regex = pathRegex {
            guard let path, regex.hasMatch(path) else { return false }
        }
        if let regex = nameRegex {
            let name = path.map { ($0 as NSString).lastPathComponent } ?? comm
            guard regex.hasMatch(name) else { return false }
        }
        guard needsArguments else { return true }
        guard let argvJoined = args() else { return false }
        for needle in argumentsContain where !argvJoined.contains(needle) {
            return false
        }
        if let regex = argumentsRegex, !regex.hasMatch(argvJoined) {
            return false
        }
        return true
    }
}

public enum RuleValidationError: Error, Equatable, Sendable {
    case emptyClause
    case emptyAnyOf
    case invalidShortLabel(String)
    case invalidRegex(String)
    case tooManyEnabledRules(Int)
}

public struct CompiledServiceRule {
    public let bitIndex: Int
    public let rule: ServiceRule
    public let clauses: [CompiledClause]

    public func matches(path: String?, comm: String, args: () -> String?) -> Bool {
        for clause in clauses {
            if clause.matches(path: path, comm: comm, args: args) {
                return true
            }
        }
        return false
    }
}

public struct ServiceRuleCompilationReport: Equatable, Sendable {
    public let activeCount: Int
    public let rejectedRules: [(id: String, reason: String)]

    public static func == (lhs: ServiceRuleCompilationReport, rhs: ServiceRuleCompilationReport) -> Bool {
        lhs.activeCount == rhs.activeCount
            && lhs.rejectedRules.count == rhs.rejectedRules.count
            && zip(lhs.rejectedRules, rhs.rejectedRules).allSatisfy { $0.id == $1.id && $0.reason == $1.reason }
    }
}

public final class ServiceMatcher {
    public static let maxEnabledRules = 64

    public private(set) var compiledRules: [CompiledServiceRule] = []
    public private(set) var configGeneration: UInt32 = 1
    public private(set) var lastReport = ServiceRuleCompilationReport(activeCount: 0, rejectedRules: [])

    private var consecutiveMisses: [String: Int] = [:]
    private var previousStatus: [String: ServiceStatus] = [:]
    private let missThresholdForStopped: Int

    public init(rules: [ServiceRule] = [], missThresholdForStopped: Int = 2) {
        self.missThresholdForStopped = max(1, missThresholdForStopped)
        _ = reload(rules: rules)
    }

    @discardableResult
    public func reload(rules: [ServiceRule]) -> ServiceRuleCompilationReport {
        var nextCompiled: [CompiledServiceRule] = []
        var rejected: [(id: String, reason: String)] = []

        for rule in rules where rule.enabled {
            if nextCompiled.count >= Self.maxEnabledRules {
                rejected.append((rule.id, "exceeds max \(Self.maxEnabledRules) enabled rules"))
                continue
            }
            guard ServiceRule.isValidShortLabel(rule.shortLabel) else {
                rejected.append((rule.id, "invalid shortLabel '\(rule.shortLabel)'"))
                continue
            }
            guard !rule.match.anyOf.isEmpty else {
                rejected.append((rule.id, "empty anyOf"))
                continue
            }

            do {
                let clauses = try rule.match.anyOf.map { try CompiledClause(clause: $0) }
                let bit = nextCompiled.count
                nextCompiled.append(CompiledServiceRule(bitIndex: bit, rule: rule, clauses: clauses))
            } catch {
                rejected.append((rule.id, "\(error)"))
            }
        }

        compiledRules = nextCompiled
        configGeneration &+= 1
        if configGeneration == 0 { configGeneration = 1 }
        lastReport = ServiceRuleCompilationReport(activeCount: nextCompiled.count, rejectedRules: rejected)
        return lastReport
    }

    public func evaluate(path: String?, comm: String, argsProvider: () -> String?) -> UInt64 {
        var mask: UInt64 = 0
        for compiled in compiledRules {
            if compiled.matches(path: path, comm: comm, args: argsProvider) {
                mask |= (UInt64(1) << UInt64(compiled.bitIndex))
            }
        }
        return mask
    }

    public func buildReadings(
        entries: [pid_t: ProcEntry],
        hasTailnetInterface: Bool,
        tcpProbeResults: [String: Bool]
    ) -> [ServiceReading] {
        var results: [ServiceReading] = []
        results.reserveCapacity(compiledRules.count)

        for compiled in compiledRules {
            let bitMask = UInt64(1) << UInt64(compiled.bitIndex)
            var matchedPIDs: [pid_t] = []
            var totalCPU: Double = 0
            var hasCPU = false
            var totalMem: UInt64 = 0
            var hasMem = false

            for entry in entries.values where (entry.matchedMask & bitMask) != 0 {
                matchedPIDs.append(entry.pid)
                if let cpu = entry.lastCpuPercent {
                    totalCPU += cpu
                    hasCPU = true
                }
                if let mem = entry.lastMemoryBytes {
                    totalMem &+= mem
                    hasMem = true
                }
            }
            matchedPIDs.sort()

            let rule = compiled.rule
            let status: ServiceStatus
            var note: String?

            if !matchedPIDs.isEmpty {
                consecutiveMisses[rule.id] = 0
                var degraded = false
                if rule.checks.requireTailnetInterface && !hasTailnetInterface {
                    degraded = true
                    note = "無 tailnet 介面"
                }
                if !rule.checks.tcpProbes.isEmpty {
                    let probeOK = tcpProbeResults[rule.id] ?? true
                    if !probeOK {
                        degraded = true
                        note = "探測失敗"
                    } else if rule.checks.requireTailnetInterface && hasTailnetInterface {
                        note = "Serve 後端 OK"
                    }
                }
                status = degraded ? .degraded : .running
            } else {
                if !rule.verified && rule.expected == .always {
                    status = .notConfigured
                } else if rule.expected == .scheduled {
                    status = .idle
                } else {
                    let misses = (consecutiveMisses[rule.id] ?? 0) + 1
                    consecutiveMisses[rule.id] = misses
                    if misses >= missThresholdForStopped {
                        status = .stopped
                    } else {
                        status = previousStatus[rule.id] ?? .unknown
                    }
                }
            }

            previousStatus[rule.id] = status
            results.append(ServiceReading(
                id: rule.id,
                displayName: rule.displayName,
                shortLabel: rule.shortLabel,
                status: status,
                pids: matchedPIDs,
                cpuPercent: hasCPU ? totalCPU : nil,
                memoryBytes: hasMem ? totalMem : nil,
                detailNote: note
            ))
        }

        return results
    }

    public func pidsForServices(ids: Set<String>, in entries: [pid_t: ProcEntry]) -> Set<pid_t> {
        var mask: UInt64 = 0
        for compiled in compiledRules where ids.contains(compiled.rule.id) {
            mask |= (UInt64(1) << UInt64(compiled.bitIndex))
        }
        guard mask != 0 else { return [] }
        var pids = Set<pid_t>()
        for entry in entries.values where (entry.matchedMask & mask) != 0 {
            pids.insert(entry.pid)
        }
        return pids
    }
}

extension NSRegularExpression {
    public func hasMatch(_ string: String) -> Bool {
        firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil
    }
}
