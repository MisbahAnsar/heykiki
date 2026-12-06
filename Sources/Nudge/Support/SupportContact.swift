import AppKit
import Darwin
import NudgeCore

/// Opens the X conversation from Settings and the menu bar. Bug reports also copy a short diagnostic first.
enum SupportContact {
    static func reportBug(handsFree: Bool, claudeCode: Bool) {
        copy(SupportLinks.diagnostic(version: versionText, macOS: macOSVersion, model: macModel(), handsFree: handsFree, claudeCode: claudeCode))
        openContact()
    }

    static func suggestFeature() { openContact() }

    static var versionText: String {
        AppVersionText.display(
            short: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
    }

    private static var macOSVersion: String { ProcessInfo.processInfo.operatingSystemVersionString }

    private static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private static func openContact() {
        guard let url = SupportLinks.contactURL() else { return }
        NSWorkspace.shared.open(url)
    }

    /// `hw.model`, for example "Mac14,6". Not the computer name.
    static func macModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 else { return "unknown" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "unknown" }
        let model = String(cString: bytes).trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? "unknown" : model
    }
}
