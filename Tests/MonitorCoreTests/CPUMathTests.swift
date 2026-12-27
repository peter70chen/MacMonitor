import Darwin
import Testing
@testable import MonitorCore

@Suite("CPUMath Tests")
struct CPUMathTests {
    @Test("Normal delta calculation including nice ticks")
    func normalDelta() throws {
        // 2 CPUs: [user, system, idle, nice]
        let prev: [UInt32] = [100, 50, 800, 10, 200, 100, 700, 0]
        // CPU0: +20 user, +10 sys, +60 idle, +10 nice (busy=40, total=100)
        // CPU1: +30 user, +20 sys, +50 idle, +0 nice  (busy=50, total=100)
        // Combined: busy=90, user+nice=60, sys=30, total=200 -> 45% total, 30% user, 15% sys
        let cur: [UInt32] = [120, 60, 860, 20, 230, 120, 750, 0]
        let reading = try #require(CPUMath.usage(previous: prev, current: cur, cpuCount: 2))
        #expect(abs(reading.totalPercent - 45.0) < 0.001)
        #expect(abs(reading.userPercent - 30.0) < 0.001)
        #expect(abs(reading.systemPercent - 15.0) < 0.001)
    }

    @Test("32-bit tick counter wrap-around")
    func wrapAround32Bit() throws {
        let prev: [UInt32] = [UInt32.max - 9, 0, UInt32.max - 49, 0]
        // user delta = 20, sys delta = 10, idle delta = 70 -> busy 30 / 100 = 30%
        let cur: [UInt32] = [10, 10, 20, 0]
        let reading = try #require(CPUMath.usage(previous: prev, current: cur, cpuCount: 1))
        #expect(abs(reading.totalPercent - 30.0) < 0.001)
    }

    @Test("Zero total delta returns nil without division by zero")
    func zeroDeltaReturnsNil() {
        let ticks: [UInt32] = [10, 20, 30, 40]
        #expect(CPUMath.usage(previous: ticks, current: ticks, cpuCount: 1) == nil)
    }

    @Test("Mismatched CPU count returns nil")
    func mismatchedLengthReturnsNil() {
        let prev: [UInt32] = [1, 2, 3, 4]
        let cur: [UInt32] = [1, 2, 3, 4, 5, 6, 7, 8]
        #expect(CPUMath.usage(previous: prev, current: cur, cpuCount: 2) == nil)
    }
}
