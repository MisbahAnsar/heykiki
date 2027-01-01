import Foundation

/// The monitor question on the notch: which screen Kiki should use.
public struct DisplayAsk: Equatable, Sendable {
    public var monitorID: UInt32
    public var monitorTitle: String

    public init(monitorID: UInt32, monitorTitle: String) {
        self.monitorID = monitorID
        self.monitorTitle = StabilityPolicy.monitorTitle(monitorTitle)
    }
}
