import Foundation
import CryptoKit

/// Personal files HolySteps keeps in Application Support (walks with their routes, the baby log and its family shares,
/// sermon notes, the skin journal's list and photos, the profile photo, the kept legacy messages) are sealed the same way
/// as the settings (SealedDefaults): AES-256-GCM with the class's own data key (Keychain, AfterFirstUnlockThisDeviceOnly,
/// wrapped by the Secure Enclave where there is one), on top of iOS file protection. A file copied off the phone — an
/// unencrypted computer backup, a forensic image taken after the first unlock — holds only ciphertext.
///
/// Format: "HSF1", one class byte (0 = bg, 1 = fg), then the AES-GCM combined box. The file's name and class are
/// authenticated with it, so one file can't be passed off as another. A file without the header is an older plain
/// save: `read` returns it and, given `migrateAs`, seals it in place (written, read back and compared before it is
/// replaced; on any failure the plain file stays and the next read tries again).
enum SealedFile {
    static let magic = Data("HSF1".utf8)

    enum Failure: Error { case noKey, sealing }

    static func aad(_ name: String, _ c: SealedDefaults.DataClass) -> Data { Data("holysteps-sealed-file-v1:\(c.rawValue):\(name)".utf8) }

    static func seal(_ plain: Data, name: String, _ c: SealedDefaults.DataClass, key: SymmetricKey) -> Data? {
        guard let box = try? AES.GCM.seal(plain, using: key, authenticating: aad(name, c)).combined else { return nil }
        return magic + Data([c == .fg ? 1 : 0]) + box
    }

    /// The class a sealed file says it is, or nil for a plain (older) file.
    static func sealedClass(_ data: Data) -> SealedDefaults.DataClass? {
        guard data.count > 5 + 28, data.prefix(4) == magic else { return nil }
        switch data[data.startIndex + 4] { case 0: return .bg; case 1: return .fg; default: return nil }
    }

    static func open(_ data: Data, name: String, key: (SealedDefaults.DataClass) -> SymmetricKey?) -> Data? {
        guard let c = sealedClass(data), let k = key(c), let box = try? AES.GCM.SealedBox(combined: data.dropFirst(5)) else { return nil }
        return try? AES.GCM.open(box, using: k, authenticating: aad(name, c))
    }

    static func protection(_ c: SealedDefaults.DataClass) -> Data.WritingOptions {
        c == .fg ? .completeFileProtection : .completeFileProtectionUntilFirstUserAuthentication
    }

    /// Seals `plain` and writes it atomically. Throws (and writes nothing) when the key can't be reached: a personal file
    /// is never written in the clear.
    static func write(_ plain: Data, to url: URL, _ c: SealedDefaults.DataClass,
                      key: (SealedDefaults.DataClass) -> SymmetricKey? = { SealedKeys.key(for: $0) }) throws {
        guard let k = key(c) else { throw Failure.noKey }
        guard let sealed = seal(plain, name: url.lastPathComponent, c, key: k) else { throw Failure.sealing }
        try sealed.write(to: url, options: [.atomic, protection(c)])
    }

    /// The file's plain bytes: opened if sealed, as they are if it is an older plain save. nil when it is missing,
    /// can't be read now (locked) or can't be opened (its key isn't reachable yet). `migrateAs`: seal a plain file in place.
    static func read(_ url: URL, migrateAs c: SealedDefaults.DataClass? = nil,
                     key: @escaping (SealedDefaults.DataClass) -> SymmetricKey? = { SealedKeys.key(for: $0) }) -> Data? {
        guard let raw = try? Data(contentsOf: url) else { return nil }
        if sealedClass(raw) != nil { return open(raw, name: url.lastPathComponent, key: key) }
        if let c = migrateAs { migrate(raw, at: url, c, key: key) }
        return raw
    }

    /// Seals an older plain file in place, only once the sealed copy has been read back and matches.
    @discardableResult
    static func migrate(_ plain: Data, at url: URL, _ c: SealedDefaults.DataClass,
                        key: (SealedDefaults.DataClass) -> SymmetricKey?) -> Bool {
        guard let k = key(c), let sealed = seal(plain, name: url.lastPathComponent, c, key: k),
              open(sealed, name: url.lastPathComponent, key: { _ in k }) == plain else { return false }
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).sealing")
        do {
            try sealed.write(to: tmp, options: [.atomic, protection(c)])
            guard (try? Data(contentsOf: tmp)) == sealed else { try? FileManager.default.removeItem(at: tmp); return false }
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return false
        }
    }
}
