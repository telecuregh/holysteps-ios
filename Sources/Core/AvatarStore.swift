import Foundation
import SwiftUI

/// Profile pictures stay on this iPhone (owner decision, Dec 9 2026, "subpoena-free"). Nothing is uploaded: the photo is
/// one small file in Application Support, kept out of iCloud device backups and carried by the encrypted HolySteps
/// backup instead (Backup.backedUpFiles). Other people see initials. Earlier versions uploaded the photo to Firebase
/// Storage (`avatars/{uid}.jpg`); `migrateLegacy()` brings that copy down to the phone once and deletes it there.
@MainActor
final class AvatarStore: ObservableObject {
    static let shared = AvatarStore()
    nonisolated static let fileName = "avatar.jpg"
    /// Where earlier versions remembered the Storage download address.
    nonisolated static let legacyUrlKey = "avatarUrl"

    @Published private(set) var image: UIImage?
    @Published var message: String?
    @Published var uploading = false

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(fileName)
    }

    private init() {
        image = (try? Data(contentsOf: Self.fileURL)).flatMap(UIImage.init(data:))
        Task { await migrateLegacy() }
    }

    /// Picks a photo, makes it safe and keeps it on this phone. Returns whether it worked.
    ///
    /// Safety, in order: `UIImage(data:)` only succeeds for bytes that really decode as an image; a pixel-count cap
    /// catches a decompression bomb; then the image is redrawn into a fresh 512×512 JPEG, so nothing from the original
    /// file (EXIF, GPS, ICC profiles, trailing bytes) is kept.
    func setPhoto(_ raw: Data) async -> Bool {
        uploading = true
        defer { uploading = false }
        guard raw.count < 20_000_000, let picked = UIImage(data: raw) else {
            message = tr("That doesn't look like a photo. Try another one."); return false
        }
        guard picked.size.width * picked.size.height < 60_000_000 else {
            message = tr("That photo's too large. Try another one."); return false
        }
        guard let clean = Self.resafe(picked), let jpg = clean.jpegData(compressionQuality: 0.85), jpg.count < 2_000_000 else {
            message = tr("Couldn't process that photo. Try another one."); return false
        }
        guard Self.save(jpg) else { message = tr("Couldn't process that photo. Try another one."); return false }
        image = UIImage(data: jpg)
        return true
    }

    func removePhoto() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        image = nil
    }

    /// Reloads the photo after a restore wrote the file back.
    func reload() { image = (try? Data(contentsOf: Self.fileURL)).flatMap(UIImage.init(data:)) }

    @discardableResult
    static func save(_ jpg: Data) -> Bool {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do { try jpg.write(to: fileURL, options: [.atomic, .completeFileProtection]) } catch { return false }
        DeviceBackupExclusion.exclude(fileURL)
        return true
    }

    /// Earlier versions uploaded the photo to Firebase Storage. Download it once (if this phone doesn't have a photo
    /// yet), keep it here, then delete the uploaded copy. Retried at every launch until the delete succeeds.
    func migrateLegacy() async {
        let d = UserDefaults.standard
        guard let old = d.string(forKey: Self.legacyUrlKey), let url = URL(string: old), url.scheme == "https" else { return }
        if image == nil, let (data, resp) = try? await URLSession.shared.data(from: url),
           (resp as? HTTPURLResponse)?.statusCode == 200, let picked = UIImage(data: data),
           let clean = Self.resafe(picked), let jpg = clean.jpegData(compressionQuality: 0.85), Self.save(jpg) {
            image = UIImage(data: jpg)
        }
        if image == nil {
            // Not saved here yet: keep the address for the next launch unless the uploaded copy is already gone.
            let stillThere = await LegacyAvatarDeletion.reachable(url)
            if stillThere { return }
        }
        if await LegacyAvatarDeletion.delete() { d.removeObject(forKey: Self.legacyUrlKey) }
    }

    /// Redraws `image` into a clean, fixed-size square JPEG.
    static func resafe(_ image: UIImage) -> UIImage? {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat(); format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let s = max(size.width / image.size.width, size.height / image.size.height)
            let w = image.size.width * s, h = image.size.height * s
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }
}

/// Deletes the photo an earlier version uploaded to Firebase Storage (`avatars/{uid}.jpg`), with the account's own
/// sign-in. A missing file counts as deleted.
enum LegacyAvatarDeletion {
    private static var bucket: String? {
        (FirebaseConfig.values?["STORAGE_BUCKET"] as? String) ?? FirebaseConfig.projectId.map { "\($0).appspot.com" }
    }

    static func reachable(_ url: URL) async -> Bool {
        var r = URLRequest(url: url, timeoutInterval: 15); r.httpMethod = "HEAD"
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return true }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    static func delete() async -> Bool {
        guard let uid = await AccountStore.shared.ensureUid(), let tok = await AccountStore.shared.token(), let bucket else { return false }
        let name = "avatars/\(uid).jpg".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        guard let url = URL(string: "https://firebasestorage.googleapis.com/v0/b/\(bucket)/o/\(name)") else { return false }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "DELETE"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        if let check = await AppCheck.shared.token() { r.setValue(check, forHTTPHeaderField: "X-Firebase-AppCheck") }
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return false }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return (200..<300).contains(code) || code == 404
    }
}

/// A small circle with a member's initial or emoji. Other people's photos are never fetched from HolySteps.
struct AvatarView: View {
    let uid: String
    let fallback: String
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(HS.cardFill)
            T(fallback).font(.scaled(size * 0.42))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}
