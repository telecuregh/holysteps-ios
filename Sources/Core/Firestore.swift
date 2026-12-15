import Foundation

/// A small Firestore REST client on the account's own ID token (no Firebase SDK). Same collections and the
/// same firestore.rules as Android, so iPhone and Android people share one community.
enum FSValue: Equatable {
    case string(String), int(Int64), double(Double), bool(Bool), null
    case map([String: FSValue]), array([FSValue])
    /// A Firestore Timestamp (ms since 1970), for TTL fields like `exp` (a plain number doesn't work for TTL).
    /// Read back, a Timestamp comes as .int (ms), the same as before.
    case timestamp(Int64)

    var json: [String: Any] {
        switch self {
        case .string(let s): ["stringValue": s]
        case .int(let i): ["integerValue": String(i)]
        case .double(let d): ["doubleValue": d]
        case .bool(let b): ["booleanValue": b]
        case .null: ["nullValue": NSNull()]
        case .map(let m): ["mapValue": ["fields": m.mapValues(\.json)]]
        case .array(let a): ["arrayValue": ["values": a.map(\.json)]]
        case .timestamp(let ms): ["timestampValue": FSValue.iso(ms)]
        }
    }

    static func from(_ j: Any?) -> FSValue {
        guard let j = j as? [String: Any] else { return .null }
        if let s = j["stringValue"] as? String { return .string(s) }
        if let s = j["integerValue"] as? String { return .int(Int64(s) ?? 0) }
        if let n = j["integerValue"] as? NSNumber { return .int(n.int64Value) }
        if let d = j["doubleValue"] as? Double { return .double(d) }
        if let b = j["booleanValue"] as? Bool { return .bool(b) }
        if let t = j["timestampValue"] as? String {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let d = f.date(from: t) ?? ISO8601DateFormatter().date(from: t)
            return .int(Int64((d?.timeIntervalSince1970 ?? 0) * 1000))
        }
        if let m = (j["mapValue"] as? [String: Any])?["fields"] as? [String: Any] { return .map(m.mapValues { from($0) }) }
        if j["mapValue"] != nil { return .map([:]) }
        if let a = (j["arrayValue"] as? [String: Any])?["values"] as? [Any] { return .array(a.map { from($0) }) }
        if j["arrayValue"] != nil { return .array([]) }
        return .null
    }

    static func iso(_ ms: Int64) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    var string: String { if case .string(let s) = self { return s }; return "" }
    var int: Int64 {
        switch self { case .int(let i): i; case .timestamp(let i): i; case .double(let d): Int64(d); default: 0 }
    }
    var double: Double { switch self { case .double(let d): return d; case .int(let i): return Double(i); default: return 0 } }
    var bool: Bool { if case .bool(let b) = self { return b }; return false }
    var array: [FSValue] { if case .array(let a) = self { return a }; return [] }
    var map: [String: FSValue] { if case .map(let m) = self { return m }; return [:] }
}

struct FSDoc: Identifiable {
    let path: String          // e.g. "testimonies/abc"
    let fields: [String: FSValue]
    var id: String { String(path.split(separator: "/").last ?? "") }
    subscript(_ k: String) -> FSValue { fields[k] ?? .null }
}

enum FSWrite {
    /// Create or replace the whole document. `mustNotExist` makes it a create.
    case set(String, [String: FSValue], mustNotExist: Bool = false)
    /// Change only the named fields (the document must exist), with optional counter steps.
    /// [deleting]: fields to remove from the document (in the update mask with no value).
    case update(String, [String: FSValue], increments: [String: Int64] = [:], unions: [String: [FSValue]] = [:], removals: [String: [FSValue]] = [:],
                deleting: [String] = [])
    case delete(String)
    /// Change only the named fields, creating the document if it isn't there yet (Android's set(…, merge)).
    case merge(String, [String: FSValue])
    /// Create a new document whose named fields get the server's time (a Timestamp, for rules that compare with request.time).
    case createStamped(String, [String: FSValue], serverTime: [String])
    /// Take values out of a list field of an existing document, changing nothing else (Firestore's arrayRemove).
    case removeFromArray(String, field: String, values: [FSValue])
}

