import SwiftUI
import NudgeCore

/// Settings › About › Diagnostics: where HeyKiki's local error log lives, how big it is, and a button to show it
/// in Finder. Returns `Section` content for a grouped `Form` (contract 5.6). Nothing here sends anything.
struct DiagnosticsSettingsSection: View {
    @LocalState private var size = 0
    @LocalState private var crashes: [String] = []

    var body: some View {
        Section("Diagnostics") {
            LabeledContent {
                Button("Reveal logs") { ErrorLog.reveal() }
                    .buttonStyle(KikiSecondaryButton(compact: true))
                    .accessibilityLabel("Reveal logs in Finder")
                    .accessibilityHint("Opens the folder with HeyKiki's error log")
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Error log")
                    Text("HeyKiki keeps a small log of errors on this Mac (\(LogRotation.sizeLabel(bytes: size))). It never includes what you say, copy or ask, and nothing is sent anywhere.")
                        .font(.caption).foregroundStyle(Kiki.ink2)
                }
            }
            .accessibilityElement(children: .contain)
            if !crashes.isEmpty {
                LabeledContent {
                    Button("Show reports") { NSWorkspace.shared.open(ErrorLog.crashReportsDirectory) }
                        .buttonStyle(KikiSecondaryButton(compact: true))
                        .accessibilityLabel("Show crash reports in Finder")
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Crash reports")
                        Text(crashes.count == 1 ? "macOS saved 1 crash report for HeyKiki." : "macOS saved \(crashes.count) crash reports for HeyKiki.")
                            .font(.caption).foregroundStyle(Kiki.ink2)
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        let (s, c) = await Task.detached(priority: .utility) { (ErrorLog.totalSize(), ErrorLog.crashReports()) }.value
        size = s
        crashes = c
    }
}
