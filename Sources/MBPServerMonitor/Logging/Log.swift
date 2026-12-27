import Foundation
import OSLog

enum Log {
    static let subsystem = "com.peter.mbp-server-monitor"

    static let lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
    static let sampling = Logger(subsystem: subsystem, category: "sampling")
    static let window = Logger(subsystem: subsystem, category: "window")
    static let services = Logger(subsystem: subsystem, category: "services")
    static let config = Logger(subsystem: subsystem, category: "config")
}
