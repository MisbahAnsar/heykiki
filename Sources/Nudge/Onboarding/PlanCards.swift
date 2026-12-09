import SwiftUI
import AppKit
import NudgeCore

/// Basic / Pro cards with monthly or yearly, used in the tour and Settings › Pro.
struct PlanCards: View {
    var yearly: Bool
    var onYearly: (Bool) -> Void
    var current: PlanTier = .none
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 8 : 14) {
            HStack(spacing: 0) {
                pill("Monthly", on: !yearly) { onYearly(false) }
                pill("Yearly · save 13%", on: yearly) { onYearly(true) }
            }
            .padding(3)
            .background(Capsule().fill(Kiki.selection))
            HStack(alignment: .top, spacing: 10) {
                card(tier: .basic,
                     price: yearly ? PlanCatalog.basicYearlyPrice : PlanCatalog.basicMonthlyPrice,
                     credits: yearly ? "Billed yearly" : "Billed monthly",
                     points: compact
                        ? ["Command panel, typed chat, music, timers"]
                        : [
                            "Notch command panel",
                            "Typed chat and smart actions",
                            "Spotify and Apple Music",
                            "Focus timers and saved notes",
                            "Daily AI chat cap",
                        ],
                     product: yearly ? PlanCatalog.basicYearly : PlanCatalog.basicMonthly)
                card(tier: .pro,
                     price: yearly ? PlanCatalog.proYearlyPrice : PlanCatalog.proMonthlyPrice,
                     credits: yearly ? "Billed yearly" : "Billed monthly",
                     points: compact
                        ? ["Everything in Basic, plus Kiki talks back"]
                        : [
                            "Everything in Basic",
                            "Kiki talks back",
                            "Voice commands",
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
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(on ? Kiki.onPrimary : Kiki.ink2)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Capsule().fill(on ? Kiki.ink : Color.clear))
        }
        .buttonStyle(.plain)
    }

    private func card(tier: PlanTier, price: String, credits: String, points: [String], product: String, trial: Bool = false) -> some View {
        let selected = current == tier
        return VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Text(tier.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Kiki.ink3)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("$\(price)").font(.system(size: compact ? 28 : 32, weight: .bold)).foregroundStyle(Kiki.ink)
                Text(yearly ? "a year" : "a month").font(.system(size: 12.5)).foregroundStyle(Kiki.ink3)
            }
            Text(credits).font(.system(size: 11)).foregroundStyle(Kiki.ink3)
            VStack(alignment: .leading, spacing: compact ? 3 : 5) {
                ForEach(points, id: \.self) { p in
                    Label(p, systemImage: "checkmark")
                        .font(.system(size: compact ? 11.5 : 12)).foregroundStyle(Kiki.ink2)
                        .labelStyle(.titleAndIcon)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(trial && current != .pro ? "Start 7-day trial" : (selected ? "Current plan" : "Choose \(tier.label)")) {
                NSWorkspace.shared.open(URL(string: PlanCatalog.checkoutURL(productID: product))!)
            }
            .buttonStyle(KikiPrimaryButton(compact: true))
            .disabled(selected)
            .padding(.top, compact ? 4 : 6)
        }
        .padding(compact ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kikiGlass(radius: 16, opacity: selected ? 0.9 : 0.7, shadow: selected)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(selected ? Kiki.ink : Kiki.line, lineWidth: selected ? 2 : 1))
    }
}
