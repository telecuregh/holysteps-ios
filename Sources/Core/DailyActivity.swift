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
    static let notice = "May HolySteps count the features you open, including Bible reading, and approximate country? We link a random installation code to your signed-in account for 30 days to avoid double counting. Only totals appear in reports. No journal text, prayer content, cycle or pregnancy details. You can change this in Privacy."
    private let d = UserDefaults.hs
    @Published var choice = UserDefaults.hs.object(forKey:"counts.v2.yes") as? Bool
    private var eligible:Bool { AgeGate.band == .adult && !TeenProfile.isTeen && !KidsMode.active }
    private var receipt:String { UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"") }

    private var todayShown=""
    // Installation nonce only, outside profile exports and excluded from iCloud.
    private var currentID:String? {
        var path = FileManager.default.urls(for:.libraryDirectory,in:.userDomainMask)[0].appendingPathComponent("coverage-install.v2")
        do {
            if FileManager.default.fileExists(atPath:path.path) {
                let value = try String(contentsOf:path,encoding:.utf8)
                return value.count == 32 && value.allSatisfy({ $0.isHexDigit }) ? value : nil
            }
            let value=receipt
            try Data(value.utf8).write(to:path,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            var flags=URLResourceValues()
            flags.isExcludedFromBackup=true
            try path.setResourceValues(flags)
            return value
        } catch { return nil }
    }
    func end() { todayShown="" }
    func choose(_ value:Bool){
        guard eligible else {return}
        LinkedUsage.shared.countsTurnedOff()
        choice=value
        d.set(value,forKey:"counts.v2.yes")
        d.removeObject(forKey:"counts.v2.confirmed")
        Task {await self.send(""); if value { self.today() } }
    }
    func today(){
        guard choice==true, todayShown != AppStore.dayKey() else{return}
        todayShown=AppStore.dayKey()
        Task {await send("today_open")}
    }
    func send(_ feature:String) async {
        guard eligible,let yes=choice,yes || feature.isEmpty else{return}
        if !yes && d.string(forKey:"counts.v2.confirmed") != nil { return }
        let accepted=Set("home profile settings search plans faith_tab bible listen devotion verses verse_memory reading_plan quiz music hymns sermon stories studies bible_map journeys audio_sanctuary community groups live widgets today_open steps_sync walk_finish duels church garden readtogether tradition explain rewards".components(separatedBy:" "))
        guard feature.isEmpty || accepted.contains(feature) else{return}
        let uid=ServerAccount.shared.uid
        guard let id=currentID else{return}
        guard let url=URL(string:AppLinks.site+"/holysteps/api/account/coverage") else{return}
        var request=URLRequest(url:url,timeoutInterval:12)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        var body:[String:Any]=["device":id,"adult":true,"notice":"aggregate-v2"]
        if d.string(forKey:"counts.v2.confirmed") != AppStore.dayKey() {
            body["action"]=yes ? "yes":"no"
            request.httpBody=try? JSONSerialization.data(withJSONObject:body)
            let (code,_) = await UsageCounts.perform(request)
            guard code==200, choice==yes else{return}
            d.set(AppStore.dayKey(),forKey:"counts.v2.confirmed")
        }
        guard yes, let uid, Account.username != nil,let token=await ServerAccount.shared.token(),
              uid==ServerAccount.shared.uid,eligible,choice==true else{return}
        body["action"]="count";body["receipt"]=receipt;body["feature"]=feature
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        request.httpBody=try? JSONSerialization.data(withJSONObject:body)
        _ = await UsageCounts.perform(request)
    }
}
struct SharedCountsSetting: View {
    @ObservedObject private var sharing=SharedCounts.shared
    var body: some View {
        if AgeGate.band == .adult && !TeenProfile.isTeen && !KidsMode.active {
            Toggle("Screens and features I use",isOn:Binding(get:{sharing.choice==true},set:{sharing.choose($0)}))
            Text(SharedCounts.notice).font(.footnote)
        }
    }
}
struct CountsQuestion: View {
    @ObservedObject private var sharing=SharedCounts.shared
    var body: some View {
        if sharing.choice==nil && AgeGate.band == .adult && !TeenProfile.isTeen && !KidsMode.active {
            VStack(alignment:.leading,spacing:10){
                Text("Screens and features I use").font(.headline)
                Text(SharedCounts.notice).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("No thanks"){sharing.choose(false)}
                    Spacer()
                    Button("Yes, share counts"){sharing.choose(true)}
                }.buttonStyle(.bordered)
            }.padding().background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)).padding(.horizontal)
        }
    }
}
