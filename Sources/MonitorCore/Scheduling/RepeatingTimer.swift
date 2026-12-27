import Dispatch
import Foundation

public protocol TimerControlling: AnyObject {
    var isArmed: Bool { get }
    func setHandler(_ handler: @escaping () -> Void)
    func arm(interval: DispatchTimeInterval, leeway: DispatchTimeInterval, fireNow: Bool)
    func disarm()
}

/// Strictly confined to the scheduler serial queue.
/// Calls `activate()` exactly once in `init` and uses `.distantFuture` scheduling to pause,
/// avoiding unbalanced suspend/resume and cancel-while-suspended crashes.
public final class RepeatingTimer: TimerControlling {
    private let source: DispatchSourceTimer
    public private(set) var isArmed = false

    public init(queue: DispatchQueue, handler: (() -> Void)? = nil) {
        let src = DispatchSource.makeTimerSource(flags: [], queue: queue)
        self.source = src
        if let handler {
            src.setEventHandler(handler: handler)
        }
        src.schedule(deadline: .distantFuture, repeating: .never)
        src.activate()
    }

    public func setHandler(_ handler: @escaping () -> Void) {
        source.setEventHandler(handler: handler)
    }

    public func arm(interval: DispatchTimeInterval, leeway: DispatchTimeInterval, fireNow: Bool) {
        source.schedule(
            deadline: fireNow ? .now() : .now() + interval,
            repeating: interval,
            leeway: leeway
        )
        isArmed = true
    }

    public func disarm() {
        source.schedule(deadline: .distantFuture, repeating: .never)
        isArmed = false
    }

    deinit {
        source.setEventHandler(handler: nil)
        source.cancel()
    }
}
