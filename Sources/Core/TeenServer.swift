import Foundation

/// The Teen Mode calls to HolySteps' server (TEEN-CONTRACT.md §2). A teen stays on the anonymous sign-in: no email,
/// username, name or profile. Every call sends only what the contract lists; the birth year and month go only to the
/// one-time "turned 18" check (§2.2) and are never kept on the phone.
@MainActor
enum TeenServer {
    static let base = "https://holysteps.org/holysteps/api"
    /// The band the server last answered 200 for (so the call isn't repeated every launch).
    nonisolated static let sentKey = "ageBandSent"
    private static var running = false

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

    /// §2.1, once per band: called at every launch until the server answers 200. A teen on a registered account
    /// (`teen_needs_anonymous`) is moved to a fresh anonymous sign-in first: Teen Mode has no account.
    static func sendBandIfNeeded() async {
        guard let band = AgeGate.band, !running, UserDefaults.standard.string(forKey: sentKey) != band.rawValue,
              !KidsMode.active else { return }
        running = true
        defer { running = false }
        let src = AgeGate.Source(rawValue: UserDefaults.standard.string(forKey: AgeGate.sourceKey) ?? "") ?? .typed
        guard let body = bandBody(band, source: src) else { return }
        if AccountStore.shared.uid == nil { guard await AccountStore.shared.ensureUid() != nil else { return } }
        guard let (code, data) = await post("/teen/age-band", body) else { return }
        if (200..<300).contains(code) { UserDefaults.standard.set(band.rawValue, forKey: sentKey); return }
        let reply = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if code == 409, reply["code"] as? String == "teen_needs_anonymous", band.isTeen {
            Account.signOut()
            await AccountStore.shared.signUp()
            if let (again, _) = await post("/teen/age-band", body), (200..<300).contains(again) {
                UserDefaults.standard.set(band.rawValue, forKey: sentKey)
            }
        }
        // 409 band_locked on an adult phone whose store signal now says minor: the phone stays in Teen Mode anyway
        // (it never moves up); support marks the account (contract §2.1).
    }

    enum RaiseResult: Equatable { case adult, notYet, inconsistent, failed }

    /// §2.2: a teen who has turned 18. The month and year are used for this one answer and not kept.
    static func raise(year: Int, month: Int) async -> RaiseResult {
        // The contract's field names; sent for this one check, never kept (not the AI payload's banned field).
        let body: [String: Any] = ["birthYear": year, "birthMonth": month, "src": "gate"]
        guard let (code, _) = await post("/teen/age-band/raise", body) else { return .failed }
        switch code {
        case 200..<300:
            AgeGate.record(.adult, source: .raised)
            UserDefaults.standard.set(AgeBand.adult.rawValue, forKey: sentKey)
            return .adult
        case 403: return .notYet
        case 422: return .inconsistent
        default: return .failed
        }
    }

    struct YouthPlanReply: Decodable { let planId: String; let title: String?; let startDay: String; let endDay: String?; let label: String?; let welcome: String? }
    enum RedeemResult { case ok(YouthPlanReply), notFound, failed }

    /// §2.5: redeem a youth-group code. Content only: no name goes up, nothing comes back to the leader but one
    /// anonymous count. `first` is sent once per code, ever, from this phone.
    static func redeemYouthCode(_ raw: String) async -> RedeemResult {
        let code = normalizeYouthCode(raw)
        guard !code.isEmpty else { return .notFound }
        let firstKey = "teen.youthRedeemed." + code
        let first = !UserDefaults.standard.bool(forKey: firstKey)
        let signedIn = AccountStore.shared.uid != nil
        guard let (status, data) = await post("/youth-codes/redeem", ["code": code, "first": first && signedIn], auth: signedIn) else { return .failed }
        if status == 404 { return .notFound }
        guard (200..<300).contains(status), let data, let reply = try? JSONDecoder().decode(YouthPlanReply.self, from: data) else { return .failed }
        if signedIn { UserDefaults.standard.set(true, forKey: firstKey) }
        return .ok(reply)
    }

    /// "yg-ab12 cd34" → "YG-AB12-CD34" (pure, tested). Anything else that isn't a code comes back empty.
    nonisolated static func normalizeYouthCode(_ raw: String) -> String {
        let chars = raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard chars.hasPrefix("YG"), chars.count == 10 else { return "" }
        let body = Array(chars.dropFirst(2))
        return "YG-" + String(body[0..<4]) + "-" + String(body[4..<8])
    }

    enum SeatResult: Equatable { case applied, refused(String), failed }

    /// §2.6: the Family plan seat code a parent gives. The seat is this phone's anonymous sign-in.
    static func redeemFamilySeat(_ code: String) async -> SeatResult {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty, let (status, data) = await post("/teen/family-seat", ["code": String(c.prefix(64))]) else { return .failed }
        let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        if (200..<300).contains(status), j["applied"] as? Bool != false {
            await AccountStore.shared.refreshAccount()
            return .applied
        }
        if status == 409 {
            return .refused((j["reason"] as? String) == "not_for_teens" ? "This code is for a plan Teen Mode doesn't include. Ask your parent for the Family code."
                            : "That code didn't work. Check it with your parent and try again.")
        }
        return .failed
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
        UserDefaults.standard.set(data, forKey: reviewKey)
    }

    /// "Reviewed by {name}, {credential} · {date}" once the clinician sign-off is recorded (TeenContent.healthGuidesSignedOff),
    /// otherwise nil: an "Awaiting medical review" line is never shown (App Review 1.4.1; the guides are hidden until then).
    static func reviewLine(for id: String) -> String? {
        guard TeenContent.healthGuidesSignedOff, let data = UserDefaults.standard.data(forKey: reviewKey),
              let p = try? JSONDecoder().decode(ContentProfile.self, from: data), let h = p.health, let r = h.reviewer else { return nil }
        let on = h.items.first(where: { $0.id == id })?.reviewedOn ?? h.items.compactMap(\.reviewedOn).max()
        return tr("Reviewed by \(r.name), \(r.credential)") + (on.map { " · " + $0 } ?? "")
    }
}
