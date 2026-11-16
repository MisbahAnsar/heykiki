import os

enum Log {
    static let app = Logger(subsystem: "lol.heykiki.app", category: "app")
    static let window = Logger(subsystem: "lol.heykiki.app", category: "window")
    static let media = Logger(subsystem: "lol.heykiki.app", category: "media")
}
