import SwiftUI

/// Android's Prayer List (SignatureScreens.kt PrayerListScreen): the people and needs you're praying for, "I prayed"
/// each time you lift them up, and the Prayer Answered Timeline once God answers. Kept on this phone, in the same
/// list the prayer garden grows from.
struct PrayerListView: View {
    @EnvironmentObject var store: AppStore
    @State private var tab = 0          // 0 = praying, 1 = answered timeline
    @State private var showAdd = false
    @State private var answering: PrayerItem?
    /// The list's accent: gold, the app's one accent (the name is kept from its violet days).
    private static var purple: Color { HS.goldButton }

    private var active: [PrayerItem] { store.prayers.filter { !$0.answered } }
    private var answered: [PrayerItem] { store.prayers.filter(\.answered).sorted { ($0.answeredAt ?? $0.created) > ($1.answeredAt ?? $1.created) } }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    tabs
                    let list = tab == 0 ? active : answered
                    if tab == 1 && !answered.isEmpty {
                        T("Your Prayer Answered Timeline — a record of God's faithfulness, worth revisiting.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.bottom, 10)
                    }
                    if list.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: tab == 0 ? "heart" : "checkmark.seal").font(.scaled(40, weight: .light)).foregroundStyle(HS.gold)
                                .accessibilityHidden(true)
                            T(tab == 0 ? "Add the people and needs on your heart. Tap \"I prayed\" each time you lift them up."
                              : "When God answers, mark it here and tell your coach what happened. Over time this becomes a visual timeline of His faithfulness.")
                                .font(.hs(14)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(40)
                    }
                    ForEach(list) { r in row(r) }
                    Spacer().frame(height: 120)
                }
            }
            Button { showAdd = true } label: {
                Image(systemName: "plus").font(.scaled(22, weight: .semibold)).foregroundStyle(HS.onGold).frame(width: 56, height: 56)
                    .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 16)))
            }
            .accessibilityLabel(tr("New prayer request"))
            .padding(24)
        }
        .navigationTitle(tr("Prayer List"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAdd) { PrayerListAddSheet { text, who in add(text, who) } }
        .sheet(item: $answering) { r in PrayerListAnsweredSheet(prayer: r) { testimony in markAnswered(r, testimony) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "checklist").font(.scaled(12, weight: .semibold)).accessibilityHidden(true)
                T("Prayer List").font(.hs(13, .bold))
            }
            .foregroundStyle(HS.gold)
            Spacer().frame(height: 6)
            T("Watch God answer").font(.hs(24, .heavy)).foregroundStyle(HS.text)
            // No wall of zeros on a new list: the counters show once there is a prayer on it.
            if !store.prayers.isEmpty {
                Spacer().frame(height: 14)
                HStack(spacing: 10) {
                    counter("\(active.count)", "Praying for")
                    counter("\(answered.count)", "Answered 🙌")
                    counter("\(store.prayers.reduce(0) { $0 + $1.timesPrayed })", "Times prayed")
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
    }

    private func counter(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            D(value).font(.hs(20, .bold)).foregroundStyle(HS.text)
            T(label).font(.hs(10)).foregroundStyle(HS.textMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.06)))
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(0..<2, id: \.self) { i in
                Button { tab = i } label: {
                    D(i == 0 ? tr("Praying (\(active.count))") : tr("📜 Timeline (\(answered.count))"))
                        .font(.hs(13, .semibold)).foregroundStyle(tab == i ? HS.onGold : HS.text)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(tab == i ? Self.purple : HS.cardFill))
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 12)
    }

    private func row(_ r: PrayerItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !r.forWhom.isEmpty { D(tr("For \(r.forWhom)")).font(.hs(11, .bold)).foregroundStyle(HS.faith) }
            D(r.text).font(.hs(15)).lineSpacing(3).foregroundStyle(HS.text)
            Spacer().frame(height: 6)
            let date = (r.answered ? r.answeredAt ?? r.created : r.created).formatted(.dateTime.month(.abbreviated).day().year())
            D(r.answered ? tr("Answered \(date) · prayed \(r.timesPrayed)×") : tr("Since \(date) · prayed \(r.timesPrayed)×"))
                .font(.hs(11)).foregroundStyle(HS.textSubtle)
            if r.answered && !r.testimony.isEmpty {
                D("“\(r.testimony)”").font(.hs(13).italic()).foregroundStyle(HS.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(HS.goldButton.opacity(0.08)))
                    .padding(.top, 8)
            }
            Spacer().frame(height: 10)
            HStack(spacing: 8) {
                if !r.answered {
                    action("🙏 I prayed", Self.purple) { pray(r) }
                    if r.canUndoPrayed() {
                        Button { undoPray(r) } label: { actionLabel("↶", HS.overlay(0.3), wide: false) }
                            .buttonStyle(.plain).accessibilityLabel(tr("Undo I prayed"))
                    }
                    action("🙌 Answered", HS.goldButton) { answering = r }
                } else {
                    ShareLink(item: shareText(r)) { actionLabel("📤 Share", HS.goldButton, wide: true) }
                    Button { unanswer(r) } label: { actionLabel("↶", HS.overlay(0.3), wide: false) }
                        .buttonStyle(.plain).accessibilityLabel(tr("Not answered yet"))
                }
                Button { store.prayers.removeAll { $0.id == r.id } } label: { actionLabel("✕", HS.overlay(0.3), wide: false) }
                    .buttonStyle(.plain).accessibilityLabel(tr("Delete"))
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(r.answered ? HS.goldButton.opacity(0.5) : HS.overlay(0.08), lineWidth: 1))
        .padding(.horizontal, 20).padding(.vertical, 5)
    }

    private func action(_ label: String, _ color: Color, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { actionLabel(label, color, wide: true) }.buttonStyle(.plain)
    }

    private func actionLabel(_ label: String, _ color: Color, wide: Bool) -> some View {
        T(label).font(.hs(12, .semibold)).foregroundStyle(HS.text)
            .frame(maxWidth: wide ? .infinity : nil).padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.25)))
    }

    private func shareText(_ r: PrayerItem) -> String {
        var s = tr("🙌 Prayer answered: \(r.text)")
        if !r.testimony.isEmpty { s += "\n\n\"\(r.testimony)\"" }
        return s + "\n\n" + tr("— shared from HolySteps") + "\n" + ShareLinks.text(.testimony)
    }

    /// Android's awardCapped: a few points the first few times a day, so the list can't be farmed.
    private static func awardCapped(_ key: String, max: Int, _ pts: Int) {
        let d = UserDefaults.standard, k = "cap.\(key).\(AppStore.dayKey())"
        guard d.integer(forKey: k) < max else { return }
        d.set(d.integer(forKey: k) + 1, forKey: k)
        Points.award(pts)
    }

    private func add(_ text: String, _ who: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var r = PrayerItem(text: t, forWhom: who.trimmingCharacters(in: .whitespacesAndNewlines), bed: UserDefaults.standard.integer(forKey: "gardenBed"))
        r.daysPrayed = 1; r.lastPrayedDay = AppStore.dayKey()
        store.prayers.insert(r, at: 0)
        Self.awardCapped("prayer_add", max: 3, 5)
    }

    private func pray(_ r: PrayerItem) {
        guard let i = store.prayers.firstIndex(where: { $0.id == r.id }) else { return }
        store.prayers[i].prayed()
        Self.awardCapped("prayer_tap", max: 5, 2)
    }

    private func undoPray(_ r: PrayerItem) {
        guard let i = store.prayers.firstIndex(where: { $0.id == r.id }) else { return }
        store.prayers[i].undoPrayed()
    }

    /// Only a request that is still open can be answered, so this can never pay out twice for one.
    private func markAnswered(_ r: PrayerItem, _ testimony: String) {
        guard let i = store.prayers.firstIndex(where: { $0.id == r.id && !$0.answered }) else { return }
        store.prayers[i].answered = true
        store.prayers[i].answeredAt = Date()
        store.prayers[i].testimony = String(testimony.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        // Once per prayer, even if it is marked answered again after being taken back.
        var paid = Set(UserDefaults.standard.stringArray(forKey: "prayerAnsweredPaid") ?? [])
        if paid.insert(r.id.uuidString).inserted {
            UserDefaults.standard.set(Array(paid), forKey: "prayerAnsweredPaid")
            Points.award(25)
            ReviewPrompt.positiveMoment()
        }
    }

    /// Takes back "Answered" (marked by mistake): the prayer is open again.
    private func unanswer(_ r: PrayerItem) {
        guard let i = store.prayers.firstIndex(where: { $0.id == r.id && $0.answered }) else { return }
        store.prayers[i].answered = false
        store.prayers[i].answeredAt = nil
        store.prayers[i].testimony = ""
    }
}

