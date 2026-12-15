import Foundation

/// Firestore-shaped values and documents, now kept in the end-to-end encrypted relay (RelayDocs).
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

/// The shared-document API the social screens use. Local-only (owner decision 4): it is no longer Google's Firestore.
/// Every call goes to RelayDocs, an end-to-end encrypted relay with a replica of each group on this phone; no sign-in,
/// no account id and nothing readable reaches HolySteps' server (RelayDocs.swift, audit/local-only/RELAY-API.md).
enum Firestore {
    /// Kept for older call sites: there is always a store now (no Firebase project needed).
    static var base: String? { "relay" }
    /// Responses an older build cached through the shared, on-disk URLCache are dropped once (RelayDocs and
    /// RelayGroups already use an ephemeral session, so nothing of this store's own is cached going forward).
    static let purgeSharedURLCacheOnce: Void = {
        if !UserDefaults.hs.bool(forKey: "urlCachePurged.v1") {
            URLCache.shared.removeAllCachedResponses()
            UserDefaults.hs.set(true, forKey: "urlCachePurged.v1")
        }
    }()

    static func newId() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<20).map { _ in chars.randomElement()! })
    }

    static func get(_ path: String) async throws -> FSDoc? {
        try await RelayDocs.shared.get(path)
    }

    struct Filter { let field: String; let op: String; let value: FSValue }   // op: EQUAL, ARRAY_CONTAINS, GREATER_THAN …

    /// Documents of one collection under `parent` ("" for the top level), filtered and sorted.
    static func query(_ collection: String, parent: String = "", filters: [Filter] = [], orderBy: String? = nil,
                      descending: Bool = true, thenBy: String? = nil, thenDescending: Bool = false, limit: Int = 100) async throws -> [FSDoc] {
        try await RelayDocs.shared.query(collection, parent: parent, filters: filters, orderBy: orderBy, descending: descending,
                                         thenBy: thenBy, thenDescending: thenDescending, limit: limit)
    }

    /// The writes land together per group (each group's mailbox applies them as one batch, or not at all).
    static func commit(_ writes: [FSWrite]) async throws {
        // Groups (sg/…) travel as typed relay messages shared with Android (RelayGroups); the rest stays in RelayDocs.
        let groups = writes.filter { Self.path(of: $0).hasPrefix("sg/") }
        let rest = writes.filter { !Self.path(of: $0).hasPrefix("sg/") }
        if !groups.isEmpty { try await SG.commit(groups) }
        if !rest.isEmpty { try await RelayDocs.shared.commit(rest) }
    }

    static func path(of w: FSWrite) -> String {
        switch w {
        case .set(let p, _, _), .update(let p, _, _, _, _, _), .delete(let p), .merge(let p, _), .createStamped(let p, _, _),
             .removeFromArray(let p, _, _): return p
        }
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
