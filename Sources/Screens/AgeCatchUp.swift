import SwiftUI

/// The age group, asked later and without blocking, for someone who used HolySteps before the age gate existed
/// (FirstRunMigration.swift: grace). Never shown on a new install (that one answers the gate first), and gone once a
/// band is saved. The adult app stays as it was until this is answered.
struct AgeCatchUpCard: View {
    @State private var shows = FirstRun.showsAgeCard
    @State private var asking = false

    var body: some View {
        Group {
            if shows {
                VStack(alignment: .leading, spacing: 10) {
                    T("Confirm your age group").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                    T("HolySteps now sets itself up by age group, so teens get Teen Mode. It takes a few seconds, and we keep only the group, never your birth date.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button { asking = true } label: { T("Confirm").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                        Button {
                            UserDefaults.hs.set(true, forKey: FirstRun.ageCardDismissedKey)
                            withAnimation { shows = false }
                        } label: { T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(minHeight: 44) }
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 16).fill(HS.solidSurface))
                .padding(.horizontal, 16)
                .accessibilityElement(children: .contain)
            }
        }
        .task { await AgeCatchUp.askStoreOnce() }
        .sheet(isPresented: $asking, onDismiss: { AgeCatchUp.finished(); shows = FirstRun.showsAgeCard }) {
            AgeGateView { asking = false }
        }
    }
}

/// Profile > About you: the same question, for as long as the age group is unanswered.
struct AgeCatchUpRow: View {
    @State private var asking = false
    @State private var pending = FirstRun.ageGraceActive
    var body: some View {
        if pending {
            Button { asking = true } label: {
                SettingsRow(symbol: "calendar", title: "Age group", value: tr("Not set. Tap to confirm"), hex: 0x14B8A6)
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $asking, onDismiss: { AgeCatchUp.finished(); pending = FirstRun.ageGraceActive }) {
                AgeGateView { asking = false }
            }
        }
    }
}

enum AgeCatchUp {
    /// After the question closed: re-read the gate (an under-13 answer closes the app with the 24-hour gate; a teen
    /// answer rebuilds the tabs for Teen Mode).
    static func finished() { NotificationCenter.default.post(name: .ageCatchUpChanged, object: nil) }

    /// Apple's Declared Age Range, asked once from Home for an existing install that has no age group yet. When the phone
    /// has an answer it is recorded as the store's answer (source .store, so typing can never raise it). No answer
    /// (older iOS, declined, not available): nothing changes and the card stays. Apple may show its own sheet the
    /// first time; that is the system's, not a HolySteps screen.
    @MainActor static func askStoreOnce() async {
        let d = UserDefaults.hs
        guard FirstRun.ageGraceActive, !d.bool(forKey: FirstRun.storeSignalTriedKey),
              UIApplication.shared.applicationState == .active else { return }
        d.set(true, forKey: FirstRun.storeSignalTriedKey)
        guard let band = await DeclaredAge.request() else { return }
        AgeGate.record(band, source: .store)
        finished()
    }
}
