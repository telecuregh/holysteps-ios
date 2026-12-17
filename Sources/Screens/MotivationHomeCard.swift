import SwiftUI

/// Home's daily-motivation card: one short message from the topics the person picked (Profile > Reminders and routines,
/// or the sign-up step), the same message the widget shows at the same time. Off unless they turned daily motivation on.
/// The X closes it for the rest of the day; it is back tomorrow. Nothing animates, and nothing leaves the phone.
struct MotivationHomeCard: View {
    private static let closedKey = "motivationCardClosedDay"
    /// Bumped by the close button so the card redraws at once (the closed day itself is read from the settings).
    @State private var bump = 0
    @ObservedObject private var i18n = I18n.shared
    /// Home's own clock (it ticks each minute), so the card follows the part of the day.
    let now: Date

    var body: some View {
        let closed = UserDefaults.hs.object(forKey: Self.closedKey) as? Int
        if let card = MotivationHome.card(library: MotivationSettings.library, on: MotivationSettings.on, chosenTopics: MotivationSettings.topics,
                                          faith: ContentMode.isFaith, teen: TeenProfile.isTeen, lang: MotivationSettings.lang, date: now, dismissedDay: closed) {
            GlassCard {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        T("MOTIVATION").font(.hs(10, .bold)).tracking(1.1).foregroundStyle(HS.gold)
                        D(card.quoted ? "“\(card.text)”" : card.text).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if !card.footer.isEmpty { D(card.footer).font(.hs(12)).foregroundStyle(HS.textMuted) }
                    }
                    Spacer(minLength: 0)
                    Button {
                        UserDefaults.hs.set(card.day, forKey: Self.closedKey)
                        bump += 1
                    } label: {
                        Image(systemName: "xmark").font(.scaled(12)).foregroundStyle(HS.textSubtle).padding(8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Hide for today"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(bump)
        }
    }
}
