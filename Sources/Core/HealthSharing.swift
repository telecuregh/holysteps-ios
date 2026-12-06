import Foundation

/**
 Whether this person has agreed that their health details may be sent to the AI service that writes their coaching
 notes — mood and energy check-ins, sleep, and what they have named to the coach as weighing on them.

 Off unless they turn it on. There is no "on by default" reading of consent for health data, and the app's own
 Privacy card promises the opposite.

 Scope, precisely:
   * This governs health DETAILS. It does not govern steps, the day's workout plan, or the body-rhythm label, which
     are what the coach runs on when this is off.
   * Journal text is NOT covered by this flag, because journal text is never sent at all — its tone is worked out on
     the device (see JournalTone) and only the one-word label travels. Nothing here can turn that into an upload.
   * Faith Chat and Cycle Chat are conversations the person types into deliberately; their own words are the message
     and are not health context in this sense.

 The server enforces the same rule from its side: HolySteps-admin/src/ai.ts drops healthContext unless healthConsent
 is true. This flag is what makes that field honest, and `AIProxy.chat` is the only thing that should read it.
 */
enum HealthSharing {
    /// The @AppStorage key. Shared with ProfileView's toggle.
    static let key = "healthInCoaching"

    /// False unless the person turned it on. A missing value reads as false, which is the behaviour we want on
    /// upgrade: nobody is opted in by an app update.
    static var allowed: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    /// What the person is promised, in the words the Profile toggle and the Privacy card both use.
    static let explainerOn = "On: your mood and energy check-in, how you slept, and anything you have named as weighing on you are sent to our AI providers so the coach can write your note."
    static let explainerOff = "Off: the coach sees only your steps, today's plan and your body rhythm. Your check-ins and what you have written stay on this iPhone."
}
