import Foundation

/// "Block adult sites on this iPhone": the step-by-step guide Freedom shows while the on-phone site blocker is unavailable
/// (FreedomShield.available is false until Apple approves Family Controls). The words are the web guide's
/// (webapp/src/features/freedom/blockGuide.ts) for iPhone only, in plain text with no links: Apple's own Screen Time limit,
/// a free filtering DNS in Settings, and the honest notes. Pure data, so it is tested (BlockGuideTests); nothing here is sent anywhere.
enum BlockGuide {
    struct Step: Equatable { let icon: String; let title: String; let body: String }

    static let title = "Block adult sites on this iPhone"
    static let intro = "Apple's Screen Time can limit adult websites without installing anything, and a free filter can cover more. It's a speed bump, not a wall: whoever set it up can turn it off."

    /// CleanBrowsing's free Adult Filter (the web guide's first choice): two IPv4 addresses.
    static let dnsPrimary = "185.228.168.10"
    static let dnsSecondary = "185.228.169.11"

    static let steps: [Step] = [
        Step(icon: "hourglass", title: "Turn on Screen Time restrictions",
             body: "Open Settings → Screen Time → Content & Privacy Restrictions and turn on Content & Privacy Restrictions. If Screen Time is off, tap Turn On Screen Time first and choose This is My iPhone."),
        Step(icon: "nosign", title: "Limit adult websites",
             body: "Tap Content Restrictions → Web Content → Limit Adult Websites. Menu names can differ a little between iOS versions."),
        Step(icon: "lock", title: "Lock it with a passcode",
             body: "Back in Screen Time, tap Lock Screen Time Settings (on older iOS: Use Screen Time Passcode) and choose a 4-digit code. Ask someone you trust to type it, so only they know it. Then turning the limit off in a hard moment means asking someone, and that pause is often enough for the urge to pass."),
        Step(icon: "wifi", title: "Add a free filter on your Wi-Fi",
             body: "For more cover, set a free adult-site filter as your DNS. Open Settings → Wi-Fi, tap the ⓘ next to your network, then Configure DNS → Manual. Remove the servers listed, tap Add Server and enter \(dnsPrimary), then add \(dnsSecondary) (CleanBrowsing's free Adult Filter), and tap Save. Do the same for each Wi-Fi network you use."),
        Step(icon: "antenna.radiowaves.left.and.right", title: "Cover mobile data too",
             body: "A Wi-Fi setting doesn't apply on mobile data. CleanBrowsing also offers a free profile for iPhone that does: in Safari, search for CleanBrowsing Apple DNS profile, download the profile, then open Settings and tap Profile Downloaded → Install. You can remove it later in Settings → General → VPN & Device Management."),
    ]

    /// Good to know, said plainly.
    static let notes: [String] = [
        "Apple's limit works in Safari. Other browsers and some apps may not follow it, so use Safari, or add the filter above.",
        "A VPN, iCloud Private Relay or a browser set to its own secure DNS can look sites up around the filter.",
        "No list is perfect: a new site can slip through, and now and then a good site is blocked.",
        "It covers only this iPhone. Do each device you use, and your home Wi-Fi router if you can.",
        "Privacy: the filter's provider sees the names of the sites your phone looks up. HolySteps sees nothing, and this guide sends nothing.",
    ]

    static let cardTitle = "Block adult sites on this iPhone"
    static let cardBody = "A step-by-step guide to Apple's adult-site limit and a free filter, with a passcode someone you trust holds."

    /// Whether the guide shows: whenever the on-phone blocker is unavailable (it keeps its own card when it is available).
    static func shows(shieldAvailable: Bool) -> Bool { !shieldAvailable }

    /// Every line the guide shows, for checks.
    static var allText: [String] { [title, intro, cardTitle, cardBody] + steps.flatMap { [$0.title, $0.body] } + notes }
}
