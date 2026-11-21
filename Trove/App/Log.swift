import os

/// Subsystem loggers. Read on a simulator with:
/// xcrun simctl spawn <udid> log show --last 5m --predicate 'subsystem == "com.rs.trove"'
enum Log {
    static let player = Logger(subsystem: "com.rs.trove", category: "player")
    static let subs = Logger(subsystem: "com.rs.trove", category: "subtitles")
    static let perf = Logger(subsystem: "com.rs.trove", category: "perf")
    static let sync = Logger(subsystem: "com.rs.trove", category: "sync")
}
