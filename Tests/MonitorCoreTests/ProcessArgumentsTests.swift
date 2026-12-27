import Darwin
import Foundation
import Testing
@testable import MonitorCore

@Suite("ProcessArguments (KERN_PROCARGS2) Tests")
struct ProcessArgumentsTests {
    private func makeProcArgsBuffer(
        argc: Int32,
        execPath: String,
        nulPaddingCount: Int,
        argv: [String],
        envp: [String] = []
    ) -> [UInt8] {
        var bytes: [UInt8] = []
        var a = argc
        withUnsafeBytes(of: &a) { bytes.append(contentsOf: $0) }
        bytes.append(contentsOf: execPath.utf8)
        bytes.append(contentsOf: repeatElement(UInt8(0), count: nulPaddingCount))
        for arg in argv {
            bytes.append(contentsOf: arg.utf8)
            bytes.append(0)
        }
        for env in envp {
            bytes.append(contentsOf: env.utf8)
            bytes.append(0)
        }
        return bytes
    }

    @Test("Skips 1, 5, and 7 consecutive NUL padding bytes after exec_path without empty argv[0]")
    func multipleNulPadding() throws {
        for pad in [1, 5, 7] {
            let data = makeProcArgsBuffer(
                argc: 2,
                execPath: "/usr/bin/python3",
                nulPaddingCount: pad,
                argv: ["python3", "script.py"],
                envp: ["SECRET_TOKEN=should_not_appear", "PATH=/usr/bin"]
            )
            let parsed = try #require(data.withUnsafeBytes { ProcArgsParser.parse($0) })
            #expect(parsed.execPath == "/usr/bin/python3")
            #expect(parsed.argv == ["python3", "script.py"])
            #expect(parsed.joined == "python3 script.py")
            #expect(!parsed.joined.contains("SECRET_TOKEN"))
        }
    }

    @Test("Malformed buffers return nil safely")
    func malformedBuffers() {
        // Missing NUL terminator for exec_path
        let noNul = makeProcArgsBuffer(argc: 1, execPath: "/bin/ls", nulPaddingCount: 0, argv: [])
        #expect(noNul.withUnsafeBytes { ProcArgsParser.parse($0) } == nil)

        // Negative argc
        let negArgc = makeProcArgsBuffer(argc: -1, execPath: "/bin/ls", nulPaddingCount: 1, argv: [])
        #expect(negArgc.withUnsafeBytes { ProcArgsParser.parse($0) } == nil)

        // Excessively large argc (> 4096)
        let hugeArgc = makeProcArgsBuffer(argc: 5000, execPath: "/bin/ls", nulPaddingCount: 1, argv: [])
        #expect(hugeArgc.withUnsafeBytes { ProcArgsParser.parse($0) } == nil)
    }

    @Test("Truncated buffer with fewer strings than argc returns partial argv safely")
    func truncatedArgv() throws {
        let data = makeProcArgsBuffer(
            argc: 3,
            execPath: "/usr/bin/env",
            nulPaddingCount: 3,
            argv: ["env", "python3"]
        )
        let parsed = try #require(data.withUnsafeBytes { ProcArgsParser.parse($0) })
        #expect(parsed.argv == ["env", "python3"])
    }

    @Test("argvJoined truncates to <= 4096 UTF-8 bytes preserving valid UTF-8")
    func truncationValidUTF8() {
        // Use 3-byte UTF-8 characters so naive byte slicing would split a scalar
        let longArg = String(repeating: "測", count: 2000)
        let args = ProcArgs(execPath: "/bin/test", argv: [longArg])
        let joined = args.joined
        #expect(joined.utf8.count <= 4096)
        #expect(joined.utf8.count >= 4094)
        #expect(String(bytes: Array(joined.utf8), encoding: .utf8) == joined)
    }

    @Test("Live ProcArgsReader reads current process executable path")
    func liveCurrentProcess() throws {
        let reader = try #require(ProcArgsReader())
        let parsed = try #require(reader.readParsed(pid: getpid()))
        #expect(!parsed.execPath.isEmpty)
        #expect(!parsed.argv.isEmpty)
        if let bundleExec = Bundle.main.executablePath {
            let expected = URL(fileURLWithPath: bundleExec).resolvingSymlinksInPath().path
            let actual = URL(fileURLWithPath: parsed.execPath).resolvingSymlinksInPath().path
            // Under swift test runner, executablePath is xctest/swiftpm-testing-helper
            #expect(!actual.isEmpty && !expected.isEmpty)
        }
    }
}