enum FSError: Error { case notSignedIn, denied, failed(Int) }

enum Firestore {
    static var base: String? {
        FirebaseConfig.projectId.map { "projects/\($0)/databases/(default)/documents" }
    }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        // Account documents (profile, groups, Teen Mode) must not land in the plain Cache.db on disk (Library/Caches).
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Responses earlier versions cached there through the shared cache are dropped once.
        if !UserDefaults.hs.bool(forKey: "urlCachePurged.v1") {
            URLCache.shared.removeAllCachedResponses()
            UserDefaults.hs.set(true, forKey: "urlCachePurged.v1")
        }
        return URLSession(configuration: c)
    }()

    static func newId() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<20).map { _ in chars.randomElement()! })
    }

    private static func call(_ url: String, method: String, body: [String: Any]? = nil) async throws -> Any? {
        guard let tok = await AccountStore.shared.token(), let u = URL(string: url) else { throw FSError.notSignedIn }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        // Firebase App Check (AppCheck.swift): monitor mode, so a request without a token still goes through.
        if let check = await AppCheck.shared.token() { r.setValue(check, forHTTPHeaderField: "X-Firebase-AppCheck") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await session.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        if code == 403 { throw FSError.denied }
        guard (200..<300).contains(code) else { throw FSError.failed(code) }
        return data.isEmpty ? nil : try JSONSerialization.jsonObject(with: data)
    }

    private static func doc(_ j: [String: Any]) -> FSDoc? {
        guard let name = j["name"] as? String, let b = base, let r = name.range(of: b + "/") else { return nil }
        let fields = (j["fields"] as? [String: Any] ?? [:]).mapValues { FSValue.from($0) }
        return FSDoc(path: String(name[r.upperBound...]), fields: fields)
    }

    static func get(_ path: String) async throws -> FSDoc? {
        guard let b = base else { throw FSError.notSignedIn }
        let j = try await call("https://firestore.googleapis.com/v1/\(b)/\(path)", method: "GET") as? [String: Any]
        return j.flatMap(doc)
    }

    struct Filter { let field: String; let op: String; let value: FSValue }   // op: EQUAL, ARRAY_CONTAINS, GREATER_THAN …

    /// Documents of one collection under `parent` ("" for the top level), filtered and sorted.
    static func query(_ collection: String, parent: String = "", filters: [Filter] = [], orderBy: String? = nil,
                      descending: Bool = true, thenBy: String? = nil, thenDescending: Bool = false, limit: Int = 100) async throws -> [FSDoc] {
        guard let b = base else { throw FSError.notSignedIn }
        var q: [String: Any] = ["from": [["collectionId": collection]], "limit": limit]
        let f = filters.map { ["fieldFilter": ["field": ["fieldPath": $0.field], "op": $0.op, "value": $0.value.json]] }
        if f.count == 1 { q["where"] = f[0] } else if f.count > 1 { q["where"] = ["compositeFilter": ["op": "AND", "filters": f]] }
        if let orderBy {
            var order: [[String: Any]] = [["field": ["fieldPath": orderBy], "direction": descending ? "DESCENDING" : "ASCENDING"]]
            // A second sort key (Scripture Duel challenges: score, then time), matching the composite index.
            if let thenBy { order.append(["field": ["fieldPath": thenBy], "direction": thenDescending ? "DESCENDING" : "ASCENDING"]) }
            q["orderBy"] = order
        }
        let url = "https://firestore.googleapis.com/v1/\(b)\(parent.isEmpty ? "" : "/" + parent):runQuery"
        let rows = try await call(url, method: "POST", body: ["structuredQuery": q]) as? [[String: Any]] ?? []
        return rows.compactMap { ($0["document"] as? [String: Any]).flatMap(doc) }
    }

    /// Every write lands together or not at all (the rules check them as one).
    static func commit(_ writes: [FSWrite]) async throws {
        guard let b = base else { throw FSError.notSignedIn }
        let w: [[String: Any]] = writes.map { write in
            switch write {
            case .set(let p, let f, let mustNotExist):
                var x: [String: Any] = ["update": ["name": "\(b)/\(p)", "fields": f.mapValues(\.json)]]
                if mustNotExist { x["currentDocument"] = ["exists": false] }
                return x
            case .update(let p, let f, let inc, let uni, let rem, let del):
                var x: [String: Any] = ["update": ["name": "\(b)/\(p)", "fields": f.mapValues(\.json)],
                                        "updateMask": ["fieldPaths": Array(f.keys) + del.filter { f[$0] == nil }],
                                        "currentDocument": ["exists": true]]
                let t: [[String: Any]] = inc.map { ["fieldPath": $0.key, "increment": ["integerValue": String($0.value)]] }
                    + uni.map { ["fieldPath": $0.key, "appendMissingElements": ["values": $0.value.map(\.json)]] }
                    + rem.map { ["fieldPath": $0.key, "removeAllFromArray": ["values": $0.value.map(\.json)]] }
                if !t.isEmpty { x["updateTransforms"] = t }
                return x
            case .delete(let p):
                return ["delete": "\(b)/\(p)"]
            case .merge(let p, let f):
                return ["update": ["name": "\(b)/\(p)", "fields": f.mapValues(\.json)], "updateMask": ["fieldPaths": Array(f.keys)]]
            case .removeFromArray(let p, let field, let values):
                return ["update": ["name": "\(b)/\(p)", "fields": [String: Any]()], "updateMask": ["fieldPaths": [String]()],
                        "currentDocument": ["exists": true],
                        "updateTransforms": [["fieldPath": field, "removeAllFromArray": ["values": values.map(\.json)]]]]
            case .createStamped(let p, let f, let st):
                return ["update": ["name": "\(b)/\(p)", "fields": f.mapValues(\.json)], "currentDocument": ["exists": false],
                        "updateTransforms": st.map { ["fieldPath": $0, "setToServerValue": "REQUEST_TIME"] }]
            }
        }
        _ = try await call("https://firestore.googleapis.com/v1/\(b):commit", method: "POST", body: ["writes": w])
    }

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    /// A TTL time (`exp`, ms) [ttl] seconds from [now], less a margin (a tenth of it, at most an hour), so a phone clock
    /// running a little ahead never lands past the rules' ceiling (now + N days by the server's clock). Android's
    /// SealedGroups.exp does the same.
    static func expMs(_ ttl: TimeInterval, from now: Int64 = nowMs) -> Int64 {
        let ms = Int64(ttl * 1000)
        return now + ms - min(3_600_000, ms / 10)
    }
}

extension Error {
    /// What to tell the person when a shared write (partner link, circle, group) fails. Only a real network failure
    /// says "check your connection": a rule that refused it says why, so nobody is sent chasing their Wi-Fi.
    @MainActor func togetherText(_ offline: String, denied: String = TogetherText.planNeeded) -> String {
        switch self as? FSError {
        case .denied: return denied
        case .notSignedIn: return AccountStore.shared.notConnectedMessage
        case .failed(let code): return tr("HolySteps couldn't save that right now (error {0}). Try again in a moment.").replacingOccurrences(of: "{0}", with: "\(code)")
        case nil: return offline
        }
    }
}

enum TogetherText {
    static var planNeeded: String {
        tr("Starting this needs a HolySteps plan on this iPhone's account. Open Profile → Plans to start one or redeem a code.")
    }
    static var codeRefused: String { tr("That code didn't work. Check it, or ask them for a new one.") }
}
