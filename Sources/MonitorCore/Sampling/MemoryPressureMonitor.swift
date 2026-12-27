import Dispatch
import Foundation

/// Event-driven memory pressure monitor. Zero polling cost.
public final class MemoryPressureMonitor {
    private let source: DispatchSourceMemoryPressure
    public private(set) var currentLevel: Int

    public init(queue: DispatchQueue, onChange: @escaping (Int) -> Void) {
        self.currentLevel = Int(Sysctl.int32("kern.memorystatus_vm_pressure_level") ?? 1)
        let src = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: queue
        )
        self.source = src
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            let event = src.data
            let level: Int
            if event.contains(.critical) {
                level = 4
            } else if event.contains(.warning) {
                level = 2
            } else {
                level = 1
            }
            if level != self.currentLevel {
                self.currentLevel = level
                onChange(level)
            }
        }
        src.activate()
    }

    deinit {
        source.setEventHandler(handler: nil)
        source.cancel()
    }
}
