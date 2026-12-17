import Foundation

/// The Teen Mode calls to HolySteps' server (TEEN-CONTRACT.md §2). A teen stays on the anonymous sign-in: no email,
/// username, name or profile. Every call sends only what the contract lists; the birth year and month go only to the
/// one-time "turned 18" check (§2.2) and are never kept on the phone.
@MainActor
enum TeenServer {
    static let base = "https://holysteps.org/holysteps/api"
    /// Kept so the saved settings and tests keep their key: it records the band the phone last settled on (nothing is sent).
    nonisolated static let sentKey = "ageBandSent"

    /// The contract's refusal for anything a teen can't use: treated as "hidden in Teen Mode", never shown as an error.
    nonisolated static func isTeenRestricted(status: Int, body: Data?) -> Bool {
        guard status == 403, let body, let j = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return false }
        return j["code"] as? String == "teen_restricted"
    }

    /// What the age-band call sends (pure, tested): `{ band: "teen" | "adult", src: "gate" | "store" }`.
    nonisolated static func bandBody(_ band: AgeBand, source: AgeGate.Source) -> [String: String]? {
        guard let value = band.serverValue else { return nil }
        return ["band": value, "src": source == .store ? "store" : "gate"]
    }

    private static func post(_ path: String, _ body: [String: Any], auth: Bool = true) async -> (Int, Data?)? {
        guard let url = URL(string: base + path) else { return nil }
        for attempt in 0..<2 {
            var r = URLRequest(url: url, timeoutInterval: 20)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if auth {
                guard let tok = await AccountStore.shared.token(force: attempt == 1) else { return nil }
                r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            }
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, resp) = try? await URLSession.shared.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return nil }
            if code == 401 && auth && attempt == 0 { continue }
            return (code, data)
        }
        return nil
    }

    // The age band and the Family seat are not sent to the server any more (those routes are retired: the server answers 410).
    // Teen Mode runs entirely on this phone: the band stays in AgeGate's sealed settings, and the "turned 18" check is made here.

    enum RaiseResult: Equatable { case adult, notYet, inconsistent, failed }

    /// Pure (tested): what a teen's "turned 18" answer means. Adult: raised. Still 13-17: not yet. Under 13 (a date that would make
    /// them younger than Teen Mode allows): inconsistent. The younger answer is always the safer one (AgeGate.age).
    nonisolated static func raiseResult(year: Int, month: Int, now: Date = Date()) -> RaiseResult {
        switch AgeGate.band(birthYear: year, birthMonth: month, now: now) {
        case .adult: return .adult
        case .teen: return .notYet
        case .under13: return .inconsistent
        }
    }

    /// §2.2 on this phone: a teen who has turned 18. The month and year are used for this one answer and not kept; nothing is sent.
    static func raise(year: Int, month: Int) async -> RaiseResult {
        let result = raiseResult(year: year, month: month)
        if result == .adult {
            AgeGate.record(.adult, source: .raised)
            UserDefaults.hs.set(AgeBand.adult.rawValue, forKey: sentKey)
        }
        return result
    }

    struct YouthPlanReply: Decodable { let planId: String; let title: String?; let startDay: String; let endDay: String?; let label: String?; let welcome: String? }
    enum RedeemResult { case ok(YouthPlanReply), notFound, failed }

    /// §2.5: redeem a youth-group code. Content only: no name goes up, nothing comes back to the leader but one
    /// anonymous count. `first` is sent once per code, ever, from this phone.
    static func redeemYouthCode(_ raw: String) async -> RedeemResult {
        let code = normalizeYouthCode(raw)
        guard !code.isEmpty else { return .notFound }
        let firstKey = "teen.youthRedeemed." + code
        let first = !UserDefaults.hs.bool(forKey: firstKey)
        let signedIn = AccountStore.shared.uid != nil
        guard let (status, data) = await post("/youth-codes/redeem", ["code": code, "first": first && signedIn], auth: signedIn) else { return .failed }
        if status == 404 { return .notFound }
        guard (200..<300).contains(status), let data, let reply = try? JSONDecoder().decode(YouthPlanReply.self, from: data) else { return .failed }
        if signedIn { UserDefaults.hs.set(true, forKey: firstKey) }
        return .ok(reply)
    }

    /// "yg-ab12 cd34" → "YG-AB12-CD34" (pure, tested). Anything else that isn't a code comes back empty.
    nonisolated static func normalizeYouthCode(_ raw: String) -> String {
        let chars = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard chars.hasPrefix("YG"), chars.count == 10 else { return "" }
        let body = Array(chars.dropFirst(2))
        return "YG-" + String(body[0..<4]) + "-" + String(body[4..<8])
    }

    /// §2.3: the health review status. Until the owner records the clinician sign-off, the guides it covers are hidden
    /// (TeenContent.healthGuidesSignedOff) and no review line is shown anywhere.
    struct ContentProfile: Decodable {
        struct Reviewer: Decodable { let name: String; let credential: String }
        struct Item: Decodable { let id: String; let status: String; let reviewedOn: String? }
        struct Health: Decodable { let reviewer: Reviewer?; let items: [Item] }
        let health: Health?
    }
    nonisolated static let reviewKey = "teen.healthReview"

    static func refreshContentProfile() async {
        guard let url = URL(string: base + "/teen/content"),
              let (data, resp) = try? await URLSession.shared.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              (try? JSONDecoder().decode(ContentProfile.self, from: data)) != nil else { return }
        UserDefaults.hs.set(data, forKey: reviewKey)
    }

    /// "Reviewed by {name}, {credential} · {date}" once the clinician sign-off is recorded (TeenContent.healthGuidesSignedOff),
    /// otherwise nil: an "Awaiting medical review" line is never shown (App Review 1.4.1; the guides are hidden until then).
    static func reviewLine(for id: String) -> String? {
        guard TeenContent.healthGuidesSignedOff, let data = UserDefaults.hs.data(forKey: reviewKey),
              let p = try? JSONDecoder().decode(ContentProfile.self, from: data), let h = p.health, let r = h.reviewer else { return nil }
        let on = h.items.first(where: { $0.id == id })?.reviewedOn ?? h.items.compactMap(\.reviewedOn).max()
        return tr("Reviewed by \(r.name), \(r.credential)") + (on.map { " · " + $0 } ?? "")
    }
}
