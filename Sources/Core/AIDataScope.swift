import Foundation

/// What may go to the AI service with a reply request (owner decision: AI off by default; typed chat only; nothing
/// about steps, faith practice, cycle, mood or sleep unless the person explicitly allows it with "Use my data").
///
///  - Smart features off (the default): nothing is sent at all.
///  - Smart features on: only what the person types into a chat (and that chat's last few messages).
///  - "Use my data" on: also first name, faith walk stage, chosen practice and goals, steps, step goal and today's
///    workout. The Adaptive Coach writes nothing without it (it has nothing typed to go on).
///  - "Use my health info" on (needs "Use my data"): also cycle phase and day, life stage, check-ins, sleep, named
///    stressors and journal tone, in their own healthContext field.
struct AIDataScope: Equatable {
    let smartFeatures: Bool
    let useMyData: Bool
    let healthInfo: Bool

    /// Typed chat text may be sent.
    var typedChat: Bool { smartFeatures }
    /// Name, faith walk, practice, goals, steps, step goal and today's workout may be sent.
    var personal: Bool { smartFeatures && useMyData }
    /// Health details may be sent (healthContext).
    var health: Bool { personal && healthInfo }
    /// The Adaptive Coach's daily note is written by the AI (otherwise the plain note made on the phone).
    var adaptiveCoach: Bool { personal }

    /// From what is stored. "Use my data" was added later: someone who had already turned on health info (which
    /// listed steps and today's workout as sent) keeps it on until they change it; everyone else starts with it off.
    static func stored(smartFeatures: Bool?, useMyData: Bool?, healthInfo: Bool?) -> AIDataScope {
        let health = healthInfo ?? false
        return AIDataScope(smartFeatures: smartFeatures ?? false, useMyData: useMyData ?? health, healthInfo: health)
    }
}
