import SwiftUI

// Cycle pieces the adult Cycle tab and Teen Mode's My Cycle share, so both look the same.

/// A prediction: a small gold symbol and label, the value big, and one short line under it.
struct CyclePredCard: View {
    let symbol: String
    let label: String
    let value: String
    let range: String

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.scaled(12, weight: .semibold)).foregroundStyle(HS.gold).accessibilityHidden(true)
                    T(label).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(1)
                }
                D(value).font(.hs(22, .semibold).monospacedDigit()).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 4)
                D(range).font(.hs(11).monospacedDigit()).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}
