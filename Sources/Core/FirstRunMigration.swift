import Foundation

// ═══════════════════════════════════════════════════════════════════════════════
// (The pure decisions are in FirstRunPlan.swift.)
// First-run steps appear ONLY on a NEW install (owner rule, Dec 17 2026). Someone who already used HolySteps before this
// version never sees the language chooser, the age gate, setup (the sex question is a step of setup) or any other
// first-run step again.
//
// What the old code did: the language screen showed whenever `hs_lang` was unset (old installs that never opened
// Language in Profile), and the age gate showed whenever no age band was saved (every install from before Teen Mode).
//
// How an existing install is told from a new one (decided ONCE, at the first launch of this version, then remembered):
//  - It is existing when the SEALED store holds something a fresh install cannot have: setup finished (`onboarded`, a
//    saved name), the Terms accepted, an age band, an AI age answer, the sex answer, or saved prayers, journal, reading
//    days or points. These live in the sealed files (SealedDefaults), which are Keychain-keyed to the phone and not in
//    any device backup.
//  - NOT used, on purpose: the Keychain data key and the identity key (ThisDeviceOnly Keychain items survive deleting
//    the app, so a reinstall would look like an update); `hs_lang`/`themeMode` (plain settings that an iCloud device
//    restore brings to a phone with no sealed data); first-seen days written by every launch (a fresh install writes
//    them too).
//  - Restore onto a new phone (iCloud device restore, or HolySteps' own backup): the sealed files are not carried, and
//    the age keys are device keys the own-backup restore never writes (Backup.isDeviceKey), so that phone decides "new"
//    and asks the language and age like any new install. The decision key itself is a device key too: a backup never
//    carries "existing" to another phone.
//  - "Delete my data" keeps `onboarded`, the language and the age band (it only empties what the person wrote), so the
//    phone stays existing and nothing is asked again. Deleting the app and reinstalling is a new install.
//  - If the sealed store cannot be read yet (phone locked at a background launch), nothing is decided or written; the
//    next start decides.
//
// What an existing install gets:
//  - Language: marked as explicitly chosen, set to the language the app is showing right now (so nothing changes).
//  - Setup and the sex question: nothing is invented. `gender` stays empty if it was; Profile > About you still has "I am".
//  - Age: not silently made an adult. No blocking screen. The adult app stays as it was ("grace") until the age group is
//    answered: Apple's Declared Age Range is asked once from Home (when the phone has an answer it is recorded as
//    source "store", an under-13 answer closes the app with the normal 24-hour gate), and otherwise a dismissible card
//    on Home and a row in Profile > About you ask for the date of birth (AgeGateView, same neutral gate), once, when the
//    person chooses to. Grace ends as soon as a band is saved or an under-13 answer was ever recorded.
// ═══════════════════════════════════════════════════════════════════════════════

/// The saved side (HolyStepsApp.init calls `migrate()` first thing).
enum FirstRun {
    static let existing = "existing"
    static let new = "new"
    /// "existing" or "new", written once. A device key: never saved to or restored from a backup.
    static let installKey = "firstRun.install.v1"
    /// The Home card was dismissed (the Profile row stays). A device key.
    static let ageCardDismissedKey = "firstRun.ageCardDismissed.v1"
    /// Apple's Declared Age Range was asked from Home once. A device key.
    static let storeSignalTriedKey = "firstRun.storeSignalTried.v1"
    static let deviceKeys = [installKey, ageCardDismissedKey, storeSignalTriedKey]

    static let usageKeys = ["prayers", "journal", "readDays", "rewardPoints"]

    static func signals(_ d: UserDefaults) -> FirstRunPlan.Signals {
        FirstRunPlan.Signals(
            onboarded: d.object(forKey: "onboarded") as? Bool == true,
            hasName: d.object(forKey: "name") != nil,
            legalAccepted: !(d.string(forKey: "legalAcceptedVersion") ?? "").isEmpty,
            hasAgeBand: d.string(forKey: "ageBand") != nil,
            hasAIAgeAnswer: d.object(forKey: "aiBirthYear") != nil || d.object(forKey: "aiFeaturesOn") != nil,
            hasGender: !(d.string(forKey: "gender") ?? "").isEmpty,
            hasSavedUse: usageKeys.contains { d.object(forKey: $0) != nil })
    }

    /// Run once per install, before anything reads a first-run setting. `ready`: the sealed store can be read now.
    /// `pinLanguage`: saves the explicit language choice (the language showing now) when none is saved.
    static func migrate(defaults d: UserDefaults = .hs,
                        uiTest: Bool = ProcessInfo.processInfo.arguments.contains("-uiTestReset"),
                        ready: Bool = (UserDefaults.hs as? SealedDefaults)?.openNow(.bg) ?? true,
                        pinLanguage: () -> Void = { FirstRun.pinCurrentLanguage() }) {
        guard d.string(forKey: installKey) == nil else { return }
        // UI test runs start from a fresh install's data, whatever their launch arguments (-onboarded YES…) say.
        if uiTest { d.set(new, forKey: installKey); return }
        guard ready else { return }
        guard FirstRunPlan.isExistingInstall(signals(d)) else { d.set(new, forKey: installKey); return }
        if d.object(forKey: I18nKeys.language) == nil { pinLanguage() }
        d.set(existing, forKey: installKey)
    }

    static func pinCurrentLanguage() {
        let i18n = I18n.shared
        let candidates = i18n.availableChoices.filter { $0 != .system && $0 != .es }
            .map { (raw: $0.rawValue, language: I18n.resolve($0, phoneLang: "en")) }
        let raw = FirstRunPlan.pinnedChoice(effectiveLanguage: i18n.language, candidates: candidates)
        i18n.setChoice(I18n.Choice(rawValue: raw) ?? .en)
    }

    // MARK: Age grace

    static var install: String? { UserDefaults.hs.string(forKey: installKey) }
    /// An under-13 answer was recorded at some time (AgeGate.record leaves its 24-hour stamp behind).
    static var everBlocked: Bool { UserDefaults.hs.object(forKey: AgeGate.blockedUntilKey) != nil }
    static var ageGraceActive: Bool {
        FirstRunPlan.graceActive(install: install, bandPresent: AgeGate.band != nil, everBlocked: everBlocked)
    }
    static var showsAgeCard: Bool {
        FirstRunPlan.showsAgeCard(graceActive: ageGraceActive, dismissed: UserDefaults.hs.bool(forKey: ageCardDismissedKey))
    }
}

/// Keys read by the pure part without importing I18n (kept equal to I18n.preferenceKey by FirstRunMigrationTests).
enum I18nKeys { static let language = "hs_lang" }

extension Notification.Name {
    /// The age group was answered (or an under-13 answer recorded) after launch: the app re-reads the gate.
    static let ageCatchUpChanged = Notification.Name("holysteps.ageCatchUpChanged")
}
