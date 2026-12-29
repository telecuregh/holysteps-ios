import SwiftUI
import WidgetKit
import PhotosUI
import UserNotifications
import ImageIO

@MainActor
enum FaithArtSettings {
    static var key: String { "faithArt." + (ServerAccount.shared.uid ?? "local") }
    static var choice: FaithArt {
        UserDefaults.hs.data(forKey:key).flatMap { try? PropertyListDecoder().decode(FaithArt.self,from:$0) } ?? FaithArt()
    }
    static var reminders: Task<Void,Never>?
    static func publish() {
        var art = choice
        let allowed = ContentMode.isFaith && !TeenProfile.isTeen && AccountStore.shared.runningPlans.contains(.faith)
        art.until = Double(EntitlementGate.openUntil(.faith, AccountStore.shared.gateInputs))/1000
        var values = SharedState.values()
        values["w.verseAccessUntil"] = NSNumber(value: ContentMode.isFaith && AccountStore.shared.runningPlans.contains(.faith) ? art.until : 0)
        let times = allowed ? art.times : []
        art.times = []
        values["w.art"] = allowed && art.active ? (try? PropertyListEncoder().encode(art)) : nil
        SharedState.write(values,to: SharedState.defaults,key: SharedKey.key(create:true))
        reminders?.cancel()
        reminders = Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            let old = pending.map(\.identifier).filter { $0.hasPrefix("faith.art.") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard !times.isEmpty else { return }
            let cal = Calendar.current, now = Date()
            let spanish = MotivationShared.read().lang.hasPrefix("es")
            var remaining = max(0, 60 - pending.count + old.count)
            for day in 0...60 {
                guard let base = cal.date(byAdding:.day,value:day,to:now) else { continue }
                for minutes in times.sorted() {
                    guard remaining > 0, !Task.isCancelled else { return }
                    guard let fire = cal.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:base),
                          fire > now, fire.timeIntervalSince1970 < art.until else { continue }
                    let (slot,d) = MotivationPicker.slotNow(fire,calendar:cal)
                    let card = art.current(day:d,slot:slot.rawValue)
                    let content = UNMutableNotificationContent()
                    content.title = card[0]
                    content.body = art.message(card,spanish:spanish)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year,.month,.day,.hour,.minute],from:fire),repeats:false)
                    try? await center.add(UNNotificationRequest(identifier:"faith.art.\(day).\(minutes)",content:content,trigger:trigger))
                    remaining -= 1
                }
            }
        }
    }
}

