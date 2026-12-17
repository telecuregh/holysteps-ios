import Foundation
import CryptoKit

/// Universal links (applinks:holysteps.org, see project.yml) and the holysteps:// scheme, routed to the screen they
/// name. A link only ever opens a screen: joining still waits for the person's own tap (JoinInviteView).
///  - /get                     the smart install link every share uses: just opens the app
///  - /s/<type>/<id>           a shared item: sermon, verse, duel, quiz, garden, recap, or an invite code
///  - /join#c=CODE            an invite (InviteInbox); links from older versions: /join?c=CODE, /join/CODE
///  - /sermon/<id>             a sermon's own page: opens its player
///  - /link#…                  HolySteps Link (HSLink)
///  - /duel#d=CODE            a Scripture Duel challenge (DuelChallenge): the code is read from the fragment only
///  - /family#t=TOKEN         My Faith Family (FaithFamily): the token is read from the fragment only. A join or duel
///                            link may carry `ft=TOKEN` too: it is offered after that screen is closed.
enum DeepLinks {
    static let hosts: Set<String> = ["holysteps.org", "www.holysteps.org"]

    /// Whether a link is one of ours (the https site or the app's own scheme).
    static func isOurs(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        if scheme == "holysteps" { return true }
        return scheme == "https" && hosts.contains(url.host?.lowercased() ?? "")
    }

    /// Opens what the link names. Returns false when the link isn't ours (the system then does nothing more).
    @MainActor @discardableResult
    static func open(_ url: URL) -> Bool {
        guard isOurs(url) else { return false }
        // A campaign code on the link (?c=<slug>) is remembered on this phone, once, for the first-open counts (InstallCampaign).
        InstallCampaign.noteLink(url)
        // HolySteps Link: the computer's code opened as a link. Nothing is sent until Send is tapped.
        // Teen Mode: a link opens only what Teen Mode shows (no invites, computer links or adult screens).
        if HSLink.isLinkURL(url) { if !TeenProfile.isTeen { TabRouter.shared.quick = .link(HSLink.parse(url: url)) }; return true }
        if let r = route(url), TeenProfile.allows(r) {
            // A duel link answers the new-install "Did a friend send you a challenge?" question: it never shows over it.
            if case .duelChallenge = r { DuelChallengeFirstLaunch.dismissForever() }
            TabRouter.shared.quick = r
        }
        // My Faith Family: a token on a group invite or a duel link waits until that screen is closed (FaithFamilyOffers
        // drops it for teens, Kids Mode, a phone that can't choose who brought it, or one it already asked about).
        if let first = firstPart(url), first == "join" || first == "duel" { FaithFamilyOffers.shared.offer(FaithFamily.offeredToken(in: url)) }
        return true
    }

    /// The screen a link names, or nil when it only opens the app (/get, the home page, an unknown path).
    static func route(_ url: URL) -> QuickRoute? {
        // holysteps://join?c=… keeps its host as the first path part; https links use the path.
        var parts = url.path.split(separator: "/").map(String.init)
        if url.scheme?.lowercased() == "holysteps", let h = url.host, !h.isEmpty { parts.insert(h, at: 0) }
        guard let first = parts.first?.lowercased() else { return nil }
        switch first {
        case "join":
            // A youth-group code (TEEN-CONTRACT §2.5): /join#y=YG-XXXX-XXXX, read from the fragment only.
            if let y = youthCode(url) { return .youthCode(y) }
            // New links carry the code after "#" (InviteLinks); older ones in the query or the path still work.
            let invite = InviteLinks.parts(url)
            if parts.count >= 2 { return .invite(InviteInbox.validate(code: parts[1], kind: invite.kind)) }
            return .invite(InviteInbox.validate(code: invite.code ?? "", kind: invite.kind))
        case "duel":
            // https://holysteps.org/duel#d=CODE and holysteps://duel#d=CODE. The code travels after "#" only (no server sees
            // it); a "?d=" in the query is not accepted. A link only opens the challenge screen: nothing posts until Play.
            if let c = DuelChallenge.code(inLink: url) { return .duelChallenge(c) }
            return nil
        case "family":
            // https://holysteps.org/family#t=TOKEN[&r=REF] and holysteps://family#t=…: the Faith Family screen, which asks
            // "Did this person bring you to HolySteps?" when this phone may still choose. Hidden when the switch is off.
            guard FaithFamilyFlag.isOn else { return nil }
            return .faithFamily(FaithFamily.familyToken(in: url))
        case "sermon":
            guard parts.count >= 2, let s = SermonLibrary.sermon(clean(parts[1])) else { return nil }
            return .sermon(s.id)
        case "s":
            guard parts.count >= 2 else { return nil }
            let id = parts.count >= 3 ? clean(parts[2]) : ""
            switch parts[1].lowercased() {
            case "sermon":
                guard let s = SermonLibrary.sermon(id) else { return nil }
                return .sermon(s.id)
            case "join", "invite", "circle", "church", "relay", "group":
                return .invite(InviteInbox.validate(code: id, kind: query(url, "t")))
            case "verse", "devotional": return .feature("Read the Bible")
            case "duel": return .feature("Scripture duels")
            case "quiz": return .feature("Bible Quiz")
            case "garden", "testimony": return .feature("Prayer garden")
            case "recap", "year": return .feature("Your week")
            default: return nil
            }
        default:
            return nil   // /get and anything else: the app opens where it was
        }
    }

