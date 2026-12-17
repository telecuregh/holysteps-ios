import Foundation

/// The pure decisions (FirstRunMigrationTests; also compiled on its own in the Swift toolchain check).
enum FirstRunPlan {
    struct Signals: Equatable {
        var onboarded = false
        var hasName = false
        var legalAccepted = false
        var hasAgeBand = false
        var hasAIAgeAnswer = false
        var hasGender = false
        var hasSavedUse = false
    }

    /// Setup (welcome, persona, sex, name, cycle, faith…) was finished on this phone.
    static func setupCompleted(_ s: Signals) -> Bool { s.onboarded || s.hasName }

    /// True when the sealed store holds something only an earlier use of the app can leave.
    static func isExistingInstall(_ s: Signals) -> Bool {
        setupCompleted(s) || s.legalAccepted || s.hasAgeBand || s.hasAIAgeAnswer || s.hasGender || s.hasSavedUse
    }

    /// The language to save as the explicit choice: the choice whose language is the one showing now, else English.
    /// `candidates` are the concrete choices the app offers (raw value and the language each one shows).
    static func pinnedChoice(effectiveLanguage: String, candidates: [(raw: String, language: String)]) -> String {
        candidates.first { $0.language == effectiveLanguage }?.raw ?? "en"
    }

    /// An existing install with no age band yet, and no under-13 answer ever: the adult app stays and nothing blocks.
    static func graceActive(install: String?, bandPresent: Bool, everBlocked: Bool) -> Bool {
        install == "existing" && !bandPresent && !everBlocked
    }

    /// The blocking age gate at launch: nobody without a band, except an existing install in grace.
    static func needsBlockingAgeGate(bandPresent: Bool, graceActive: Bool) -> Bool { !bandPresent && !graceActive }

    /// The dismissible Home card: in grace and not dismissed. (The Profile row shows for the whole grace.)
    static func showsAgeCard(graceActive: Bool, dismissed: Bool) -> Bool { graceActive && !dismissed }
}
