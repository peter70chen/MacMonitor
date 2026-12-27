import AppKit
import Darwin
import Foundation
import MonitorCore

private func acquireSingleInstanceLock() -> Int32? {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    let dir = support.appendingPathComponent("MBPServerMonitor", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let lockPath = dir.appendingPathComponent(".instance.lock").path
    let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { return nil }
    if flock(fd, LOCK_EX | LOCK_NB) != 0 {
        close(fd)
        return nil
    }
    return fd
}

let args = CommandLine.arguments
if args.contains("--once") || args.contains("--dump-once") {
    let bundled = Bundle.main.url(forResource: "services.default", withExtension: "json")
    let store = ConfigStore(configURL: ConfigStore.defaultConfigURL(), bundledDefaultURL: bundled)
    let loaded = store.load()
    let output = SamplingEngine.runOnceDiagnostic(config: loaded.config, intervalSeconds: 1.0)
    print(output)
    exit(0)
}

// Single-instance check: exit(0) on duplicate so launchd KeepAlive(SuccessfulExit=false) does not loop.
guard let lockFD = acquireSingleInstanceLock() else {
    exit(0)
}
// Keep lockFD open for the lifetime of the process.
_ = lockFD

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
