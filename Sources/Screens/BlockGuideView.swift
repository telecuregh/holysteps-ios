import SwiftUI

/// Freedom's card for the fallback guide, shown while the on-phone site blocker is unavailable.
struct BlockGuideCard: View {
    var body: some View {
        NavigationLink { BlockGuideView() } label: {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        T(BlockGuide.cardTitle).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                    }
                    T(BlockGuide.cardBody).font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// The guide: numbered steps in plain text (no links), then the honest notes.
struct BlockGuideView: View {
    var body: some View {
        ZStack {
            HSBackground().appScreen("freedom_block_guide")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T(BlockGuide.title).font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T(BlockGuide.intro).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    ForEach(Array(BlockGuide.steps.enumerated()), id: \.offset) { i, s in
                        GlassCard {
                            HStack(alignment: .top, spacing: 12) {
                                IconBadge(symbol: s.icon, size: 36)
                                VStack(alignment: .leading, spacing: 4) {
                                    D("\(i + 1). " + tr(s.title)).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                    T(s.body).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("Good to know").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            ForEach(BlockGuide.notes, id: \.self) { n in
                                HStack(alignment: .top, spacing: 6) { D("•").foregroundStyle(HS.textMuted); T(n).fixedSize(horizontal: false, vertical: true) }
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
