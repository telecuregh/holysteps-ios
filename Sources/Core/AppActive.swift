import Foundation

/// "Used the app today" (CONTRACT "Last used the app"): the server keeps one date per account, `users/{uid}.lastActiveDay`,
/// so the owner can remove accounts nobody uses. Once per calendar day (the phone's local date), when the app comes to the
/// foreground with an account, this sends `POST /holysteps/api/app/active` with the sign-in token and no body: no device,
/// version, time zone or install id. 401 → refresh the token once and retry; anything else but 204/2xx → try again on
/// the next foreground. The app no longer writes `lastActiveAt` to Firestore (ProfileSync deletes the old field once).
@MainActor
enum AppActive {
    static let url = URL(string: "https://holysteps.org/holysteps/api/app/active")!
    static let dayKey = "appActiveSentDay"
    private static var running = false

    /// Pure (tested): the local calendar day, "yyyy-MM-dd".
    nonisolated static func day(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// Pure (tested): send only when today's call hasn't succeeded yet.
    nonisolated static func due(lastSentDay: String?, today: String) -> Bool { lastSentDay != today }

    /// Retired (local-only: no accounts, no "last used" on the server). Kept so older call sites compile; sends nothing.
    static func sendIfDue() async {}

    private static func sendIfDueRetired() async {
        let today = day()
        guard due(lastSentDay: UserDefaults.hs.string(forKey: dayKey), today: today), !running, !KidsMode.active else { return }
        running = true
        defer { running = false }
        guard AccountStore.shared.uid != nil else { return }
        for attempt in 0..<2 {
            guard let tok = await AccountStore.shared.token(force: attempt == 1) else { return }
            var r = URLRequest(url: url, timeoutInterval: 15)
            r.httpMethod = "POST"
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            guard let (_, resp) = try? await URLSession.shared.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return }
            if code == 401 && attempt == 0 { continue }
            if (200..<300).contains(code) { UserDefaults.hs.set(today, forKey: dayKey) }
            return
        }
    }
}
