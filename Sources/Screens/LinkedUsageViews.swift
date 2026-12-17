import SwiftUI
import UIKit

/// The words for "Screens and features I use" (the same as the web app's linkedStrings.ts, written for this iPhone: "made on this
/// iPhone", and the Privacy page's real name). English here; Spanish, German and Italian come from the translation tables.
enum LinkedWords {
    static let title = "Help us improve HolySteps"
    /// {days} is how long the server keeps events (the config's answer, 90 at most).
    static let notice = "To make the app experience better (fixing problems, deciding what to build next, and understanding how people find HolySteps), HolySteps can send which screens and features you open, when, and any errors, tied to a random ID made on this iPhone. It never includes anything you write or log (no cycle entries, journal or prayer text, health values, places or email). A name is kept only if you choose to add one for support. If a campaign or referral link of ours brought you here, we also remember which one it was, and when. We keep it {days} days, then only daily totals. You can turn it off anytime in Profile → Privacy & security, and Erase all my data on this phone deletes it."
    /// The Wellness version has no prayer wording.
    static let noticeWellness = "To make the app experience better (fixing problems, deciding what to build next, and understanding how people find HolySteps), HolySteps can send which screens and features you open, when, and any errors, tied to a random ID made on this iPhone. It never includes anything you write or log (no cycle entries, journal text, health values, places or email). A name is kept only if you choose to add one for support. If a campaign or referral link of ours brought you here, we also remember which one it was, and when. We keep it {days} days, then only daily totals. You can turn it off anytime in Profile → Privacy & security, and Erase all my data on this phone deletes it."
    static let ok = "OK"
    static let no = "No thanks"
    static let switchTitle = "Screens and features I use"
    static let on = "On. Which screens and features you open, and when, tied to a random ID (not your device). Nothing you write or log. If a campaign or referral link brought you, which one it was."
    static let off = "Off. Only the anonymous daily counts above, if they're on."
    static let supportID = "Support ID"
    static let supportIDValue = "Share it with support so we can see what went wrong. It's random and isn't your name or device."
    static let copied = "Copied. Paste it in your message to support."
    static let copyFailed = "Couldn't copy. Write it down instead."
    static let nameTitle = "Name for support"
    static let namePlaceholder = "A name (optional)"
    static let nameHelp = "Only you choose this. It is kept with your random Support ID so we can help you, until you delete it or turn this off."
    static let nameSave = "Save"
    static let nameClear = "Clear"
    static let nameSaved = "Saved."
    static let nameCleared = "Cleared."
    static let nameShort = "Use at least 2 characters."
    static let nameLong = "Use 24 characters or fewer."
    static let nameChars = "Use letters, numbers, spaces, and . _ - ' only."
    static let nameContact = "Please don't use an email, a link or a phone number."
    static let nameRefused = "That name wasn't accepted. Try a different one."
    static let nameFailed = "Couldn't save it right now. Try again later."
}

/// The one-time, non-blocking notice (only while the server has the feature on, for an adult with usage counts on, after the counts'
/// own notice). "OK" gives this iPhone its random ID; "No thanks", or closing it, keeps the linked layer off for good.
struct LinkedUsageNotice: ViewModifier {
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if visible {
                    VStack(alignment: .leading, spacing: 10) {
                        T(LinkedWords.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        ScrollView {
                            D(tr(ContentMode.isFaith ? LinkedWords.notice : LinkedWords.noticeWellness).replacingOccurrences(of: "{days}", with: "\(LinkedUsage.shared.keepDays)"))
                                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxHeight: 260)
                        HStack {
                            Button(tr(LinkedWords.no)) { LinkedUsage.shared.decline(); close() }
                            Spacer()
                            Button(tr(LinkedWords.ok)) { LinkedUsage.shared.accept(); close() }.fontWeight(.semibold)
                        }
                        .font(.hs(15))
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16).fill(HS.solidSurface))
                    .padding(.horizontal, 16).padding(.bottom, 90)
                    .accessibilityElement(children: .contain)
                }
            }
            .onAppear(perform: refresh)
            .onReceive(NotificationCenter.default.publisher(for: .linkedUsageChanged)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        guard !ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") else { return }
        let show = LinkedUsage.shared.needsNotice
        if show != visible { visible = show }
    }

    private func close() { visible = false }
}

extension View {
    func linkedUsageNotice() -> some View { modifier(LinkedUsageNotice()) }
}

/// Profile > Privacy & security > "Screens and features I use": shown only while the server has the feature on (and for an adult with
/// usage counts on). Turning it off deletes the ID on the server and here; turning it on makes a new random one.
struct LinkedUsageToggle: View {
    @State private var shown = LinkedUsage.shared.switchShown
    @State private var on = LinkedUsage.shared.isOn

