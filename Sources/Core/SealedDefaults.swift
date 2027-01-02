import Foundation
import CryptoKit
import Security
#if canImport(UIKit)
import UIKit
#endif

// ═══════════════════════════════════════════════════════════════════════════════
// Local-only, "like drip" (LOCAL-ONLY-CONTRACT 2.1, owner decision 3): everything personal HolySteps keeps lives in
// two encrypted files on this phone, never in the plain UserDefaults plist.
//
//  - `UserDefaults.hs` is the app's settings store. It is a UserDefaults (so every call site keeps working), but each
//    value whose key is not on the short list of plain UI settings (`SealedDefaults.plainKeys`) is kept in memory and
//    written, sealed with AES-256-GCM (CryptoKit), to Library/HolyStepsSealed/{bg,fg}.hsv.
//  - Two classes, as the contract asks:
//      bg  – what background work needs (reminders, steps, walks, widgets): file protection
//            completeUntilFirstUserAuthentication, readable after the first unlock.
//      fg  – the most private writing (journal, prayers, Freedom, notes, AI history): file protection complete,
//            unreadable while the phone is locked.
//  - Each class has its own 256-bit data key in the Keychain, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly (never in
//    a backup, never on another phone). Where the phone has a Secure Enclave the data key is stored wrapped: a P-256
//    Secure Enclave key (its private half never leaves the enclave) and an ephemeral key agree on a wrapping key
//    (ECDH + HKDF-SHA256), which seals the data key with AES-GCM. The enclave can't hold AES keys itself, so wrapping is
//    the "where possible" part.
//  - Migration: at every start until it has finished, each personal key still in the plain plist is copied into the
//    sealed store, the file is written and read back, and only then is the plain copy removed. If anything fails, the
//    plain value stays and the next start tries again. Nothing is ever lost.
//  - While a class can't be read (the phone was restarted and not unlocked yet, or `fg` while it is locked), values
//    written are held in memory and merged when the file opens; what the file already holds wins, so a value worked out
//    from an empty read can never replace real data.
// ═══════════════════════════════════════════════════════════════════════════════

extension UserDefaults {
    /// HolySteps' own settings store: personal values sealed on this phone (SealedDefaults), UI settings plain.
    static let hs: UserDefaults = SealedDefaults.shared
}

extension Notification.Name {
    /// Posted (object: the class raw value, "bg" or "fg") when a sealed class could be read after being unreadable,
    /// so long-lived models that read empty values while the phone was locked can read again.
    static let sealedDefaultsDidOpen = Notification.Name("holysteps.sealedDefaultsDidOpen")
}

final class SealedDefaults: UserDefaults {
    enum DataClass: String, CaseIterable { case bg, fg }

    // MARK: Which keys stay plain, which are foreground-only

    /// The only app keys kept in the plain plist: they say nothing about the person (the app's language and theme), and
    /// the migration flag itself. Everything else HolySteps writes is sealed.
    static let plainKeys: Set<String> = Set(["hs_lang", "themeMode", migratedKey, "hs.sealed.lastMigration", "hs.identityMade", "hs.appLock.on"])
        .union(DataClass.allCases.map { SealedKeys.unwrapFailKey($0) })

    /// Keys written by iOS and Apple frameworks in the app's own domain (AppleLanguages, NSLanguages, WebKit…) start with
    /// a capital letter or an underscore; HolySteps' own keys never do. They stay where the frameworks expect them.
    /// Apple frameworks also write a few reverse-DNS keys ("com.apple.…") into the app's domain. They are not
    /// HolySteps' data and the frameworks read them from the plain plist, so the migration leaves them there.
    static func isSystemKey(_ key: String) -> Bool {
        guard let c = key.unicodeScalars.first else { return true }
        return c == "_" || CharacterSet.uppercaseLetters.contains(c) || key.hasPrefix("com.apple.")
    }

    static func isPlain(_ key: String) -> Bool { plainKeys.contains(key) || isSystemKey(key) }

