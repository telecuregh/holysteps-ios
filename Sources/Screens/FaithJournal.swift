import SwiftUI

/// Android's Faith Journal (JournalScreen.kt): your reflections, a new entry with a prompt to start from, and a short
/// scripture reflection written for each entry when it's saved (through HolySteps' own server while smart features are
/// on; a fixed verse otherwise). Free shows the last 7 days; any plan opens the whole journal. All kept on this phone.
/// The name is kept from when the prayer list and the journal shared one screen; the prayer list is PrayerListView.
struct PrayerJournalView: View {
    var section = 1
    @EnvironmentObject var store: AppStore
    @ObservedObject private var account = AccountStore.shared
    @State private var writing = false
    @State private var paywall = false
    /// The journal's accent: gold, the app's one accent (the name is kept from its violet days).
    static var purple: Color { HS.goldButton }

    /// Android's visibleJournal: the last 7 days are free; any plan opens the whole journal (nothing is deleted).
    private var visible: [JournalEntry] {
        if account.canUse(.journalHistory) { return store.journal }
        let cutoff = Date().addingTimeInterval(-7 * 86400)
        return store.journal.filter { $0.created >= cutoff }
    }

    var body: some View {
        let entries = visible
        let hidden = store.journal.count - entries.count
        ZStack(alignment: .bottomTrailing) {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "book.closed").font(.scaled(12, weight: .semibold)).accessibilityHidden(true)
                            T("Faith Journal").font(.hs(13, .bold))
                        }
                        .foregroundStyle(HS.gold)
                        T("Your Reflections").font(.hs(24, .bold)).foregroundStyle(HS.text)
                        D("\(entries.count) " + tr(entries.count == 1 ? "entry" : "entries") + " · " + tr("scripture reflections"))
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
                    if entries.isEmpty && hidden == 0 {
                        VStack(spacing: 8) {
                            Image(systemName: "book.closed").font(.scaled(44, weight: .light)).foregroundStyle(HS.gold).padding(.bottom, 8)
                                .accessibilityHidden(true)
                            T("Your first entry awaits").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                            T("Write about your day, what you're feeling, or what God is showing you. You will receive a personalized scripture reflection.")
                                .font(.hs(14)).lineSpacing(6).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(40)
                    } else {
                        ForEach(entries) { e in
                            NavigationLink { JournalEntryDetail(entry: e) } label: { card(e) }.buttonStyle(.plain)
                        }
                    }
                    if hidden > 0 {
                        Button { paywall = true } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                D(hidden == 1 ? tr("👑 1 older entry") : tr("👑 \(hidden) older entries")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                T("Free shows your last 7 days. Everything you wrote is safe on this phone, and any plan opens your whole journal.")
                                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                            }
                            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Self.purple.opacity(0.16)))
                        }
                        .buttonStyle(.plain).accessibilityHint(tr("See plans"))
                        .padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    Spacer().frame(height: 100)
                }
            }
            NavigationLink { NewJournalEntryView() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    T("New Entry").font(.hs(15, .semibold))
                }
                .foregroundStyle(HS.onGold).padding(.horizontal, 20).frame(height: 56)
                .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 16)))
            }
            .buttonStyle(.plain).padding(24)
        }
        .navigationTitle(tr("Faith Journal"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $paywall) { PlansView(feature: .journalHistory) }
    }

    private func card(_ e: JournalEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                D(e.created.formatted(.dateTime.month(.wide).day().year().locale(I18n.shared.locale))).font(.hs(12, .medium)).foregroundStyle(HS.faith)
                Spacer()
                if !(e.reflection ?? "").isEmpty { T("Reflection").font(.hs(11)).foregroundStyle(HS.gold) }
            }
            Spacer().frame(height: 8)
            D(String(e.text.prefix(140)) + (e.text.count > 140 ? "..." : "")).font(.hs(14)).lineSpacing(6)
                .foregroundStyle(HS.text.opacity(0.85)).multilineTextAlignment(.leading)
            if let r = e.reflection, !r.isEmpty {
                Divider().overlay(HS.overlay(0.06)).padding(.vertical, 10)
                D("\"\(r.prefix(100))...\"").font(.hs(13).italic()).lineSpacing(5).foregroundStyle(HS.faith.opacity(0.8)).multilineTextAlignment(.leading)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.overlay(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.overlay(0.07), lineWidth: 1))
        .padding(.horizontal, 16).padding(.vertical, 6)
    }
}

/// Android's JOURNAL_PROMPTS: something to start from; tap for another.
enum JournalPrompts {
    static let all = [
        "What is God showing you today?",
        "Where did you see God at work this week?",
        "What are you grateful for right now?",
        "What challenge are you asking God to help with?",
        "What verse or truth has been on your heart?",
        "What's one thing you're carrying that you haven't given to God yet?",
        "Where do you need more patience right now?",
        "Who in your life needs your prayers today?",
        "What fear do you want to surrender today?",
        "What is one way God has provided for you recently?",
        "What would it look like to trust God more in this season?",
        "What struggle do you want to confess and release?",
        "How have you grown in your faith this past month?",
        "What's a prayer that hasn't been answered yet — how do you feel about that?",
    ]
    static let fallback = "\"He gives strength to the weary.\" — Isaiah 40:29\n\nThank you for sharing your heart. Keep pressing forward in faith."
    static let system = """
    You are a compassionate Christian devotional guide: an AI, not a person or pastor, and never claim to be one.
    The user just wrote a personal prayer journal entry.
    Respond with:
    1. One short (1 sentence) personalized encouragement
    2. One relevant, well-known Bible verse you can quote word for word, with its reference and translation, like (Psalm 34:18, KJV)
    3. One brief closing prayer sentence (1 sentence, starts with "Lord,")

    Keep the total response under 100 words. Be warm, faith-centered, and genuine.
    Never invent a verse or a reference. If the entry mentions self-harm or wanting to die, gently urge them to call their local emergency number now, or reach out to a crisis line where they live. Never name a hotline or give a phone number.
    """
}

