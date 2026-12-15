import SwiftUI

/// Wellness mode's second tab, "Mind": a short port of Android's MindScreen. Today's plain reflection (the coach's own,
/// from WellnessReflections: no Bible, prayer or church wording) and the check-in tools that carry none either. Faith
/// mode keeps the Faith tab (FaithView) exactly as it was. "Turn on faith content" switches back, and nothing is lost.
struct MindView: View {
    @EnvironmentObject var store: AppStore
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue

    var body: some View { FirstUseConsentGate(area: .mind) {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ScreenPhoto(name: "screen_calm")
                        header
                        reflection
                        Spacer().frame(height: 16)
                        ToolSection(title: "Check in", items: [
                            ToolItem(symbol: "brain.head.profile", color: HS.mind, title: "Mood check-in", sub: "A private 1-minute check, kept on this phone",
                                     destination: AnyView(MoodCheckView())),
                            ToolItem(symbol: "wind", color: HS.mind, title: "Breathing Pace", sub: "Count your breaths, then slow them",
                                     destination: AnyView(BreathPaceView())),
                        ])
                        Spacer().frame(height: 16)
                        faithOff
                        Spacer().frame(height: 100)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topTrailing) { TabSearchButton() }
        }
    } }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                IconBadge(symbol: "figure.mind.and.body", size: 30)
                T("Mind").font(.hs(13, .semibold)).tracking(0.6).foregroundStyle(HS.peach)
            }
            Spacer().frame(height: 10)
            T("Daily Reflection").font(.hs(26)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            ItalicAccent(text: "Small habits for a calmer, steadier you", size: 17)
        }
        .padding(.top, 44).padding(.horizontal, 20).padding(.bottom, 14)
    }

    @ViewBuilder private var reflection: some View {
        if let r = Coach.plan(store: store).devotional {
            SectionHeader(title: "Today's Reflection")
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    D(tr(r.theme).uppercased()).font(.hs(11, .semibold)).tracking(1.2).foregroundStyle(HS.gold)
                    D("\u{201C}" + tr(r.verse) + "\u{201D}").font(.hs(17)).italic().foregroundStyle(HS.text)
                    T(r.reflection).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if !r.prayer.isEmpty {
                        D(tr("Try this:") + " " + tr(r.prayer)).font(.hs(13, .semibold)).foregroundStyle(HS.body)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
        }
    }

    private var faithOff: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Faith content is off").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T("Turn it on any time for Bible journeys, prayer, devotionals and Christian music. Nothing you've done here is lost.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                Button {
                    contentMode = ContentMode.faith.rawValue
                    Task { await NotificationBudget.rebuild(store: store) }
                } label: {
                    T("Turn on faith content").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
    }
}

/// Profile › App › Faith and content: Faith or Wellness, the same choice setup asks first (Android's FaithContentSwitch).
/// Switching sets every reminder again in the new mode's words, and deletes nothing.
struct FaithContentRow: View {
    @EnvironmentObject var store: AppStore
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue

    private var faithOn: Bool { contentMode != ContentMode.wellness.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { faithOn }, set: { (on: Bool) in
                contentMode = on ? ContentMode.faith.rawValue : ContentMode.wellness.rawValue
                Task { await NotificationBudget.rebuild(store: store) }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Faith content").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(faithOn ? "On: Bible journeys, prayer, Christian music and faith coaching."
                      : "Off: no Bible, prayer or Christian content anywhere in the app.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            .tint(HS.goldButton)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(faithOn ? 0.55 : 0.22), lineWidth: 1))
            T("Switching never deletes anything. Your streaks, journal and plans are kept and come back if you switch again.")
                .font(.hs(11)).foregroundStyle(HS.textSubtle)
        }
    }
}
