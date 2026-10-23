import os

enum Log {
    static let app = Logger(subsystem: "com.misbah.nudge", category: "app")
    static let window = Logger(subsystem: "com.misbah.nudge", category: "window")
    static let media = Logger(subsystem: "com.misbah.nudge", category: "media")
}
