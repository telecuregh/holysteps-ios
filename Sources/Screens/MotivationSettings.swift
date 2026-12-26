import SwiftUI
import WidgetKit

/// Daily motivation on the Home Screen: chosen at sign-up (Onboarding's "Daily motivation" step) and changed later in
/// Profile › App › Reminders and routines. Off unless the person turns it on; when on, the verse widget also shows a
/// short message from the topics they picked (MotivationPicker). The choice is kept in the app's settings (so it is in
/// the encrypted backup) and copied to the app group for the widget. Nothing is sent anywhere.
enum MotivationSettings {
    static let onKey = "motivationOn"
    static let topicsKey = "motivationTopics"
    /// The verse widget's kind (Widget/VerseWidget.swift).
    static let widgetKind = "HolyStepsVerse"

    static let library: MotivationLibrary? = MotivationLibrary.bundled()
    static var available: Bool { !(library?.topics.isEmpty ?? true) }

    static var on: Bool { UserDefaults.hs.bool(forKey: onKey) }
    static var topics: [String] { UserDefaults.hs.stringArray(forKey: topicsKey) ?? [] }

    /// Teen Mode on iOS (the age band they gave: TeenProfile.isTeen, the same flag the widget state carries as "w.teen").
    static var teen: Bool { TeenProfile.isTeen }

    /// The topics to offer now (Faith or Wellness mode, Teen Mode).
    static var faithWidget: Bool { ContentMode.isFaith && ((SharedState.values()["w.verseAccessUntil"] as? NSNumber)?.doubleValue ?? 0) > Date().timeIntervalSince1970 }
    static var offered: [MotivationLibrary.Topic] { library?.offered(faith: faithWidget, teen: teen) ?? [] }

    /// The chosen topics that still fit the current mode.
    static var effectiveTopics: [String] { library?.effectiveTopics(chosen: topics, faith: ContentMode.isFaith, teen: teen) ?? [] }

    static var lang: String { MotivationLibrary.key(forAppLanguage: I18n.shared.language) }

    /// Saves the choice. On needs at least one topic; turning it off keeps the topics for next time.
    static func save(on: Bool, topics: [String]) {
        let d = UserDefaults.hs
        let ids = Set(library?.topics.map(\.id) ?? [])
        let kept = topics.filter { ids.isEmpty || ids.contains($0) }
        d.set(on && !kept.isEmpty, forKey: onKey)
        d.set(kept, forKey: topicsKey)
        mirrorToWidget()
    }

    /// Copies the choice, the app's language and the mode to the app group and refreshes the verse widget. Called when
    /// the choice or the language changes, when the app goes to the background, and after a restore.
    static func mirrorToWidget() {
        let s = MotivationShared.Settings(on: on, topics: effectiveTopics, lang: lang, wellness: !ContentMode.isFaith, teen: teen,
                                          header: tr("Motivation").uppercased(with: I18n.shared.locale))
        guard s != MotivationShared.read() else { return }
        MotivationShared.write(s)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    /// The Profile row's value: "Off", or the chosen topics.
    static var summary: String {
        guard on, let library else { return tr("Off") }
        let names = effectiveTopics.compactMap { library.topic($0) }.map { MotivationLibrary.text($0.label, lang) }
        return names.isEmpty ? tr("Off") : names.joined(separator: ", ")
    }
}

/// The switch and the topic chips, used in onboarding and in the Profile sheet.
struct MotivationChooser: View {
    @Binding var on: Bool
    @Binding var topics: [String]

    var body: some View {
        let lang = MotivationSettings.lang
        let offered = MotivationSettings.offered
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Show daily motivation").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(on ? "On: the HolySteps widget shows a short message from the topics you pick."
                         : (MotivationSettings.faithWidget ? "Off: the widget shows only today's verse."
                                                : "Off: the widget shows only the day's reflection."))
                        .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    if on {
                        T("It also shows on Home. Close it there with the X to hide it for the day.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(HS.goldButton)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(on ? 0.55 : 0.22), lineWidth: 1))

            if on {
                T("Pick one or more topics").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                FlowChips(items: offered.map { ($0.id, MotivationLibrary.text($0.label, lang)) }, selected: Set(topics)) { id in
                    if let i = topics.firstIndex(of: id) { topics.remove(at: i) } else { topics.append(id) }
                }
                let picked = offered.filter { topics.contains($0.id) }
                if picked.isEmpty {
                    T("Choose at least one topic.").font(.hs(12)).foregroundStyle(HS.gold)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(picked) { t in
                            let blurb = MotivationLibrary.text(t.blurb, lang)
                            if !blurb.isEmpty {
                                D("\(MotivationLibrary.text(t.label, lang)): \(blurb)").font(.hs(12)).foregroundStyle(HS.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                T("Touch and hold your Home Screen. Tap Edit, Add Widget, then search for HolySteps and choose Daily motivation.")
                    .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// On with no topic picked can't be saved.
    static func valid(on: Bool, topics: [String]) -> Bool {
        !on || MotivationSettings.offered.contains { topics.contains($0.id) }
    }
}

/// Profile › Reminders and routines › Daily motivation widget.
struct MotivationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var on = MotivationSettings.on
    @State private var topics = MotivationSettings.effectiveTopics

    var body: some View {
        HSSheet(title: tr("Daily motivation")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Daily motivation on your Home Screen").font(.hs(17, .bold)).foregroundStyle(HS.text)
                    T("Stays on this phone. Nothing is sent anywhere.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    MotivationChooser(on: $on, topics: $topics)
                    let ok = MotivationChooser.valid(on: on, topics: topics)
                    GoldButton(title: "Save") {
                        MotivationSettings.save(on: on, topics: topics.filter { id in MotivationSettings.offered.contains { $0.id == id } })
                        dismiss()
                    }
                    .disabled(!ok).opacity(ok ? 1 : 0.45)
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
    }
}