struct NewJournalEntryView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var prompt = JournalPrompts.all.randomElement()!
    @State private var saving = false
    @FocusState private var focused: Bool

    private var words: Int { text.split(whereSeparator: { $0.isWhitespace }).count }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(alignment: .leading, spacing: 12) {
                Button { prompt = JournalPrompts.all.filter { $0 != prompt }.randomElement() ?? prompt } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lightbulb").font(.scaled(13)).foregroundStyle(HS.gold).accessibilityHidden(true)
                        T(prompt).font(.hs(13)).foregroundStyle(HS.faith).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        T("refresh").font(.hs(11)).foregroundStyle(HS.faith.opacity(0.5))
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(PrayerJournalView.purple.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PrayerJournalView.purple.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)
                JournalSuggestionButton(draft: $text)
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text).focused($focused).font(.hs(15)).lineSpacing(8).foregroundStyle(HS.text)
                        .scrollContentBackground(.hidden).padding(10)
                    if text.isEmpty {
                        T("Write freely... this is between you and God.").font(.hs(15)).foregroundStyle(HS.textMuted.opacity(0.5))
                            .padding(.horizontal, 15).padding(.vertical, 18).allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(focused ? PrayerJournalView.purple.opacity(0.5) : HS.overlay(0.08), lineWidth: 1))
                if FaithCoach.looksLikeCrisis(text) { CrisisHelpCard() }
                T(AIConsent.healthContext ? "When you save, this entry is sent to our AI service to write a scripture reflection for it."
                  : "A scripture reflection is added after you save. This entry stays on this phone. For a reflection written to your entry, turn on \"Use my health info in coaching\" in Profile, which sends the entry to our AI service.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                Button { save() } label: {
                    HStack(spacing: 8) {
                        if saving { ProgressView().tint(HS.onGold); T("Preparing your reflection...") }
                        else { T("Save entry").font(.hs(15, .bold)) }
                    }
                    .foregroundStyle(HS.onGold).frame(maxWidth: .infinity, minHeight: 52)
                    .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                    .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                }
                .buttonStyle(.plain)
                .disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 20).padding(.top, 8)
        }
        .navigationTitle(tr("New Entry"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { D(tr("\(words) words")).font(.hs(12)).foregroundStyle(HS.textMuted) } }
    }

    /// Android's saveJournalEntry: the reflection first (a few seconds at most), then the entry with it.
    private func save() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !saving else { return }
        saving = true
        Task {
            var reflection = JournalPrompts.fallback
            // Journal text is health context: it goes to the AI only with the separate opt-in (AIConsent).
            let aiOn = AIConsent.healthContext
            if aiOn, let r = try? await AIProxy.chat(system: JournalPrompts.system + "\n\n" + AIProxy.accuracy, user: "My journal entry: " + t),
               !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                reflection = r.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var e = JournalEntry(text: t)
            e.reflection = reflection
            store.journal.insert(e, at: 0)
            // Android's awardCapped("journal", 2, 10): the first two entries of a day earn 10 points each.
            let first = !ActivityLog.shared.did(.journal, on: AppStore.dayKey())
            ActivityLog.shared.add(.journal)
            let d = UserDefaults.standard, k = "cap.journal.\(AppStore.dayKey())"
            if !first, d.integer(forKey: k) < 1 { d.set(1, forKey: k); Points.award(10) }
            saving = false
            dismiss()
        }
    }
}

struct JournalEntryDetail: View {
    let entry: JournalEntry
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    D(entry.created.formatted(.dateTime.weekday(.wide).month(.wide).day().year().locale(I18n.shared.locale)))
                        .font(.hs(13, .medium)).foregroundStyle(HS.faith)
                    Spacer().frame(height: 16)
                    D(entry.text).font(.hs(15)).lineSpacing(12).foregroundStyle(HS.text).textSelection(.enabled)
                    if FaithCoach.looksLikeCrisis(entry.text) { CrisisHelpCard().padding(.top, 16) }
                    if let r = entry.reflection, !r.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            T("Faith Reflection").font(.hs(14, .semibold)).foregroundStyle(HS.faith)
                            if r != JournalPrompts.fallback { AILabel() }
                            D(r).font(.hs(14).italic()).lineSpacing(9).foregroundStyle(HS.text.opacity(0.9)).textSelection(.enabled)
                            // Only the reflection is shared, never the journal entry itself.
                            ShareLink(item: r) { T("Share ↗").font(.hs(13)).foregroundStyle(HS.peach) }
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [HS.goldButton.opacity(0.12), HS.cardFill], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(PrayerJournalView.purple.opacity(0.3), lineWidth: 1))
                        .padding(.top, 24)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12).padding(.bottom, 40)
            }
        }
        .navigationTitle(tr("Journal Entry"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel(tr("Delete"))
            }
        }
        .confirmationDialog(tr("Delete this entry?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) { store.journal.removeAll { $0.id == entry.id }; dismiss() }
        }
    }
}