    /// The most private writing: kept in the `fg` file (complete protection). Everything else personal is `bg`.
    static let fgKeys: Set<String> = [
        "journal", "prayers", "faithChat", "faithChatHistory", "aiChatHistory", "coachHistory",
        "freedom.note", "freedom.vault", "freedom.journal", "coachNote", "coachStressors", "checkIns",
        "homeGoal.faith", "homeGoal.wellness",
        "visionBoard.v1", "sermonNotes", "prayerJournal", "confessions", "gratitudeNotes",
    ]
    static func dataClass(for key: String) -> DataClass { fgKeys.contains(key) ? .fg : .bg }

    static let migratedKey = "hs.sealed.migrated.v1"

    // MARK: State

    private let plain: UserDefaults
    private let plainDomain: String
    private let directory: URL
    private let keyFor: (DataClass) -> SymmetricKey?
    private let lock = NSRecursiveLock()
    private var values: [DataClass: [String: Any]] = [:]
    private var opened: Set<DataClass> = []
    /// Writes made while a class couldn't be read (nil value = removed), merged when it opens.
    private var pending: [DataClass: [String: Any?]] = [:]
    private var registered: [String: Any] = [:]
    private var dirty: Set<DataClass> = []
    private var saveScheduled = false
    private var lastOpenTry: [DataClass: Date] = [:]
    private let ioQueue = DispatchQueue(label: "holysteps.sealed-defaults", qos: .utility)
    /// Notifies SealedStorage views (set by the app; tests leave it nil).
    var onChange: ((String) -> Void)?

    /// The app's store: the real Keychain-backed keys, the app's Library folder, and UserDefaults.standard for plain keys.
    static let shared: SealedDefaults = {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let s = SealedDefaults(directory: lib.appendingPathComponent("HolyStepsSealed", isDirectory: true),
                               plain: .standard, plainDomain: Bundle.main.bundleIdentifier ?? "com.holysteps.app",
                               keyFor: { SealedKeys.key(for: $0) })!
        s.onChange = { SealedKeyBox.changed($0) }
        s.observeAppLifecycle()
        s.migrateIfNeeded()
        // The Keychain side of the same rule: every item this device only, but the recovery code's and cycle key's.
        DispatchQueue.global(qos: .utility).async { KeychainAudit.run(); TempExports.purge() }
        return s
    }()

    /// `directory`: where the sealed files go. `plain`: the plain store and its domain name. `keyFor`: each class's key
    /// (nil while it can't be read). Tests pass their own.
    init?(directory: URL, plain: UserDefaults, plainDomain: String, keyFor: @escaping (DataClass) -> SymmetricKey?) {
        self.plain = plain
        self.plainDomain = plainDomain
        self.directory = directory
        self.keyFor = keyFor
        self.arguments = plain === UserDefaults.standard ? Self.launchArguments(ProcessInfo.processInfo.arguments) : [:]
        super.init(suiteName: "com.holysteps.app.sealed-shim")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        DeviceBackupExclusion.exclude(directory)
        for c in DataClass.allCases { _ = tryOpen(c) }
    }

    func fileURL(_ c: DataClass) -> URL { directory.appendingPathComponent("\(c.rawValue).hsv") }

    static let magic: [UInt8] = Array("HSD1".utf8)
    static func aad(_ c: DataClass) -> Data { Data("holysteps-sealed-defaults-v1:\(c.rawValue)".utf8) }

