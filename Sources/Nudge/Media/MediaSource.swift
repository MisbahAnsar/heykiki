import Foundation
import NudgeCore

enum MediaSourceEvent {
    case update(NowPlaying)
    case remove(instanceID: String)
    case removeAll(prefix: String)
    case problem(IslandNotice)
}

/// A provider of now-playing information and playback control.
@MainActor
protocol MediaSource: AnyObject {
    var name: String { get }
    var onEvent: ((MediaSourceEvent) -> Void)? { get set }
    func start()
    func stop()
    func owns(_ instanceID: String) -> Bool
    func perform(_ command: MediaCommand, on item: NowPlaying)
}