struct FaithWidgetStudio: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = AccountStore.shared
    @State private var art = FaithArtSettings.choice
    @State private var index = 0
    @State private var glow = false
    @State private var demo = FaithArt(kind:"Prayer")
    @State private var plans = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photo: PhotosPickerItem?
    @State private var time = Date()
    @State private var error = ""
    private var card: [String] {
        let pool = art.pool.isEmpty ? FaithLibrary.cards : art.pool
        return pool[index % pool.count]
    }
    private var preview: some View {
        FaithLettering(kind:art.kind,message:art.message(card,spanish:MotivationShared.read().lang.hasPrefix("es")),reference:card[0])
            .background { FaithBackdrop(art:art,slot:MotivationPicker.slotNow(Date(),calendar:.current).0.rawValue) }
    }
    private var image: Image {
        let renderer = ImageRenderer(content:preview.frame(width:360,height:360))
        renderer.scale = 3
        return Image(uiImage:renderer.uiImage ?? UIImage())
    }
    var body: some View {
        NavigationStack {
            Form {
                if account.runningPlans.contains(.faith) && ContentMode.isFaith && !TeenProfile.isTeen {
                    customize
                    reflection
                    alerts
                } else {
                    T("Faith includes widget themes, photo backgrounds, prayers, reminders and shareable art.")
                    let sample = FaithLibrary.cards[0]
                    FaithLettering(kind:demo.kind,message:demo.message(sample,spanish:MotivationShared.read().lang.hasPrefix("es")),reference:sample[0])
                        .background { FaithBackdrop(art:demo,slot:0) }
                        .aspectRatio(1,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:18))
                    Picker(tr("Preview theme"),selection:$demo.style) { ForEach(FaithArt.styles,id:\.self) { T($0) } }
                    Picker(tr("Preview message"),selection:$demo.kind) { ForEach(FaithArt.kinds,id:\.self) { T($0) } }
                    Button(tr("View Faith plan")) { plans = true }
                    Button(tr("Keep free widget")) { dismiss() }
                }
            }
            .sheet(isPresented:$plans) { PlansView(choice:.widget) }
            .navigationTitle(tr("Faith widgets")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Done")) { dismiss() } }
            .alert(tr("Faith widgets"),isPresented:Binding(get:{ !error.isEmpty },set:{ _ in error = "" })) { Button("OK") {} } message: { T(error) }
            .onChange(of:art) { value in
                guard account.runningPlans.contains(.faith) else { return }
                if value.pool.isEmpty { art.topic = "All"; return }
                guard let data = try? PropertyListEncoder().encode(value) else { return }
                UserDefaults.hs.set(data,forKey:FaithArtSettings.key)
                FaithArtSettings.publish()
                WidgetCenter.shared.reloadTimelines(ofKind:"HolyStepsVerse")
            }
        }
    }
    @ViewBuilder private var customize: some View {
        Section {
            preview.aspectRatio(1,contentMode:.fit)
                .overlay {
                    if art.style == "Glow", art.photo == nil, !reduceMotion {
                        LinearGradient(colors:[.yellow.opacity(glow ? 0.15 : 0.01),.clear],startPoint:.top,endPoint:.bottom)
                            .onAppear { glow = true }
                            .onDisappear { glow = false }
                            .animation(.easeInOut(duration:3).repeatForever(autoreverses:true),value:glow)
                    }
                }.clipShape(RoundedRectangle(cornerRadius:18))
            HStack {
                Button(tr("Next")) { index += 1 }
                Spacer()
                Button {
                    let ref = card[0]
                    if !art.saved.insert(ref).inserted { art.saved.remove(ref) }
                } label: { Image(systemName:art.saved.contains(card[0]) ? "heart.fill" : "heart") }
                .accessibilityLabel(tr("Favorite"))
                .accessibilityAddTraits(art.saved.contains(card[0]) ? .isSelected : [])
                Spacer()
                ShareLink(item:image,preview:SharePreview(card[0],image:image)) { Label(tr("Share art"),systemImage:"square.and.arrow.up") }
            }.buttonStyle(.borderless)
            Picker(tr("Topic"),selection:$art.topic) {
                ForEach(FaithArt.topics.filter { $0 != "Favorites" || !art.saved.isEmpty },id:\.self) { T($0) }
            }.onChange(of:art.topic) { _ in index = 0 }
            Picker(tr("Show"),selection:$art.kind) { ForEach(FaithArt.kinds,id:\.self) { T($0) } }
            if art.photo == nil {
                Picker(tr("Theme"),selection:$art.style) { ForEach(FaithArt.styles,id:\.self) { T($0) } }
            } else { Button(tr("Remove photo")) { art.photo = nil; photo = nil } }
            PhotosPicker(selection:$photo,matching:.images) {
                T("Choose photo")
            }.onChange(of:photo) { item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type:Data.self),
                          let source = CGImageSourceCreateWithData(data as CFData,nil),
                          let thumb = CGImageSourceCreateThumbnailAtIndex(source,0,[
                            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:960,
                            kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)
                    else { error = "Choose a different photo."; return }
                    art.photo = UIImage(cgImage:thumb).jpegData(compressionQuality:0.76)
                }
            }
            Toggle(tr("Use on verse widget"),isOn:$art.active)
            Toggle(tr("Refresh three times a day"),isOn:$art.often)
        } footer: { T("Add the HolySteps verse widget to your Home Screen. It rotates through your topic. Any photo you choose will be visible there.") }
    }
    private var reflection: some View {
        Section(card[0]) {
            Text(card[MotivationShared.read().lang.hasPrefix("es") ? 2 : 1]).italic()
            ForEach(4...7,id:\.self) { i in
                VStack(alignment:.leading) {
                    T(["Meaning","Today","Prayer","Affirmation"][i-4]).font(.caption.bold())
                    Text(card[i])
                }
            }
        }
    }
    private var alerts: some View {
        Section(tr("Daily reminders")) {
            ForEach(art.times.sorted(),id:\.self) { minute in
                Button(tr("Remove") + String(format:" %02d:%02d",minute/60,minute%60)) { art.times.remove(minute) }
            }
            DatePicker(tr("Time"),selection:$time,displayedComponents:.hourAndMinute)
            Button(tr("Add reminder")) {
                Task {
                    guard (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) == true
                    else { error = "Enable notifications in Settings."; return }
                    let cal = Calendar.current
                    art.times.insert(cal.component(.hour,from:time)*60 + cal.component(.minute,from:time))
                }
            }
        }
    }
}