    /// Seals a dictionary for class `c` (binary plist inside AES-GCM). nil if it can't be encoded or sealed.
    static func seal(_ dict: [String: Any], key: SymmetricKey, _ c: DataClass) -> Data? {
        guard let plist = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0),
              let box = try? AES.GCM.seal(plist, using: key, authenticating: aad(c)), let combined = box.combined else { return nil }
        return Data(magic) + combined
    }

    /// Opens what `seal` made; nil when it isn't ours (wrong key, damaged, another phone).
    static func open(_ data: Data, key: SymmetricKey, _ c: DataClass) -> [String: Any]? {
        guard data.count > 4 + 28, Array(data.prefix(4)) == magic,
              let box = try? AES.GCM.SealedBox(combined: data.dropFirst(4)),
              let plist = try? AES.GCM.open(box, using: key, authenticating: aad(c)) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: plist, format: nil)) as? [String: Any]
    }

    /// Whether class `c` is open (its file was read, or there is none yet).
    func isOpen(_ c: DataClass) -> Bool { lock.lock(); defer { lock.unlock() }; return opened.contains(c) }

    /// Tries to open class `c` now (no retry delay). Returns whether it is open.
    @discardableResult
    func openNow(_ c: DataClass) -> Bool { tryOpen(c, force: true) }

    /// For stores that keep an fg value in memory (CheckInStore, FreedomStore): whether the app's fg class can be read
    /// now. A store loaded while it couldn't must load again before it changes anything, or its empty read would be
    /// saved over the real data once the class opens.
    static var fgReadable: Bool { (UserDefaults.hs as? SealedDefaults)?.openNow(.fg) ?? true }

    /// Tries to read class `c`'s file. Returns whether it is open now.
    @discardableResult
    private func tryOpen(_ c: DataClass, force: Bool = false) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if opened.contains(c) { return true }
        if !force, let last = lastOpenTry[c], Date().timeIntervalSince(last) < 2 { return false }
        lastOpenTry[c] = Date()
        let url = fileURL(c)
        let exists = FileManager.default.fileExists(atPath: url.path)
        guard let key = keyFor(c) else { return false }
        var loaded: [String: Any] = [:]
        if exists {
            // Unreadable while locked (complete protection): try again later, change nothing.
            guard let data = try? Data(contentsOf: url) else { return false }
            if let dict = Self.open(data, key: key, c) { loaded = dict }
            else {
                // Not ours to open (its key is gone: a phone restored without its Keychain). Never delete it: keep it aside.
                let aside = directory.appendingPathComponent("\(c.rawValue)-unreadable-\(Int(Date().timeIntervalSince1970)).hsv")
                try? FileManager.default.moveItem(at: url, to: aside)
            }
        }
        // Writes made while it was closed: what the file holds wins.
        for (k, v) in pending[c] ?? [:] where loaded[k] == nil {
            if let v { loaded[k] = v }
        }
        let hadPending = !(pending[c] ?? [:]).isEmpty
        pending[c] = nil
        values[c] = loaded
        opened.insert(c)
        if hadPending || !exists { dirty.insert(c); scheduleSave() }
        if exists || hadPending {
            DispatchQueue.main.async { NotificationCenter.default.post(name: .sealedDefaultsDidOpen, object: c.rawValue) }
        }
        return true
    }

    // MARK: Reading

    /// The sealed value for `key`, or (not migrated yet) its plain copy, or a registered default.
    private func sealedObject(_ key: String) -> Any? {
        let c = Self.dataClass(for: key)
        lock.lock(); defer { lock.unlock() }
        if !opened.contains(c) { tryOpen(c) }
        if opened.contains(c) {
            if let v = values[c]?[key] { return v }
            // A plain copy still there (written before the move, or by code outside this store): moved in now.
            if let p = plain.object(forKey: key) {
                values[c]?[key] = p
                dirty.insert(c); scheduleSave()
                plainLeftovers.insert(key)
                return p
            }
            return registered[key]
        }
        if let entry = pending[c]?[key] { return entry }
        return plain.object(forKey: key) ?? registered[key]
    }

    /// Plain copies picked up by a read, removed once the sealed file holding them is written.
    private var plainLeftovers: Set<String> = []

    override func object(forKey defaultName: String) -> Any? {
        if Self.isPlain(defaultName) { return plain.object(forKey: defaultName) }
        // Launch arguments ("-onboarded YES": the UI tests, Xcode schemes) win over saved values, as in UserDefaults.
        // They live only in memory for this run (the argument domain) and are never written to the sealed files.
        lock.lock(); let a = arguments[defaultName]; lock.unlock()
        if let a { return a }
        return sealedObject(defaultName)
    }

    /// Launch arguments for sealed keys, read once at init; a key the app writes or removes in this run stops following
    /// its argument (so "-onboarded NO" still lets setup finish).
    private var arguments: [String: Any]

    /// "-key value" pairs, as UserDefaults reads them: a value that parses as an old-style property list ("(en)", "{…}")
    /// is that list; "YES"/"NO"/"true"/"false" (any case) becomes a bool NSNumber and a plain integer or decimal becomes a
    /// numeric NSNumber, the same values `UserDefaults.standard.bool/integer/double(forKey:)` would read from the same
    /// argument — needed here because `@SealedStorage` reads through `object(forKey:)`, not a typed accessor, so a
    /// `Bool`/`Int`/`Double` property only recognizes an `NSNumber`, never the raw argument string. Anything else
    /// (`"male"`, `"KJV"`) stays its string.
    static func parseArgValue(_ raw: String) -> Any {
        if (raw.hasPrefix("(") && raw.hasSuffix(")")) || (raw.hasPrefix("{") && raw.hasSuffix("}")),
           let p = try? PropertyListSerialization.propertyList(from: Data(raw.utf8), format: nil) { return p }
        switch raw.lowercased() {
        case "yes", "true": return NSNumber(value: true)
        case "no", "false": return NSNumber(value: false)
        default: break
        }
        if let i = Int(raw) { return NSNumber(value: i) }
        if let d = Double(raw) { return NSNumber(value: d) }
        return raw
    }

    static func launchArguments(_ args: [String]) -> [String: Any] {
        var out: [String: Any] = [:]
        var i = 0
        while i + 1 < args.count {
            let a = args[i]
            let next = args[i + 1]
            // A bare flag ("-uiTestReset") is followed by the next "-key": it has no value of its own.
            let nextIsKey = next.hasPrefix("-") && Double(next) == nil
            if a.count > 1, a.hasPrefix("-"), !a.hasPrefix("--"), !nextIsKey {
                out[String(a.dropFirst())] = parseArgValue(next)
                i += 2
            } else { i += 1 }
        }
        return out
    }
    override func value(forKey key: String) -> Any? { object(forKey: key) }

    override func string(forKey defaultName: String) -> String? {
        let o = object(forKey: defaultName)
        if let s = o as? String { return s }
        if let n = o as? NSNumber { return n.stringValue }
        return nil
    }
    override func array(forKey defaultName: String) -> [Any]? { object(forKey: defaultName) as? [Any] }
    override func dictionary(forKey defaultName: String) -> [String: Any]? { object(forKey: defaultName) as? [String: Any] }
    override func data(forKey defaultName: String) -> Data? { object(forKey: defaultName) as? Data }
    override func stringArray(forKey defaultName: String) -> [String]? {
        guard let a = object(forKey: defaultName) as? [Any] else { return nil }
        let s = a.compactMap { $0 as? String }
        return s.count == a.count ? s : nil
    }
    override func integer(forKey defaultName: String) -> Int {
        let o = object(forKey: defaultName)
        if let n = o as? NSNumber { return n.intValue }
        if let s = o as? String { return Int(s) ?? Int(Double(s) ?? 0) }
        return 0
    }
    override func float(forKey defaultName: String) -> Float { Float(double(forKey: defaultName)) }
    override func double(forKey defaultName: String) -> Double {
        let o = object(forKey: defaultName)
        if let n = o as? NSNumber { return n.doubleValue }
        if let s = o as? String { return Double(s) ?? 0 }
        return 0
    }
    override func bool(forKey defaultName: String) -> Bool {
        let o = object(forKey: defaultName)
        if let n = o as? NSNumber { return n.boolValue }
        if let s = o as? String { return ["yes", "true", "1"].contains(s.lowercased()) }
        return false
    }
    override func url(forKey defaultName: String) -> URL? {
        let o = object(forKey: defaultName)
        if let s = o as? String { return s.hasPrefix("/") ? URL(fileURLWithPath: s) : URL(string: s) }
        if let u = o as? URL { return u }
        return nil
    }

    // MARK: Writing

    override func set(_ value: Any?, forKey defaultName: String) {
        if Self.isPlain(defaultName) { plain.set(value, forKey: defaultName); onChange?(defaultName); return }
        guard let value, !(value is NSNull) else { removeObject(forKey: defaultName); return }
        // Only property-list values can be kept (UserDefaults would refuse anything else too).
        guard PropertyListSerialization.propertyList(value, isValidFor: .binary) else { return }
        let c = Self.dataClass(for: defaultName)
        lock.lock()
        arguments[defaultName] = nil
        if !opened.contains(c) { tryOpen(c) }
        if opened.contains(c) { values[c]?[defaultName] = value; dirty.insert(c); scheduleSave() }
        else { if pending[c] == nil { pending[c] = [:] }; pending[c]?[defaultName] = .some(value) }
        if plain.object(forKey: defaultName) != nil { plainLeftovers.insert(defaultName) }
        lock.unlock()
        onChange?(defaultName)
    }
    override func set(_ value: Int, forKey defaultName: String) { set(NSNumber(value: value) as Any?, forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(NSNumber(value: value) as Any?, forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(NSNumber(value: value) as Any?, forKey: defaultName) }
    override func set(_ value: Bool, forKey defaultName: String) { set(NSNumber(value: value) as Any?, forKey: defaultName) }
    override func set(_ url: URL?, forKey defaultName: String) { set(url.map { $0.isFileURL ? $0.path : $0.absoluteString } as Any?, forKey: defaultName) }
    override func setValue(_ value: Any?, forKey key: String) { set(value, forKey: key) }

    override func removeObject(forKey defaultName: String) {
        if Self.isPlain(defaultName) { plain.removeObject(forKey: defaultName); onChange?(defaultName); return }
        let c = Self.dataClass(for: defaultName)
        lock.lock()
        arguments[defaultName] = nil
        if !opened.contains(c) { tryOpen(c) }
        if opened.contains(c) { values[c]?[defaultName] = nil; dirty.insert(c); scheduleSave() }
        else { if pending[c] == nil { pending[c] = [:] }; pending[c]?[defaultName] = .some(nil) }
        lock.unlock()
        plain.removeObject(forKey: defaultName)
        onChange?(defaultName)
    }

    override func register(defaults registrationDictionary: [String: Any]) {
        lock.lock()
        for (k, v) in registrationDictionary where !Self.isPlain(k) { registered[k] = v }
        lock.unlock()
        plain.register(defaults: registrationDictionary.filter { Self.isPlain($0.key) })
    }

    // MARK: Whole-domain views (backup, export, Teen sign-out, UI test reset)

    /// Everything HolySteps keeps: the plain settings plus every sealed value that can be read now.
    func allValues() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        for c in DataClass.allCases where !opened.contains(c) { tryOpen(c) }
        var out = plain.persistentDomain(forName: plainDomain) ?? [:]
        for c in DataClass.allCases {
            if let v = values[c] { out.merge(v) { _, sealed in sealed } }
            for (k, v) in pending[c] ?? [:] { out[k] = v }
        }
        return out
    }

    /// Classes that couldn't be read just now (their values are missing from `allValues`).
    var unreadableClasses: [DataClass] { lock.lock(); defer { lock.unlock() }; return DataClass.allCases.filter { !opened.contains($0) } }

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        domainName == plainDomain ? allValues() : plain.persistentDomain(forName: domainName)
    }

    override func dictionaryRepresentation() -> [String: Any] {
        var out = plain.dictionaryRepresentation()
        out.merge(registered) { cur, _ in cur }
        out.merge(allValues()) { _, mine in mine }
        return out
    }

    override func removePersistentDomain(forName domainName: String) {
        guard domainName == plainDomain else { plain.removePersistentDomain(forName: domainName); return }
        lock.lock()
        for c in DataClass.allCases {
            values[c] = [:]
            pending[c] = [:]
            opened.insert(c)
            dirty.insert(c)
        }
        plainLeftovers = []
        lock.unlock()
        let migrated = plain.bool(forKey: Self.migratedKey)
        plain.removePersistentDomain(forName: domainName)
        if migrated { plain.set(true, forKey: Self.migratedKey) }
        flush()
    }

    @discardableResult
    override func synchronize() -> Bool { flush(); return true }

    // MARK: Saving

    private func scheduleSave() {
        // Called with the lock held.
        guard !saveScheduled else { return }
        saveScheduled = true
        ioQueue.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.flush() }
    }

    /// Writes every changed class now (also at backgrounding and termination). A class that can't be written (the phone
    /// locked, for `fg`) stays changed and is written when the phone unlocks.
    func flush() {
        lock.lock()
        saveScheduled = false
        let toWrite = dirty.filter { opened.contains($0) }
        var snapshots: [DataClass: [String: Any]] = [:]
        for c in toWrite { snapshots[c] = values[c] ?? [:] }
        lock.unlock()
        var written: Set<DataClass> = []
        for (c, dict) in snapshots {
            guard let key = keyFor(c), let sealed = Self.seal(dict, key: key, c) else { continue }
            #if canImport(UIKit)
            let protection: Data.WritingOptions = c == .fg ? .completeFileProtection : .completeFileProtectionUntilFirstUserAuthentication
            #else
            let protection: Data.WritingOptions = []
            #endif
            do {
                try sealed.write(to: fileURL(c), options: [.atomic, protection])
                written.insert(c)
            } catch { continue }
        }
        lock.lock()
        for c in written {
            // Changed again while writing: keep it changed.
            if let now = values[c], NSDictionary(dictionary: now).isEqual(NSDictionary(dictionary: snapshots[c] ?? [:])) { dirty.remove(c) }
            else { scheduleSave() }
        }
        // Plain copies whose sealed value is now on disk are removed from the plist.
        let leftovers = plainLeftovers.filter { written.contains(Self.dataClass(for: $0)) }
        plainLeftovers.subtract(leftovers)
        lock.unlock()
        for k in leftovers { plain.removeObject(forKey: k) }
    }

    // MARK: Migration from the plain plist

    /// The personal keys still in the plain plist.
    func plainPersonalKeys() -> [String] {
        (plain.persistentDomain(forName: plainDomain) ?? [:]).keys.filter { !Self.isPlain($0) }
    }

    /// Moves every personal value out of the plain plist into the sealed files: copied, written, read back and compared,
    /// and only then removed from the plist. Idempotent; returns true when nothing personal is left in plain.
    @discardableResult
    func migrateIfNeeded() -> Bool {
        let domain = plain.persistentDomain(forName: plainDomain) ?? [:]
        let personal = domain.filter { !Self.isPlain($0.key) }
        if personal.isEmpty { plain.set(true, forKey: Self.migratedKey); return true }
        lock.lock()
        for c in DataClass.allCases where !opened.contains(c) { tryOpen(c, force: true) }
        var moved: [String: Any] = [:]
        for (k, v) in personal {
            let c = Self.dataClass(for: k)
            guard opened.contains(c), PropertyListSerialization.propertyList(v, isValidFor: .binary) else { continue }
            // A sealed value already there is newer (written since the move began): keep it.
            if values[c]?[k] == nil { values[c]?[k] = v }
            dirty.insert(c)
            moved[k] = v
        }
        lock.unlock()
        flush()
        // Read the files back from disk and check each moved value before removing its plain copy.
        var verified: [String] = []
        for c in DataClass.allCases {
            guard let key = keyFor(c), let data = try? Data(contentsOf: fileURL(c)), let disk = Self.open(data, key: key, c) else { continue }
            for (k, _) in moved where Self.dataClass(for: k) == c && disk[k] != nil { verified.append(k) }
        }
        for k in verified { plain.removeObject(forKey: k) }
        let done = verified.count == personal.count
        if done { plain.set(true, forKey: Self.migratedKey) }
        plain.set(AppStore.dayKey(), forKey: "hs.sealed.lastMigration")
        return done
    }

    // MARK: App lifecycle

    private func observeAppLifecycle() {
        #if canImport(UIKit)
        let nc = NotificationCenter.default
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            nc.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.flush() }
        }
        nc.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            for c in DataClass.allCases { self.tryOpen(c, force: true) }
            self.flush()
            self.migrateIfNeeded()
        }
        #endif
    }
}

