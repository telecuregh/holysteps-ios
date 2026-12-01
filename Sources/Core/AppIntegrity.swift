import Foundation
import MachO
#if canImport(UIKit)
import UIKit
#endif

/// Is this a real, unmodified HolySteps running on a normal phone? Android's AppIntegrity.kt checks a re-signed,
/// repackaged APK via its signing certificate; iOS enforces code signing itself (the OS refuses to launch a binary
/// whose signature doesn't match a trusted identity), so the equivalent risk here is a jailbroken device, where that
/// enforcement — and the sandbox generally — can be bypassed, or a debugger/hooking tool (Frida, Cycript,
/// SSLKillSwitch and the like) attached to a legitimate install to patch around paywall checks at runtime.
///
/// This is one layer, same as Android's: what really protects paid features is the server (plans live on the
/// account in Firestore; the server, not the phone, decides what a plan unlocks). This only feeds the fraud/session
/// log (SecurityLog.swift) so the server can see which opens come from a compromised device, matching what Android
/// already reports.
enum AppIntegrity {
    /// True once a check found this device/process compromised. Computed once per launch; cheap to read anywhere.
    private(set) static var tampered: Bool = false
    private(set) static var reason: String = ""

    /// Call once at launch (debug builds are never flagged, matching Android's BuildConfig.DEBUG skip).
    static func check() {
        #if DEBUG || targetEnvironment(simulator)
        // Debug builds are never flagged (Android's parallel), and "jailbroken" isn't a meaningful concept on
        // the Simulator — it runs as an ordinary unsandboxed macOS process, so the sandbox-escape probe below
        // would misfire there every time, not just on an actually-compromised device.
        return
        #else
        if let why = jailbreakProblem() ?? debugProblem() ?? hookProblem() {
            tampered = true
            reason = why
        }
        #endif
    }

    // MARK: - Jailbreak

    private static let JAILBREAK_PATHS = [
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app", "/Applications/Installer.app",
        "/Library/MobileSubstrate/MobileSubstrate.dylib", "/Library/MobileSubstrate/DynamicLibraries",
        "/bin/bash", "/usr/sbin/sshd", "/etc/apt", "/private/var/lib/apt", "/private/var/lib/cydia",
        "/var/cache/apt", "/var/log/syslog", "/var/tmp/cydia.log", "/bin/sh", "/usr/libexec/sftp-server",
        "/usr/bin/ssh", "/Library/LaunchDaemons/com.ikey.bbot.plist", "/usr/share/jailbreak/injectme.plist",
    ]

    private static func jailbreakProblem() -> String? {
        let fm = FileManager.default
        if JAILBREAK_PATHS.contains(where: { fm.fileExists(atPath: $0) }) { return "jailbreak-path" }

        // A jailbroken sandbox lets the app write outside its own container.
        let outside = "/private/jailbreak-check-\(UUID().uuidString).txt"
        if fm.createFile(atPath: outside, contents: Data("1".utf8)) {
            try? fm.removeItem(atPath: outside)
            return "jailbreak-write"
        }

        // cydia:// is only registered on a jailbroken device. Requires "cydia" in Info.plist's
        // LSApplicationQueriesSchemes, or canOpenURL always answers false regardless of registration.
        #if canImport(UIKit)
        if let url = URL(string: "cydia://package/com.example.package"),
           Thread.isMainThread, UIApplication.shared.canOpenURL(url) {
            return "jailbreak-url-scheme"
        }
        #endif

        // Deliberately not using a fork() probe here: forking from inside a process that already has
        // Foundation/UIKit's background threads and GCD queues running is undefined behavior on iOS and a known
        // source of crashes/hangs completely independent of jailbreak status — not an acceptable trade for one more
        // detection signal when the checks above already cover the common case.
        return nil
    }

    // MARK: - Debugger

    /// Apple's documented approach (sysctl KERN_PROC): a debugger attached to this process sets P_TRACED.
    private static func debugProblem() -> String? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
        guard result == 0 else { return nil }
        return (info.kp_proc.p_flag & P_TRACED) != 0 ? "debugger" : nil
    }

    // MARK: - Hooking / code injection

    /// Mirrors Android's /proc/self/maps scan for Frida/Xposed-style markers: a hooking framework injected into this
    /// process shows up as a loaded dynamic library or an injection environment variable.
    private static let HOOK_MARKERS = ["frida", "cycript", "substrate", "substitute", "sslkillswitch", "fridagadget"]

    private static func hookProblem() -> String? {
        if ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"] != nil { return "dyld-injection" }
        let count = _dyld_image_count()
        for i in 0..<count {
            guard let namePtr = _dyld_get_image_name(i) else { continue }
            let name = String(cString: namePtr).lowercased()
            if HOOK_MARKERS.contains(where: { name.contains($0) }) { return "hook" }
        }
        return nil
    }
}
