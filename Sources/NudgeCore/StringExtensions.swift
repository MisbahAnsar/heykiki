import Foundation

public extension StringProtocol {
    /// The text with its first character uppercased ("hello world" -> "Hello world").
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
