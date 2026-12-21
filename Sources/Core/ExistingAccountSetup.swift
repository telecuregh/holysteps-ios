import Foundation

/// Someone who signs in to an account they already had (username and password, or a new password set with the
/// recovery code) isn't asked setup's new-person questions again, as on Android (AppViewModel.dismissAccountPrompt).
/// A restored backup brings their answers back: it carries "onboarded" and every answer setup writes. An account with
/// no backup (or only an Android one, which an iPhone can't open) starts with setup's usual choices: Faith mode, the
/// account's name, everything else as setup's defaults, all changeable in Profile. Then straight to Home.
/// Creating a new account still asks the questions. The Terms always come first (HolyStepsApp's gate).
enum ExistingAccountSetup {
    /// Whether setup should finish by itself now instead of asking its questions.
    static func skipsQuestions(legalAccepted: Bool, onboarded: Bool, signedIn: Bool, existingAccount: Bool) -> Bool {
        legalAccepted && !onboarded && signedIn && existingAccount
    }

    /// Setup's own defaults (OnboardingView.finish with nothing picked), by the keys it saves them under.
    static let defaultAnswers: [String: Any] = [
        ContentMode.key: ContentMode.faith.rawValue,
        "lifeStage": "CYCLING", "faithStage": "GROWING", "faithTradition": "NON_DENOMINATIONAL",
        "cycleGoal": "WELLNESS", "cycleRegularity": "REGULAR", "goals": [String](), "reminderTime": "MORNING",
        "stepGoal": 8000, "cycleLength": 28, "periodLength": 5,
    ]

    /// The defaults for the answers this phone doesn't have yet: anything already here (from a restored backup, or
    /// picked in setup before signing in) is kept.
    static func missingAnswers(isSet: (String) -> Bool) -> [String: Any] {
        defaultAnswers.filter { !isSet($0.key) }
    }

    /// The name ProfileSync (and Android) gives an account that has none: the nickname "Walker 4821" now; "Believer" or
    /// "Member", maybe with four letters or digits from the account id, before. Not a real name.
    static func isMadeUpName(_ s: String) -> Bool {
        s.range(of: "^(Believer|Member)([A-Z0-9]{4})?$", options: .regularExpression) != nil
            || s.range(of: "^Walker [0-9]{4}$", options: .regularExpression) != nil
    }

    /// The name to greet them with: the one already on this phone, else the one typed in setup, else the account's
    /// own name (its profile's display name), else the username.
    static func name(current: String, typed: String, displayName: String?, username: String?) -> String {
        for candidate in [current, typed, displayName ?? ""] {
            let n = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty && !isMadeUpName(n) { return String(n.prefix(30)) }
        }
        return username ?? ""
    }

    /// Finishes setup for an account that existed before: what this phone already has stays, setup's defaults fill the
    /// rest, and Home opens. [typedName], [gender] and [personas] are what was answered in setup before signing in.
    @MainActor
    static func finish(store: AppStore, typedName: String, gender: String?, personas: [EngagementStore.Persona]) {
        let d = UserDefaults.hs
        let username = Account.username
        store.name = name(current: store.name, typed: typedName, displayName: nil, username: username)
        if store.gender.isEmpty, let gender { store.gender = gender }
        for (key, value) in missingAnswers(isSet: { d.object(forKey: $0) != nil }) { d.set(value, forKey: key) }
        if EngagementStore.personas.isEmpty, !personas.isEmpty { EngagementStore.setPersonas(personas) }
        TabRouter.shared.tab = 0
        d.set(true, forKey: "onboarded")
        // RestoreAftercare re-arms previously authorized reminders. Login must never request permission.
        let shown = store.name
        Task {
            // Named only by the username: the account's own name from its profile, when it has a real one.
            if shown == username, let uid = AccountStore.shared.uid,
               let profile = try? await Firestore.get("publicProfiles/\(uid)") {
                let own = ExistingAccountSetup.name(current: "", typed: "", displayName: profile["displayName"].string, username: nil)
                if !own.isEmpty, store.name == shown { store.name = own }
            }
            // Into the account's backup now, so signing in on another phone brings these back and skips setup there.
            if !Backup.offByChoice, let code = Backup.code, Account.ownsBackup(code) { await Backup.backUpNow() }
        }
    }
}
