import OSLog

/// Unified-logging categories. URLs are never logged (hosts are logged `.private`).
nonisolated enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.macloving.browserpick"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let routing = Logger(subsystem: subsystem, category: "routing")
    static let rules = Logger(subsystem: subsystem, category: "rules")
    static let browsers = Logger(subsystem: subsystem, category: "browsers")
    static let perf = Logger(subsystem: subsystem, category: "perf")

    /// Points of interest for Instruments (os_signpost).
    static let signposter = OSSignposter(subsystem: subsystem, category: .pointsOfInterest)
}

/// Launch-stage timing relative to process start (kernel start time), logged at `notice` level.
nonisolated enum LaunchTrace {
    static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let start = info.kp_proc.p_un.__p_starttime
        return Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
    }()

    static func mark(_ stage: StaticString) {
        let elapsed = (Date().timeIntervalSince1970 - processStart) * 1000
        Log.perf.notice("launch +\(elapsed, format: .fixed(precision: 1)) ms: \(stage, privacy: .public)")
    }
}
