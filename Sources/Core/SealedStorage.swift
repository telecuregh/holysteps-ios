import SwiftUI

/// What `@SealedStorage` can keep: the same value types `@AppStorage` keeps.
protocol SealedPlistValue {
    static func fromPlist(_ o: Any) -> Self?
    var plistValue: Any { get }
}
extension Bool: SealedPlistValue {
    static func fromPlist(_ o: Any) -> Bool? { (o as? NSNumber)?.boolValue }
    var plistValue: Any { self }
}
extension Int: SealedPlistValue {
    static func fromPlist(_ o: Any) -> Int? { (o as? NSNumber)?.intValue }
    var plistValue: Any { self }
}
extension Double: SealedPlistValue {
    static func fromPlist(_ o: Any) -> Double? { (o as? NSNumber)?.doubleValue }
    var plistValue: Any { self }
}
extension String: SealedPlistValue {
    static func fromPlist(_ o: Any) -> String? { o as? String }
    var plistValue: Any { self }
}
extension Data: SealedPlistValue {
    static func fromPlist(_ o: Any) -> Data? { o as? Data }
    var plistValue: Any { self }
}

/// One observable per key, shared by every view that shows it (like `@AppStorage`): a change anywhere in the app
/// (`UserDefaults.hs.set`) redraws them.
final class SealedKeyBox: ObservableObject {
    private static let lock = NSLock()
    private static var boxes: [String: SealedKeyBox] = [:]

    static func box(_ key: String) -> SealedKeyBox {
        lock.lock(); defer { lock.unlock() }
        if let b = boxes[key] { return b }
        let b = SealedKeyBox()
        boxes[key] = b
        return b
    }

    /// Called by SealedDefaults after every write. Views redraw on the main thread, after the current update.
    static func changed(_ key: String) {
        lock.lock(); let b = boxes[key]; lock.unlock()
        guard let b else { return }
        DispatchQueue.main.async { b.objectWillChange.send() }
    }
}

/// `@AppStorage`, kept in HolySteps' sealed store (`UserDefaults.hs`, SealedDefaults) instead of the plain plist.
/// Same spellings: `@SealedStorage("key") var x = false`, `@SealedStorage("key") var y: Bool?`, and `$x` as a Binding.
@propertyWrapper
struct SealedStorage<Value>: DynamicProperty {
    @ObservedObject private var box: SealedKeyBox
    private let key: String
    private let defaultValue: Value
    private let read: (Any?) -> Value?
    private let write: (Value) -> Any?

    var wrappedValue: Value {
        get { read(UserDefaults.hs.object(forKey: key)) ?? defaultValue }
        nonmutating set {
            if let o = write(newValue) { UserDefaults.hs.set(o, forKey: key) } else { UserDefaults.hs.removeObject(forKey: key) }
        }
    }

    var projectedValue: Binding<Value> {
        let key = key, read = read, write = write, def = defaultValue
        return Binding(get: { read(UserDefaults.hs.object(forKey: key)) ?? def },
                       set: { v in if let o = write(v) { UserDefaults.hs.set(o, forKey: key) } else { UserDefaults.hs.removeObject(forKey: key) } })
    }

    init(wrappedValue: Value, _ key: String) where Value: SealedPlistValue {
        _box = ObservedObject(wrappedValue: SealedKeyBox.box(key))
        self.key = key
        defaultValue = wrappedValue
        read = { $0.flatMap { Value.fromPlist($0) } }
        write = { $0.plistValue }
    }

    init<W: SealedPlistValue>(_ key: String) where Value == W? {
        _box = ObservedObject(wrappedValue: SealedKeyBox.box(key))
        self.key = key
        defaultValue = nil
        read = { o in o.flatMap { W.fromPlist($0) }.map { Optional($0) } }
        write = { v in v?.plistValue }
    }

    init<R: RawRepresentable>(wrappedValue: Value, _ key: String) where Value == R, R.RawValue: SealedPlistValue {
        _box = ObservedObject(wrappedValue: SealedKeyBox.box(key))
        self.key = key
        defaultValue = wrappedValue
        read = { o in o.flatMap { R.RawValue.fromPlist($0) }.flatMap { R(rawValue: $0) } }
        write = { $0.rawValue.plistValue }
    }
}
