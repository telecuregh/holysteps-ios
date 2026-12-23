import Foundation
import SwiftUI

@MainActor
enum DailyActivity {
    private static var busy = false
    static func foreground() async {
        #if !DEBUG && !targetEnvironment(simulator)
        let usage = UsageCounts.shared
        guard !busy, usage.enabled, usage.ageKnown(), !UsageCounts.excluded else { return }
        let d = UserDefaults.hs
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/New_York")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: Date())
        guard d.string(forKey: "presence.sent") != day,
              let url = URL(string: AppLinks.site + "/holysteps/api/v2/integrity/presence") else { return }
        busy = true
        defer { busy = false }
        let prior = d.string(forKey: "presence.day") == day ? d.string(forKey: "presence.receipt") : nil
        let receipt = prior ?? UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        d.set(receipt, forKey: "presence.receipt")
        d.set(day, forKey: "presence.day")
        let body: [String: Any] = ["day":day,"receipt":receipt,"app":"ios",
            "build":Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0",
            "first":d.string(forKey:"presence.sent") == nil,"warning":AppIntegrity.tampered]
        var request = URLRequest(url:url,timeoutInterval:12)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject:body)
        if let pass = await Integrity.shared.current() { request.setValue(pass,forHTTPHeaderField:Integrity.header) }
        guard usage.enabled, !UsageCounts.excluded else { return }
        let (status, _) = await UsageCounts.perform(request)
        if status == 200 { d.set(day, forKey:"presence.sent") }
        #endif
    }
}

@MainActor
final class SharedCounts: ObservableObject {
    static let shared = SharedCounts()
    @Published private(set) var proof: String?
    private var owner: String?
    private var until = Date.distantPast
    private let allowed = Set("home profile settings search plans faith_tab bible listen devotion verses verse_memory reading_plan quiz music hymns sermon stories studies bible_map journeys audio_sanctuary community groups live widgets".components(separatedBy:" "))
    var active: Bool { proof != nil && owner == ServerAccount.shared.uid && Date() < until && LinkedUsage.shared.allowed }
    func end() { proof = nil; owner = nil }
    private func post(_ message: [String:Any], uid: String) async -> [String:Any]? {
        guard ServerAccount.shared.uid == uid, let token = await ServerAccount.shared.token(),
              ServerAccount.shared.uid == uid, let url = URL(string:AppLinks.site+"/holysteps/api/account/usage") else { return nil }
        var r = URLRequest(url:url,timeoutInterval:12)
        r.httpMethod = "POST"
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject:message)
        let (status,data) = await UsageCounts.perform(r)
        guard status == 200, let data else { return nil }
        return (try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
    }
    func change(_ on:Bool) async -> Bool {
        end()
        guard let uid = ServerAccount.shared.uid else { return false }
        if !on { return await post(["action":"forget"],uid:uid) != nil }
        guard LinkedUsage.shared.allowed, let result = await post(["action":"start","adultConfirmed":true,"share":"daily-ios-v1"],uid:uid),
              let value = result["proof"] as? String, ServerAccount.shared.uid == uid, LinkedUsage.shared.allowed else { return false }
        owner = uid
        until = Date().addingTimeInterval(43200)
        proof = value
        return true
    }
    func count(_ kind:String,_ feature:String) async {
        guard active, let proof, let owner, (kind == "open" || kind == "use"), allowed.contains(feature) else { return }
        _ = await post(["action":"count","proof":proof,"kind":kind,"feature":feature],uid:owner)
    }
}

struct SharedCountsSetting: View {
    @ObservedObject private var sharing = SharedCounts.shared
    @State private var busy = false
    @State private var status = ""
    private func change(_ on: Bool) {
        busy = true
        Task { @MainActor in
            let ok = await sharing.change(on)
            status = ok ? (on ? "Sharing for this visit." : "Shared counts deleted.") : "Could not confirm. Please retry online."
            busy = false
        }
    }
    var body: some View {
        if Account.username != nil && !TeenProfile.isTeen && !KidsMode.active {
            if LinkedUsage.shared.allowed {
                Toggle("Share account activity for this visit",isOn:Binding(get:{ sharing.active },set:{ change($0) })).disabled(busy)
                Text("Optional. I’m an adult and agree to share daily feature counts, including Bible and faith use, and approximate country under my username with the HolySteps owner for 30 days. No private entries. Sharing lasts up to 12 hours. Turning off deletes shared counts.").font(.footnote)
            }
            Button("Delete shared account counts") { change(false) }.disabled(busy)
            if !status.isEmpty { Text(status).font(.footnote) }
        }
    }
}