/// Android's AddPrayerDialog.
private struct PrayerListAddSheet: View {
    let onAdd: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var who = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("For whom? (optional)"), text: $who).onChange(of: who) { _, v in if v.count > 40 { who = String(v.prefix(40)) } }
                TextField(tr("What are you praying for?"), text: $text, axis: .vertical).lineLimit(3...8)
                    .onChange(of: text) { _, v in if v.count > 300 { text = String(v.prefix(300)) } }
            }
            .navigationTitle(tr("New prayer request"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Add · +5")) { onAdd(text, who); dismiss() }.bold()
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Android's AnsweredTestimonyDialog: the later life event tied to an answered prayer, the detail that turns a date
/// stamp into a specific memory on the Prayer Answered Timeline.
private struct PrayerListAnsweredSheet: View {
    let prayer: PrayerItem
    let onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var testimony = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    D("“\(prayer.text)”").font(.hs(13).italic()).foregroundStyle(.secondary)
                }
                Section(header: T("What happened? (optional, but worth keeping)")) {
                    TextField(tr("Got the job offer…"), text: $testimony, axis: .vertical).lineLimit(2...6)
                        .onChange(of: testimony) { _, v in if v.count > 200 { testimony = String(v.prefix(200)) } }
                }
            }
            .navigationTitle(tr("Prayer answered! 🙌"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Mark answered · +25")) { onConfirm(testimony); dismiss() }.bold() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