// MARK: - Keys (Keychain, ThisDeviceOnly; wrapped by the Secure Enclave where there is one)

enum SealedKeys {
    private static let lock = NSLock()
    private static var cache: [SealedDefaults.DataClass: SymmetricKey] = [:]
    private static let service = "com.holysteps.app.sealed"

    static func account(_ c: SealedDefaults.DataClass) -> String { "sealedDefaults.\(c.rawValue).v1" }

    enum Lookup { case found(Data), notFound, unavailable }

    static func keychainGet(_ account: String) -> Lookup {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecSuccess, let d = out as? Data { return .found(d) }
        if status == errSecItemNotFound { return .notFound }
        return .unavailable
    }

    static func keychainAdd(_ account: String, _ data: Data) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: data,
                                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    /// The data key of class `c`, made the first time. nil while the Keychain can't be read (before the first unlock).
    static func key(for c: SealedDefaults.DataClass) -> SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if let k = cache[c] { return k }
        switch keychainGet(account(c)) {
        case .found(let stored):
            if let k = unwrap(stored, c) {
                cache[c] = k
                UserDefaults.standard.removeObject(forKey: unwrapFailKey(c))
                return k
            }
            #if targetEnvironment(simulator)
            return simulatorKey(c)
            #else
            // The Keychain is readable but its key can't be opened (the Secure Enclave key that wraps it is gone: a
            // device erase that kept the Keychain item, an enclave reset). Without a key the class can never open, so
            // every value written from then on would live only in memory and be lost at the next quit. After the same
            // failure on three separate launches (never on a passing error), the old item is kept under another name
            // and a new key is made; the file it sealed is kept aside unopened (SealedDefaults.tryOpen), and the
            // person's data comes back from their encrypted backup.
            guard shouldReplaceUnopenableKey(c) else { return nil }
            _ = keychainAdd(account(c) + ".unopenable.\(Int(Date().timeIntervalSince1970))", stored)
            keychainDelete(account(c))
            UserDefaults.standard.removeObject(forKey: unwrapFailKey(c))
            return makeKey(c)
            #endif
        case .unavailable:
            return simulatorKey(c)
        case .notFound:
            return makeKey(c)
        }
    }

    /// A new data key for class `c`, stored (wrapped where possible) and read back before it is used. Called with the lock held.
    private static func makeKey(_ c: SealedDefaults.DataClass) -> SymmetricKey? {
        let fresh = SymmetricKey(size: .bits256)
        guard let stored = wrap(fresh, c), keychainAdd(account(c), stored),
              case .found(let back) = keychainGet(account(c)), let k = unwrap(back, c) else { return simulatorKey(c) }
        cache[c] = k
        return k
    }

    static func keychainDelete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }

    /// Plain counter (no personal data): launches on which class `c`'s stored key couldn't be opened.
    static func unwrapFailKey(_ c: SealedDefaults.DataClass) -> String { "hs.sealed.unwrapFailures.\(c.rawValue)" }
    static var countedThisLaunch: Set<SealedDefaults.DataClass> = []
    static let unwrapFailuresBeforeNewKey = 3

    /// Counts one failure per launch and class; true once it has failed on `unwrapFailuresBeforeNewKey` launches.
    static func shouldReplaceUnopenableKey(_ c: SealedDefaults.DataClass, defaults: UserDefaults = .standard) -> Bool {
        if !countedThisLaunch.contains(c) {
            countedThisLaunch.insert(c)
            defaults.set(defaults.integer(forKey: unwrapFailKey(c)) + 1, forKey: unwrapFailKey(c))
        }
        return defaults.integer(forKey: unwrapFailKey(c)) >= unwrapFailuresBeforeNewKey
    }

    /// Unsigned simulator builds (CI) have no Keychain: they keep a key file instead, on the simulator only. An iPhone
    /// never does this.
    private static func simulatorKey(_ c: SealedDefaults.DataClass) -> SymmetricKey? {
        #if targetEnvironment(simulator)
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let url = lib.appendingPathComponent("HolyStepsSealed/simulator-\(c.rawValue).key")
        if let d = try? Data(contentsOf: url), d.count == 32 { let k = SymmetricKey(data: d); cache[c] = k; return k }
        let k = SymmetricKey(size: .bits256)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? k.withUnsafeBytes { Data($0) }.write(to: url, options: .atomic)
        cache[c] = k
        return k
        #else
        return nil
        #endif
    }

    // Stored forms: "R1" + 32 key bytes (no Secure Enclave), or "S1" + a property list {se, eph, box} (wrapped).
    static func wrap(_ key: SymmetricKey, _ c: SealedDefaults.DataClass) -> Data? {
        let raw = key.withUnsafeBytes { Data($0) }
        #if !targetEnvironment(simulator)
        if SecureEnclave.isAvailable,
           let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil),
           let se = try? SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access) {
            let eph = P256.KeyAgreement.PrivateKey()
            if let shared = try? eph.sharedSecretFromKeyAgreement(with: se.publicKey) {
                let wk = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("holysteps-wrap-v1".utf8),
                                                        sharedInfo: Data(c.rawValue.utf8), outputByteCount: 32)
                if let box = try? AES.GCM.seal(raw, using: wk).combined,
                   let plist = try? PropertyListSerialization.data(fromPropertyList: ["se": se.dataRepresentation, "eph": eph.publicKey.rawRepresentation, "box": box],
                                                                   format: .binary, options: 0) {
                    return Data("S1".utf8) + plist
                }
            }
        }
        #endif
        return Data("R1".utf8) + raw
    }

    static func unwrap(_ stored: Data, _ c: SealedDefaults.DataClass) -> SymmetricKey? {
        let tag = String(decoding: stored.prefix(2), as: UTF8.self)
        let body = stored.dropFirst(2)
        if tag == "R1", body.count == 32 { return SymmetricKey(data: body) }
        #if !targetEnvironment(simulator)
        if tag == "S1", let d = (try? PropertyListSerialization.propertyList(from: Data(body), format: nil)) as? [String: Data],
           let seData = d["se"], let ephData = d["eph"], let box = d["box"],
           let se = try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: seData),
           let eph = try? P256.KeyAgreement.PublicKey(rawRepresentation: ephData),
           let shared = try? se.sharedSecretFromKeyAgreement(with: eph) {
            let wk = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("holysteps-wrap-v1".utf8),
                                                    sharedInfo: Data(c.rawValue.utf8), outputByteCount: 32)
            if let sb = try? AES.GCM.SealedBox(combined: box), let raw = try? AES.GCM.open(sb, using: wk) { return SymmetricKey(data: raw) }
        }
        #endif
        return nil
    }

    /// Whether this phone's data keys are wrapped by the Secure Enclave (shown in Privacy).
    static var secureEnclaveWrapped: Bool {
        if case .found(let d) = keychainGet(account(.bg)) { return d.prefix(2) == Data("S1".utf8) }
        return false
    }
}
