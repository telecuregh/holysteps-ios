import SwiftUI

/// Full Terms of Service / Privacy Policy, readable natively in-app (not just a web link), with a link to the
/// web copy. Matches Android's LegalScreen.kt: same intro, same section list, same "Questions?" footer.
struct LegalScreenView: View {
    let doc: LegalDoc
    @Environment(\.openURL) private var openURL

    var body: some View {
        HSSheet(title: doc.title) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    D("Last updated \(LegalContent.lastUpdated)").font(.hs(12)).foregroundStyle(HS.textMuted)
                    T(LegalContent.intro(for: doc)).font(.hs(14)).foregroundStyle(HS.text).lineSpacing(5)
                        .padding(.top, 10)
                    Button { openURL(URL(string: AppLinks.site + "/" + doc.route)!) } label: {
                        T("View on the web").font(.hs(13)).foregroundStyle(HS.gold)
                    }
                    .padding(.top, 6)

                    ForEach(LegalContent.sections(for: doc), id: \.heading) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            T(section.heading).font(.hs(16, .bold)).foregroundStyle(HS.text)
                            ForEach(section.body, id: \.self) { line in
                                let bullet = line.hasPrefix("• ")
                                T(line).font(.hs(13)).foregroundStyle(HS.textMuted).lineSpacing(4)
                                    .padding(.leading, bullet ? 10 : 0)
                                    .padding(.bottom, 7)
                            }
                        }
                        .padding(.vertical, 10)
                    }

                    T("Questions? \(LegalContent.contactEmail)").font(.hs(12)).foregroundStyle(HS.textSubtle)
                        .padding(.vertical, 12)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
        }
        .presentationDetents([.large])
    }
}
