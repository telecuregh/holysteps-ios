import Foundation
import CryptoKit

/// Live Rooms end-to-end encryption (shared spec "Live Rooms E2EE", the same on the web, Android and iOS).
/// LiveKit's own frame encryption (AES-GCM) with one shared key per room, default LiveKit ratchet settings:
///   k = HKDF-SHA256(ikm = Kg, salt = UTF-8 "hs-live-e2ee-v1", info = UTF-8 roomName, L = 32)
/// where Kg is the group's current relay key (the one its messages are sealed with) and roomName the LiveKit room name.
/// LiveKit takes the shared key as the string base64url(k) without padding (BaseKeyProvider uses its UTF-8 bytes, as
/// the JS ExternalE2EEKeyProvider and Android's setSharedKey do). Pure, so the shared test vector checks it.
enum LiveE2EE {
    static let salt = "hs-live-e2ee-v1"

    /// The shared key string for [roomName], or nil when there is no usable group key or room name (then the room
    /// must not open: there is no plaintext fallback).
    static func roomKey(kg: SymmetricKey, roomName: String) -> String? {
        guard kg.bitCount == 256, !roomName.isEmpty else { return nil }
        let k = HKDF<SHA256>.deriveKey(inputKeyMaterial: kg, salt: Data(salt.utf8), info: Data(roomName.utf8), outputByteCount: 32)
        return b64url(k.withUnsafeBytes { Data($0) })
    }

    static func roomKey(kgBytes: Data, roomName: String) -> String? { roomKey(kg: SymmetricKey(data: kgBytes), roomName: roomName) }

    /// The LiveKit room a voice pass is for: the `video.room` claim of its token (read only, not trusted for anything
    /// else; LiveKit's server checks the token). Nil when the token can't be read.
    static func roomName(fromToken token: String) -> String? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let payload = fromB64url(String(parts[1])),
              let j = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let video = j["video"] as? [String: Any], let room = video["room"] as? String, !room.isEmpty else { return nil }
        return room
    }

    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func fromB64url(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}

/// Closing a group's old mailbox after a rekey (shared spec "Invite revocation on removal"), so the old invite stops
/// working completely. The rekey message for each remaining member waits in the OLD mailbox, so it may only close once
/// every member the new key was wrapped to has shown up in the NEW mailbox (any signed message of theirs there: they
/// took the key and re-sent their card), or once the relay's 7-day item expiry has passed (after that the rekey message
/// is gone from the relay anyway), whichever comes first. A member who leaves or is removed meanwhile isn't waited for.
/// Pure, so the rule is unit tested; RelayGroups keeps one per old epoch and retries the close on later syncs.
struct PendingClose: Equatable {
    static let maxWaitMs: Int64 = 7 * 86_400_000

    let gid: String
    /// The epoch whose mailbox closes.
    let epoch: Int
    /// When the rekey was sent.
    let at: Int64
    /// The members the new key was wrapped to who haven't shown up in the new mailbox yet.
    var waitingFor: Set<String>

    /// Someone was heard from in the new mailbox.
    mutating func heard(from member: String) { waitingFor.remove(member) }

    /// Whether the old mailbox may close now. [members]: the group's members now.
    func due(now: Int64, members: [String]) -> Bool {
        waitingFor.intersection(members).isEmpty || now - at >= Self.maxWaitMs
    }

    func toJSON() -> [String: Any] { ["gid": gid, "epoch": epoch, "at": at, "wait": Array(waitingFor).sorted()] }

    static func from(_ j: [String: Any]) -> PendingClose? {
        guard let gid = j["gid"] as? String, !gid.isEmpty else { return nil }
        let epoch = (j["epoch"] as? NSNumber)?.intValue ?? -1
        let at = (j["at"] as? NSNumber)?.int64Value ?? 0
        guard epoch >= 0, at > 0 else { return nil }
        return PendingClose(gid: gid, epoch: epoch, at: at, waitingFor: Set((j["wait"] as? [String]) ?? []))
    }
}
