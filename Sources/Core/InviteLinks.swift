import Foundation

/// Invite links (security audit S1 / FIXPLAN S7). An invite code is a secret: it lets anyone join the group, and for
/// a shared baby log or partner coaching it holds the very key the shared data is sealed with. A browser never sends
/// what comes after "#" to the server, and link previews and access logs don't see it, so new links carry the code
/// there:
///   https://holysteps.org/join#c=CODE            (and &t=KIND for codes with no prefix: safety, baby)
/// Links made by older versions (https://holysteps.org/join?c=CODE&t=KIND, holysteps://join?c=…, /join/CODE) are
/// still read, so invites already sent keep working; only the new form is made.
enum InviteLinks {
    static let base = "https://holysteps.org/join"

    /// The link to share for [code]. [kind] is added only for codes without a prefix (as before).
    static func url(code: String, kind: String? = nil) -> URL {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        // A sealed group's invite (CODE-SECRET): the code and the key both go after "#" (SGInvite).
        if let inv = SGInvite.parse(c) { return inv.url(base: base) }
        // A safety circle's invite with its circle key (CODE-SECRET[-KID]): c=CODE&t=safety&k=SECRET[&e=KID], all after
        // "#" (the same link Android makes).
        if kind == "safety", case let parts = SafetyModel.splitInvite(c), let secret = parts.secret {
            var f = URLComponents()
            f.queryItems = [URLQueryItem(name: "c", value: parts.code), URLQueryItem(name: "t", value: "safety"), URLQueryItem(name: "k", value: secret)]
                + (parts.kid > 0 ? [URLQueryItem(name: "e", value: String(parts.kid))] : [])
            return URL(string: base + "#" + (f.percentEncodedQuery ?? "")) ?? URL(string: base)!
        }
        var f = URLComponents()
        var items = [URLQueryItem(name: "c", value: c)]
        if let kind, !kind.isEmpty, !c.contains("-") { items.append(URLQueryItem(name: "t", value: kind)) }
        f.queryItems = items
        // URLComponents writes "c=…&t=…" with the same escaping a query gets; it goes after "#" here.
        let fragment = f.percentEncodedQuery ?? ""
        return URL(string: base + "#" + fragment) ?? URL(string: base)!
    }

    /// The code and kind in a link of ours: the fragment first (the new form), then the query (older links). Both nil
    /// when there is neither.
    static func parts(_ url: URL) -> (code: String?, kind: String?) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func value(_ items: [URLQueryItem]?, _ names: [String]) -> String? {
            items?.first { names.contains($0.name.lowercased()) }?.value?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
        }
        var fragmentItems: [URLQueryItem]?
        if let frag = comps?.percentEncodedFragment, !frag.isEmpty {
            var f = URLComponents()
            f.percentEncodedQuery = frag
            fragmentItems = f.queryItems
        }
        var code = value(fragmentItems, ["c", "code"]) ?? value(comps?.queryItems, ["c", "code"])
        let kind = value(fragmentItems, ["t"]) ?? value(comps?.queryItems, ["t"])
        // A sealed group's key (k=, after "#"): carried along as the typed form CODE-SECRET, so whoever takes the
        // code from here (the invite inbox, a scanned QR code) can open the group.
        if let c = code, let k = value(fragmentItems, ["k"]) ?? value(comps?.queryItems, ["k"]),
           SGInvite.parse(c + "-" + k) != nil || (kind?.lowercased() == "safety" && SafetyModel.splitInvite(c + k).secret != nil) {
            code = c + "-" + k
            // A safety key's epoch (e=, after a rotation) travels as the typed form's "-KID".
            if kind?.lowercased() == "safety", let e = (value(fragmentItems, ["e"]) ?? value(comps?.queryItems, ["e"])).flatMap({ Int($0) }),
               e > 0, e < 10_000 { code = c + "-" + k + "-\(e)" }
        }
        return (code, kind)
    }

    /// The code in a pasted or scanned link of any form we have made, or nil when [text] isn't such a link.
    static func code(inLink text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t), url.scheme != nil else { return nil }
        return parts(url).code
    }
}

private extension String {
    var nilIfBlank: String? { isEmpty ? nil : self }
}