    var body: some View {
        Group {
            if shown {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(get: { on }, set: { v in
                        if v { LinkedUsage.shared.accept() } else { LinkedUsage.shared.decline() }
                        on = LinkedUsage.shared.isOn
                    })) {
                        VStack(alignment: .leading, spacing: 3) {
                            T(LinkedWords.switchTitle).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T(on ? LinkedWords.on : LinkedWords.off).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    if on { LinkedNameField() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .linkedUsageChanged)) { _ in shown = LinkedUsage.shared.switchShown; on = LinkedUsage.shared.isOn }
        .task { await LinkedUsage.shared.checkServer(); shown = LinkedUsage.shared.switchShown; on = LinkedUsage.shared.isOn }
    }
}

/// Under the linked switch: the optional "Name for support". Shown only while linked usage is allowed right now (server on, adult, counts on,
/// OK tapped, switch on). Never filled from contacts or the account; nothing is sent until the person taps Save.
struct LinkedNameField: View {
    @State private var shown = LinkedUsage.shared.nameFieldShown
    @State private var text = LinkedUsage.shared.savedName ?? ""
    @State private var note: String?
    @State private var isError = false
    @State private var busy = false

    var body: some View {
        Group {
            if shown {
                VStack(alignment: .leading, spacing: 6) {
                    T(LinkedWords.nameTitle).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    TextField(tr(LinkedWords.namePlaceholder), text: $text)
                        .font(.hs(15)).padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .onChange(of: text) { _, v in
                            if v.count > 60 { text = String(v.prefix(60)) }
                            note = nil
                        }
                    T(LinkedWords.nameHelp).font(.hs(12)).foregroundStyle(HS.textMuted)
                    if let note {
                        D(note).font(.hs(12)).foregroundStyle(isError ? HS.ink(0xF59E0B) : HS.textMuted)
                            .accessibilityLabel(note)
                    }
                    HStack(spacing: 18) {
                        Button(tr(LinkedWords.nameSave)) { run(text) }.fontWeight(.semibold)
                            .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button(tr(LinkedWords.nameClear)) { text = ""; run("") }
                            .disabled(busy || (LinkedUsage.shared.savedName == nil && text.isEmpty))
                    }
                    .font(.hs(15))
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .linkedUsageChanged)) { _ in
            shown = LinkedUsage.shared.nameFieldShown
            if !shown { text = ""; note = nil }
        }
        .task { shown = LinkedUsage.shared.nameFieldShown; if shown { text = LinkedUsage.shared.savedName ?? "" } }
    }

    private func run(_ value: String) {
        guard !busy else { return }
        busy = true
        Task {
            let outcome = await LinkedUsage.shared.saveName(value)
            busy = false
            switch outcome {
            case .saved: show(LinkedWords.nameSaved, error: false)
            case .cleared: show(LinkedWords.nameCleared, error: false)
            case .rejected(let why):
                switch why {
                case .tooShort: show(LinkedWords.nameShort, error: true)
                case .tooLong: show(LinkedWords.nameLong, error: true)
                case .badCharacters: show(LinkedWords.nameChars, error: true)
                case .looksLikeContact: show(LinkedWords.nameContact, error: true)
                }
            case .serverRefused: show(LinkedWords.nameRefused, error: true)
            case .failed: show(LinkedWords.nameFailed, error: true)
            case .unavailable: shown = LinkedUsage.shared.nameFieldShown; note = nil
            }
        }
    }

    private func show(_ key: String, error: Bool) { note = tr(key); isError = error }
}

/// Profile > Help: "Support ID" with the ID in groups of four. Tap to copy it (without spaces). Shown only while linked usage is on and an ID
/// exists. This is a new row: the older support code card stays removed.
struct SupportIDRow: View {
    @State private var id = LinkedUsage.shared.allowed ? LinkedUsage.shared.supportID : nil
    @State private var note: String?

    var body: some View {
        Group {
            if let id {
                Button {
                    UIPasteboard.general.string = LinkedLogic.copyText(id.replacingOccurrences(of: " ", with: ""))
                    note = UIPasteboard.general.hasStrings ? LinkedWords.copied : LinkedWords.copyFailed
                } label: {
                    SettingsRow(symbol: "number", title: LinkedWords.supportID, value: id, hex: HS.goldEdgeHex)
                }
                .buttonStyle(.plain)
                .accessibilityHint(tr(LinkedWords.supportIDValue))
                VStack(alignment: .leading, spacing: 4) {
                    T(note ?? LinkedWords.supportIDValue).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: .linkedUsageChanged)) { _ in refresh() }
    }

    private func refresh() { id = LinkedUsage.shared.allowed ? LinkedUsage.shared.supportID : nil; if id == nil { note = nil } }
}
