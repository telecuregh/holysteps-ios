import Foundation
import SwiftUI

/// Profile pictures. No Firebase SDK here (same as Firestore.swift) — a small Storage REST client on the
/// account's own ID token, plus one field (`avatarUrl`) on `publicProfiles/{uid}` — NOT `users/{uid}`, which
/// firestore.rules keeps private to its own owner (`allow read: if isSelf(uid)`). `publicProfiles` is already
/// the one place other people's basic profile info (today just `displayName`/`duelRating`) is readable by any
/// signed-in user, one uid at a time, never listed — exactly what a circle-mate or partner needs to see a photo.
enum FirebaseStorageClient {
    enum StorageError: Error { case notSignedIn, failed(Int) }
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default; c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()
    private static var bucket: String? {
        (FirebaseConfig.values?["STORAGE_BUCKET"] as? String) ?? FirebaseConfig.projectId.map { "\($0).appspot.com" }
    }

    /// Uploads `data` at `path` (overwriting anything already there) and returns a URL anyone signed in can fetch.
    static func upload(_ data: Data, path: String, contentType: String) async throws -> URL {
        guard let tok = await AccountStore.shared.token(), let bucket else { throw StorageError.notSignedIn }
        let name = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? path
        guard let url = URL(string: "https://firebasestorage.googleapis.com/v0/b/\(bucket)/o?uploadType=media&name=\(name)") else {
            throw StorageError.failed(0)
        }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        // Firebase App Check (AppCheck.swift), monitor mode.
        if let check = await AppCheck.shared.token() { r.setValue(check, forHTTPHeaderField: "X-Firebase-AppCheck") }
        r.setValue(contentType, forHTTPHeaderField: "Content-Type")
        r.httpBody = data
        let (respData, resp) = try await session.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let j = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let token = j["downloadTokens"] as? String,
              let url = URL(string: "https://firebasestorage.googleapis.com/v0/b/\(bucket)/o/\(name)?alt=media&token=\(token)")
        else { throw StorageError.failed(code) }
        return url
    }
}

@MainActor
final class AvatarStore: ObservableObject {
    static let shared = AvatarStore()
    @Published private(set) var url: URL? {
        didSet { UserDefaults.standard.set(url?.absoluteString, forKey: "avatarUrl") }
    }
    @Published var message: String?
    @Published var uploading = false
    /// Other members' photos, fetched once per session and kept around (a circle can ask for the same uid many times).
    private var cache: [String: URL?] = [:]

    private init() {
        url = UserDefaults.standard.string(forKey: "avatarUrl").flatMap(URL.init)
    }

    /// Picks a photo, makes it safe, uploads it, and saves it to this account's profile. Returns whether it worked.
    ///
    /// Safety, in order: `UIImage(data:)` only succeeds for bytes that really decode as a supported image format —
    /// anything else (a renamed script, a polyglot file, a corrupt stream) is refused outright, before a single byte
    /// of it is ever stored or shown to anyone. A sane pixel-count cap catches a small file that would decode into
    /// a huge bitmap (a decompression-bomb shape) before that decode is drawn anywhere. Then the image is redrawn
    /// from scratch into a fixed 512×512 square and re-encoded as a fresh JPEG: since the output is a brand new
    /// bitmap built from pixel data alone, nothing from the original file — EXIF, GPS, ICC profiles, or any
    /// trailing/embedded bytes a crafted file might carry after its image data — survives into what gets uploaded.
    /// Storage's own rules (see storage.rules) double-check the type and size server-side too, in case a modified
    /// client ever skips this step.
    func setPhoto(_ raw: Data) async -> Bool {
        uploading = true
        defer { uploading = false }
        guard raw.count < 20_000_000, let image = UIImage(data: raw) else {
            message = tr("That doesn't look like a photo. Try another one."); return false
        }
        guard image.size.width * image.size.height < 60_000_000 else {
            message = tr("That photo's too large. Try another one."); return false
        }
        guard let clean = Self.resafe(image), let jpg = clean.jpegData(compressionQuality: 0.85), jpg.count < 2_000_000 else {
            message = tr("Couldn't process that photo. Try another one."); return false
        }
        guard let uid = await AccountStore.shared.ensureUid() else {
            message = AccountStore.shared.notConnectedMessage; return false
        }
        do {
            let downloadUrl = try await FirebaseStorageClient.upload(jpg, path: "avatars/\(uid).jpg", contentType: "image/jpeg")
            try await Firestore.commit([.merge("publicProfiles/\(uid)", ["avatarUrl": .string(downloadUrl.absoluteString)])])
            url = downloadUrl
            cache[uid] = downloadUrl
            return true
        } catch {
            message = error.togetherText(tr("Couldn't upload your photo. Check your connection and try again."))
            return false
        }
    }

    /// Redraws `image` into a clean, fixed-size square JPEG — the same treatment regardless of what the original
    /// carried. `UIImage.draw(in:)` still honors the source's EXIF orientation (so a sideways photo still comes out
    /// upright); what's thrown away is everything that wasn't pixel data.
    private static func resafe(_ image: UIImage) -> UIImage? {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat(); format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let s = max(size.width / image.size.width, size.height / image.size.height)
            let w = image.size.width * s, h = image.size.height * s
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }

    /// Another member's photo (a circle-mate, a partner), fetched once and cached for the rest of this session.
    func photo(for uid: String) async -> URL? {
        if let cached = cache[uid] { return cached }
        let found = (try? await Firestore.get("users/\(uid)"))?.fields["avatarUrl"]?.string
        let u = found.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        cache[uid] = u
        return u
    }
}

/// A small circular photo, or initials/an emoji when there isn't one yet — used anywhere a member's picture shows.
struct AvatarView: View {
    let uid: String
    let fallback: String   // an initial, or an emoji, shown until (or instead of) a real photo
    var size: CGFloat = 36
    @State private var url: URL?

    var body: some View {
        ZStack {
            Circle().fill(HS.cardFill)
            if let url {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { T(fallback).font(.scaled(size * 0.42)) }
                }
            } else {
                T(fallback).font(.scaled(size * 0.42))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: uid) { url = await AvatarStore.shared.photo(for: uid) }
    }
}
