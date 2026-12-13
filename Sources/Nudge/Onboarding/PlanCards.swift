import SwiftUI
import AppKit
import NudgeCore

/// Basic / Pro cards with monthly or yearly, used in Settings › Pro.
struct PlanCards: View {
    var yearly: Bool
    var onYearly: (Bool) -> Void
    var current: PlanTier = .none
    /// Off where the buy buttons sit elsewhere (the activation card).
    var showsButtons = true

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                pill("Monthly", on: !yearly) { onYearly(false) }
                pill("Yearly · save 13%", on: yearly) { onYearly(true) }
            }
            .kpadding(3)
            .background(Capsule().fill(Kiki.selection))
            HStack(alignment: .top, spacing: 10) {
                card(tier: .basic,
                     price: yearly ? PlanCatalog.basicYearlyPrice : PlanCatalog.basicMonthlyPrice,
                     credits: yearly ? "Billed yearly" : "Billed monthly",
                     points: [
                            "Notch command panel",
                            "Typed chat and smart actions",
                            "Spotify and Apple Music",
                            "Focus timers and saved notes",
                            "Ask about your screen or selection",
                        ],
                     product: yearly ? PlanCatalog.basicYearly : PlanCatalog.basicMonthly)
                card(tier: .pro,
                     price: yearly ? PlanCatalog.proYearlyPrice : PlanCatalog.proMonthlyPrice,
                     credits: yearly ? "Billed yearly" : "Billed monthly",
                     points: [
                            "Everything in Basic",
                            "Kiki talks back",
                            "Voice commands, higher daily limits",
                            "Voice choice and spoken alerts",
                            "7-day free trial of Pro",
                        ],
                     product: yearly ? PlanCatalog.proYearly : PlanCatalog.proMonthly,
                     trial: true)
            }
        }
    }

    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .kfont(12, .semibold, design: .rounded)
                .foregroundStyle(on ? Kiki.onPrimary : Kiki.ink2)
                .kpadding(.horizontal, 14).kpadding(.vertical, 6)
                .background(Capsule().fill(on ? Kiki.ink : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private func card(tier: PlanTier, price: String, credits: String, points: [String], product: String, trial: Bool = false) -> some View {
        let selected = current == tier
        return VStack(alignment: .leading, spacing: 10) {
            Text(tier.label).kfont(12.5, .semibold).foregroundStyle(Kiki.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("$\(price)").kfont(32, .bold).foregroundStyle(Kiki.ink)
                Text(yearly ? "a year" : "a month").kfont(12.5).foregroundStyle(Kiki.ink3)
            }
            Text(credits).kfont(11).foregroundStyle(Kiki.ink3)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(points, id: \.self) { p in
                    Label(p, systemImage: "checkmark")
                        .kfont(12).foregroundStyle(Kiki.ink2)
                        .labelStyle(.titleAndIcon)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if showsButtons {
                Button(trial && current != .pro ? "Start 7-day trial" : (selected ? "Current plan" : "Choose \(tier.label)")) {
                    NSWorkspace.shared.open(URL(string: PlanCatalog.checkoutURL(productID: product))!)
                }
                .buttonStyle(KikiPrimaryButton(compact: true))
                .disabled(selected)
                .kpadding(.top, 6)
            }
        }
        .kpadding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kikiGlass(radius: 16, opacity: selected ? 0.9 : 0.7, shadow: selected)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(selected ? Kiki.ink : Kiki.line, lineWidth: selected ? 2 : 1))
    }
}
