import SwiftUI
import AppKit
import NudgeCore

/// The license key field used in the welcome tour and Settings › Pro. Return or Activate checks the key with the
/// server at once; on success the app unlocks without a restart (LicenseManager.onChange).
struct LicenseKeyField: View {
    @ObservedObject var license: LicenseManager
    var autofocus = false
    /// Bumped by an "Enter license key" button to move the cursor into the field.
    var focusRequest = 0
    @LocalState private var key = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Paste your license key", text: $key)
                    .textFieldStyle(.plain).kfont(12.5, design: .monospaced)
                    .textCase(nil)   // the tour lowercases its copy; a key is shown as typed
                    .focused($focused)
                    .kpadding(.horizontal, 10).kframe(height: 30)
                    .kikiField()
                    .onSubmit { activate() }
                    .onChange(of: key) { _, new in
                        let t = LicensePolicy.normalize(new)
                        if t != new { key = t }
                    }
                    .accessibilityLabel("License key")
                Button(license.busy ? "Checking…" : "Activate") { activate() }
                    .buttonStyle(KikiPrimaryButton(compact: true))
                    .disabled(license.busy || LicensePolicy.normalize(key).isEmpty)
            }
            if let m = license.message {
                Label(m, systemImage: "exclamationmark.triangle.fill")
                    .kfont(11.5, .medium).foregroundStyle(Kiki.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if autofocus { DispatchQueue.main.async { focused = true } } }
        .onChange(of: focusRequest) { _, _ in focused = true }
    }

    private func activate() {
        let k = LicensePolicy.normalize(key)
        guard !k.isEmpty, !license.busy else { return }
        if k != key { key = k }
        Task { await license.activate(k); if license.isActive { key = "" } }
    }
}

/// Confirmation shown where the key was entered, the moment the app unlocks.
struct UnlockedCard: View {
    var tier: PlanTier

    var body: some View {
        HStack(spacing: 14) {
            KikiIcon(symbol: "checkmark.seal.fill", size: 32)
                .foregroundStyle(Kiki.green)
            VStack(alignment: .leading, spacing: 3) {
                Text(Activation.unlockedTitle(tier)).kfont(16, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                Text(Activation.unlockedText).kfont(12.5).foregroundStyle(Kiki.ink2)
            }
            Spacer(minLength: 0)
        }
        .kpadding(16).kikiGlass(radius: 16, opacity: 0.85)
        .accessibilityElement(children: .combine)
    }
}

/// Settings › Pro without a plan: why the notch is missing, and every way to turn it on.
struct ActivationCard: View {
    @ObservedObject var license: LicenseManager
    var yearly: Bool
    @LocalState private var focusRequest = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                KikiIconTile(symbol: "lock.fill", tint: .orange, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Activation.bannerTitle).kfont(16, .semibold, design: .rounded).foregroundStyle(Kiki.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(Activation.bannerText).kfont(12).foregroundStyle(Kiki.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Button(Activation.title(.startTrial)) { open(.startTrial) }
                    .buttonStyle(KikiPrimaryButton(compact: true))
                Button(Activation.title(.getBasic, yearly: yearly)) { open(.getBasic) }
                    .buttonStyle(KikiSecondaryButton(compact: true))
                Button("Enter license key") { focusRequest += 1 }
                    .buttonStyle(KikiSecondaryButton(compact: true))
            }
            LicenseKeyField(license: license, focusRequest: focusRequest)
            HStack(spacing: 8) {
                Text("Already paid? Your key is in your purchase email and on your account page.")
                    .kfont(11.5).foregroundStyle(Kiki.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Manage account") { NSWorkspace.shared.open(Activation.accountURL) }
                    .buttonStyle(KikiSecondaryButton(compact: true))
            }
            if license.record != nil && !license.isActive {
                HStack(spacing: 8) {
                    Text(license.isRejected ? LicenseManager.rejectedMessage
                         : "This Mac has a license that couldn't be checked for a week. Connect to the internet, then check again.")
                        .kfont(11.5, .medium).foregroundStyle(Kiki.amber)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(license.busy ? "Checking…" : "Check again") { Task { await license.revalidate(force: true) } }
                        .buttonStyle(KikiSecondaryButton(compact: true)).disabled(license.busy)
                }
            }
        }
        .kpadding(16).kikiGlass(radius: 16, opacity: 0.85)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Kiki.sun.opacity(0.7), lineWidth: 1.5))
    }

    private func open(_ action: Activation.Action) {
        if let url = Activation.checkoutURL(action, yearly: yearly) { NSWorkspace.shared.open(url) }
    }
}
