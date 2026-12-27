import Dispatch
import Foundation
import Testing
@testable import MonitorCore

final class FakeTimer: TimerControlling {
    var isArmed = false
    var armCalls: [(interval: DispatchTimeInterval, leeway: DispatchTimeInterval, fireNow: Bool)] = []
    var disarmCount = 0
    var handler: (() -> Void)?

    func setHandler(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    func arm(interval: DispatchTimeInterval, leeway: DispatchTimeInterval, fireNow: Bool) {
        isArmed = true
        armCalls.append((interval, leeway, fireNow))
    }

    func disarm() {
        isArmed = false
        disarmCount += 1
    }

    func fire() {
        handler?()
    }
}

final class FakeTickSink: SamplingTickSink {
    var resetCount = 0
    var activeTicks: [UInt64] = []
    var backgroundScans = 0

    func resetBaselines() { resetCount += 1 }
    func performActiveTick(tickIndex: UInt64) { activeTicks.append(tickIndex) }
    func performBackgroundServiceScan() { backgroundScans += 1 }
}

@Suite("ActivityGate, RepeatingTimer, and SamplingScheduler Tests")
struct ActivityGateAndTimerTests {
    @Test("All 64 combinations of the 6 primary ActivityInputs match specification")
    func all64Combinations() {
        for mask in 0..<64 {
            let screensAsleep = (mask & 1) != 0
            let screenLocked = (mask & 2) != 0
            let systemSleeping = (mask & 4) != 0
            let sessionActive = (mask & 8) != 0
            let noDisplay = (mask & 16) != 0
            let panelOccluded = (mask & 32) != 0

            let inputs = ActivityInputs(
                screensAsleep: screensAsleep,
                screenLocked: screenLocked,
                systemSleeping: systemSleeping,
                sessionActive: sessionActive,
                noDisplay: noDisplay,
                panelOccluded: panelOccluded
            )
            let expected: ActivityMode
            if screensAsleep || screenLocked || systemSleeping || !sessionActive || noDisplay {
                expected = .dormant
            } else if panelOccluded {
                expected = .background
            } else {
                expected = .active
            }
            #expect(inputs.mode == expected)
        }
    }

    @Test("Status menu open overrides occlusion when screen is awake and unlocked")
    func statusMenuOverride() {
        let occludedWithMenu = ActivityInputs(panelOccluded: true, statusMenuOpen: true)
        #expect(occludedWithMenu.mode == .active)

        let asleepWithMenu = ActivityInputs(screensAsleep: true, panelOccluded: true, statusMenuOpen: true)
        #expect(asleepWithMenu.mode == .dormant)
    }

    @Test("RepeatingTimer survives 1000 disarms, 10000 arm/disarm cycles, and deinit while disarmed")
    func repeatingTimerStressAndFiring() {
        let queue = DispatchQueue(label: "test.repeating.timer")
        var timer: RepeatingTimer? = RepeatingTimer(queue: queue) {}
        queue.sync {
            for _ in 0..<1000 { timer?.disarm() }
            for i in 0..<10_000 {
                if i % 2 == 0 {
                    timer?.arm(interval: .seconds(60), leeway: .milliseconds(10), fireNow: false)
                } else {
                    timer?.disarm()
                }
            }
            timer?.disarm()
        }
        // Deinit while disarmed must not trap
        timer = nil

        // Arm at 15ms and confirm firing, then disarm and confirm silence
        let lock = NSLock()
        var fireCount = 0
        let liveTimer = RepeatingTimer(queue: queue) {
            lock.lock()
            fireCount += 1
            lock.unlock()
        }
        queue.sync {
            liveTimer.arm(interval: .milliseconds(15), leeway: .milliseconds(1), fireNow: false)
        }
        Thread.sleep(forTimeInterval: 0.14)
        queue.sync { liveTimer.disarm() }
        lock.lock()
        let countAfterArm = fireCount
        lock.unlock()
        #expect(countAfterArm >= 5 && countAfterArm <= 14)

        Thread.sleep(forTimeInterval: 0.12)
        lock.lock()
        let countAfterDisarm = fireCount
        lock.unlock()
        #expect(countAfterDisarm == countAfterArm)
    }

    @Test("SamplingScheduler transitions: active -> background -> dormant -> active")
    func schedulerTransitions() {
        let timer = FakeTimer()
        let sink = FakeTickSink()
        let scheduler = SamplingScheduler(timer: timer, sink: sink, fastSeconds: 2)

        // dormant -> active: resetBaselines + fireNow == true
        scheduler.transition(to: .active)
        #expect(sink.resetCount == 1)
        #expect(timer.armCalls.last?.fireNow == true)
        #expect(timer.armCalls.last?.interval == .seconds(2))
        timer.fire()
        #expect(sink.activeTicks == [0])

        // active -> background: 30s interval, only background service scan
        scheduler.transition(to: .background)
        #expect(timer.armCalls.last?.interval == .seconds(30))
        timer.fire()
        #expect(sink.backgroundScans == 1)
        #expect(sink.activeTicks == [0])

        // background -> dormant: disarm called, no sampling
        scheduler.transition(to: .dormant)
        #expect(timer.disarmCount == 1)
        #expect(!timer.isArmed)
        timer.fire()
        #expect(sink.backgroundScans == 1)
        #expect(sink.activeTicks == [0])

        // dormant -> active again
        scheduler.transition(to: .active)
        #expect(sink.resetCount == 2)
        #expect(timer.armCalls.last?.fireNow == true)
    }
}