    /// The first part of a link's path (the host for holysteps://), lowercased.
    static func firstPart(_ url: URL) -> String? {
        var parts = url.path.split(separator: "/").map(String.init)
        if url.scheme?.lowercased() == "holysteps", let h = url.host, !h.isEmpty { parts.insert(h, at: 0) }
        return parts.first?.lowercased()
    }

    /// The youth-group code in a /join link's fragment ("y=YG-…"), normalized; nil when there is none.
    static func youthCode(_ url: URL) -> String? {
        guard let frag = url.fragment else { return nil }
        for part in frag.split(separator: "&") where part.lowercased().hasPrefix("y=") {
            let c = TeenServer.normalizeYouthCode(String(part.dropFirst(2)))
            if !c.isEmpty { return c }
        }
        return nil
    }

    private static func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name.lowercased() == name }?.value?.trimmingCharacters(in: .whitespaces)
    }

    /// Ids in links are letters, digits, "_" and "-" only (anything else is dropped).
    private static func clean(_ s: String) -> String {
        String(s.prefix(80).filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
    }
}

/// The one link every share carries: https://holysteps.org/get, which sends each phone to its own store (the App
/// Store on iPhone, Google Play on Android) and opens the app when it's installed. Tagged with the kind of share and
/// the sharer's referral code so share-driven installs can be counted:
///   https://holysteps.org/get?utm_source=share&utm_content=<type>&r=<refcode>
enum ShareLinks {
    /// The share kinds (utm_content), the same names Android uses.
    enum Kind: String { case verse, duel, quiz, garden, testimony, recap, devotional, prayer, invite, sermon, app, walk, workout }

    static func get(_ kind: Kind) -> URL {
        var c = URLComponents(string: "https://holysteps.org/get")!
        var items = [URLQueryItem(name: "utm_source", value: "share"), URLQueryItem(name: "utm_content", value: kind.rawValue)]
        // Walk pictures never carry the referral code: it is the same on every share, so it would tie all of a
        // person's walk posts together (and to their account), which helps anyone trying to find where they start.
        if carriesReferral(kind), let r = refCode { items.append(URLQueryItem(name: "r", value: r)) }
        c.queryItems = items
        return c.url!
    }

    static func text(_ kind: Kind) -> String { get(kind).absoluteString }

    /// Whether a share of this kind may carry the sharer's referral code (never a walk: see get).
    static func carriesReferral(_ kind: Kind) -> Bool { kind != .walk }

    /// The sharer's referral code: the first 10 hex characters of SHA-256("holysteps-ref:" + account id). It names
    /// no one: the server matches it by hashing its own account ids the same way. nil before the account exists.
    static var refCode: String? {
        guard let uid = UserDefaults.hs.string(forKey: "accountUid"), !uid.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data(("holysteps-ref:" + uid).utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(10))
    }
}
