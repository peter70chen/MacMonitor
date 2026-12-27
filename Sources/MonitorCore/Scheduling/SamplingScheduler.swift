import Dispatch
import Foundation

public protocol SamplingTickSink: AnyObject {
    func resetBaselines()
    func performActiveTick(tickIndex: UInt64)
    func performBackgroundServiceScan()
}

/// Pure scheduling state machine confined to `samplingQueue`.
public final class SamplingScheduler {
    private let timer: TimerControlling
    private weak var sink: SamplingTickSink?
    public private(set) var mode: ActivityMode = .dormant
    private var fastSeconds: Int
    private var activeTickCount: UInt64 = 0

    public init(
        timer: TimerControlling,
        sink: SamplingTickSink,
        fastSeconds: Int = 2
    ) {
        self.timer = timer
        self.sink = sink
        self.fastSeconds = max(1, fastSeconds)
        timer.setHandler { [weak self] in
            self?.handleTimerFired()
        }
    }

    public func updateFastInterval(seconds: Int) {
        fastSeconds = max(1, seconds)
        if mode == .active {
            timer.arm(
                interval: .seconds(fastSeconds),
                leeway: .milliseconds(200),
                fireNow: false
            )
        }
    }

    public func transition(to newMode: ActivityMode) {
        guard newMode != mode else { return }
        let previous = mode
        mode = newMode

        switch newMode {
        case .dormant:
            timer.disarm()
        case .background:
            timer.arm(
                interval: .seconds(30),
                leeway: .seconds(5),
                fireNow: previous == .dormant
            )
        case .active:
            sink?.resetBaselines()
            activeTickCount = 0
            timer.arm(
                interval: .seconds(fastSeconds),
                leeway: .milliseconds(200),
                fireNow: true
            )
        }
    }

    public func triggerImmediateRefresh() {
        guard mode != .dormant else { return }
        if mode == .active {
            handleTimerFired()
        } else {
            sink?.performBackgroundServiceScan()
        }
    }

    public func handleTimerFired() {
        switch mode {
        case .dormant:
            break
        case .background:
            sink?.performBackgroundServiceScan()
        case .active:
            let idx = activeTickCount
            activeTickCount &+= 1
            sink?.performActiveTick(tickIndex: idx)
        }
    }
}
