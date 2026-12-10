import SwiftUI

/// Tells people when a newer HolySteps is on the App Store. Apple has no built-in way for an app to do this, so:
/// - the newest version comes from Apple's public lookup for this app, and is offered once it has been out a day
///   (the listing can change before the download is everywhere); "Later" is remembered for that version;
/// - the oldest version still allowed comes from holysteps.org; below it the app asks to update before going on.
/// TestFlight and development builds are left alone: TestFlight updates those itself.
@MainActor final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()
    @Published var required = false
    @Published var offered: String?
    private(set) var notes = ""
    private(set) var storeURL: URL?
    private var lastRun = Date.distantPast
    private let dismissedKey = "updateDismissedVersion"

    private var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    private var fromAppStore: Bool {
        #if DEBUG
        return false
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent != "sandboxReceipt"
        #endif
    }

    /// Whether the "A new version is ready" question shows. Never over a child's space (Kids mode): its Update button
    /// leads to the App Store, out of the space the parent PIN keeps a child in (iOS QA2-KIDS-6). It waits until the PIN
    /// closes it. A version too old to work still shows its own screen.
    nonisolated static func asksToUpdate(offered: String?, required: Bool, kidsOpen: Bool) -> Bool {
        offered != nil && !required && !kidsOpen
    }

    /// True when version a is older than b ("1.4.9" is older than "1.4.10").
    static func older(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r }
        }
        return false
    }

    func run() async {
        guard fromAppStore, Date().timeIntervalSince(lastRun) > 6 * 3600, let id = Bundle.main.bundleIdentifier else { return }
        lastRun = Date()
        guard let lookup = URL(string: "https://itunes.apple.com/lookup?bundleId=\(id)&country=us"),
              let (data, _) = try? await URLSession.shared.data(from: lookup),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let app = (j["results"] as? [[String: Any]])?.first,
              let latest = app["version"] as? String,
              let link = (app["trackViewUrl"] as? String).flatMap(URL.init(string:)), link.host?.hasSuffix("apple.com") == true
        else { return }   // not on the App Store yet, or offline: nothing to offer
        storeURL = link
        notes = String((app["releaseNotes"] as? String ?? "").prefix(300))
        guard Self.older(current, than: latest) else { required = false; offered = nil; return }

        var min = ""
        if let url = URL(string: "https://holysteps.org/holysteps/api/app-version"),
           let (d, _) = try? await URLSession.shared.data(from: url),
           let v = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            min = (v["ios"] as? [String: Any])?["min"] as? String ?? ""
        }
        if !min.isEmpty, Self.older(current, than: min) { required = true; return }

        let released = (app["currentVersionReleaseDate"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? .distantPast
        if Date().timeIntervalSince(released) > 86400, UserDefaults.standard.string(forKey: dismissedKey) != latest { offered = latest }
    }

    func later() {
        if let v = offered { UserDefaults.standard.set(v, forKey: dismissedKey) }
        offered = nil
    }

    func openStore() { if let storeURL { UIApplication.shared.open(storeURL) } }
}

/// Shown over everything when this version is too old to keep working. It can't be closed; it leads to the App Store.
struct UpdateRequiredView: View {
    @ObservedObject private var updates = UpdateCheck.shared
    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 16) {
                Image(systemName: "arrow.down.circle.fill").font(.scaled(54)).foregroundStyle(HS.gold)
                T("Please update HolySteps").font(.hs(22, .semibold)).foregroundStyle(HS.text)
                T("This version is too old to keep working. The update is free and keeps everything you saved.")
                    .font(.hs(14)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                Button { updates.openStore() } label: {
                    T("Update now").font(.hs(15, .semibold)).foregroundStyle(HS.onGold)
                        .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                }
                .buttonStyle(.plain)
            }
            .padding(28)
        }
    }
}
