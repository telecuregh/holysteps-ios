import SwiftUI
import CallKit
import LocalAuthentication

enum SL {
    static let blue = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red:0.52,green:0.75,blue:1,alpha:1) : UIColor(red:0.055,green:0.29,blue:0.83,alpha:1) })
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red:0.04,green:0.11,blue:0.23,alpha:1) })
    static let page = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red:0.035,green:0.065,blue:0.12,alpha:1) : UIColor(red:0.954,green:0.969,blue:0.991,alpha:1) })
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red:0.08,green:0.13,blue:0.21,alpha:1) : .white })
    static let edge = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .darkGray : UIColor(red:0.84,green:0.89,blue:0.96,alpha:1) })
}
struct Page<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) { content() }
                .padding(16).frame(maxWidth:680).frame(maxWidth:.infinity)
        }.background(SL.page).scrollDismissesKeyboard(.interactively)
    }
}
struct Panel<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:10) { content() }.frame(maxWidth:.infinity,alignment:.leading)
            .padding(15).background(SL.paper,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(SL.edge))
    }
}
struct EmptyNote: View {
    let label:String, icon:String
    init(_ label:String,icon:String) { self.label = label; self.icon = icon }
    var body: some View { Panel { Label(label,systemImage:icon).font(.subheadline).foregroundStyle(.secondary) } }
}
enum Place: String, CaseIterable, Identifiable {
    case traffic = "Live traffic", calls = "Calls & voice", sms = "SMS & links", pay = "Before paying"
    case voice = "Voice check", email = "Email scanner", qr = "Look at this", guide = "Next steps", privacy = "Privacy"
    case broker = "Data Broker Removal", report = "App privacy report", ads = "Ad privacy", files = "Scan files", account = "Account and more"
    case settings = "Settings", setup = "Feature setup", sos = "SOS instructions", history = "Full history", alerts = "Alerts"
    case shortcuts = "Edit shortcuts", device = "Device security scan", detective = "ShieldLark Detective", screen = "Calls & texts"
    case protect = "Protection overview", links = "Link scanner", sharing = "Safe to share", notes = "App privacy notices", receipt = "Check receipt text"
    case messages = "Messages and payments", personal = "Privacy and removal", fileTools = "Files and privacy", network = "Device and network"
    var id:String { rawValue }
    var icon:String {
        switch self {
        case .calls,.screen: "phone"
        case .sms,.messages: "message"
        case .pay: "creditcard"
        case .voice: "mic"
        case .qr: "qrcode.viewfinder"
        case .email: "envelope"
        case .report,.notes: "doc.text.magnifyingglass"
        case .traffic,.network: "arrow.up.arrow.down"
        case .guide,.sos: "lifepreserver"
        case .privacy,.ads,.personal: "hand.raised"
        case .broker: "person.crop.circle.badge.minus"
        case .files,.fileTools: "folder"
        case .setup,.settings: "gearshape"
        case .history: "clock.arrow.circlepath"
        case .alerts: "bell"
        case .account: "person.crop.circle"
        case .links: "link"
        case .receipt: "doc.text"
        case .sharing: "square.and.arrow.up"
        case .detective: "magnifyingglass"
        default: "shield"
        }
    }
    static let choices:[Place] = [.calls,.sms,.pay,.email,.qr,.links,.traffic,.files,.detective,.ads,.broker,.voice]
}
struct RowLink: View {
    let target:Place, hint:String
    init(_ target:Place,_ hint:String = "") { self.target = target; self.hint = hint }
    var body: some View {
        NavigationLink(value:target) {
            Panel {
                HStack(spacing:12) {
                    Image(systemName:target.icon).font(.title3).foregroundStyle(SL.blue).frame(width:26)
                    VStack(alignment:.leading,spacing:4) {
                        Text(target.rawValue).font(.headline)
                        if !hint.isEmpty { Text(hint).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength:1)
                    Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.caption.bold())
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("row." + target.rawValue)
    }
}
enum MainTab: String, CaseIterable {
    case home = "Home", scan = "Scan", ask = "Ask AI", cases = "Cases", protect = "Protect"
    var icon:String {
        switch self {
        case .home:"house.fill"
        case .scan:"viewfinder"
        case .ask:"sparkles"
        case .cases:"bell"
        case .protect:"shield"
        }
    }
}

struct Dashboard: View {
    @Environment(\.scenePhase) var scene
    @StateObject private var meter = Meter()
    @StateObject private var book = Journal()
    @State private var tab = MainTab.home
    @State private var stack:[Place] = []
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("homeMeter") private var homeMeter = true
    @Environment(\.dynamicTypeSize) var size
    private var observing:Bool { scene == .active && ((tab == .home && stack.isEmpty && homeMeter) || stack.last == .traffic || stack.last == .device) }
    var body: some View {
        VStack(spacing:0) {
            NavigationStack(path:$stack) {
                Group {
                    switch tab {
                    case .home: Home()
                    case .scan: ScanHub()
                    case .ask: Assistant()
                    case .cases: CasesView()
                    case .protect: ProtectHub()
                    }
                }
                .toolbar(stack.isEmpty && tab == .home ? .hidden : .visible,for:.navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for:Place.self) { place in
                    destination(place)
                        .navigationTitle(place.rawValue)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.visible,for:.navigationBar)
                }
            }
            Divider()
            Group {
                if size >= .xxLarge {
                    ScrollView(.horizontal) { tabs.padding(.horizontal, 8) }
                        .fixedSize(horizontal:false, vertical:true)
                } else {
                    tabs
                }
            }.padding(.vertical,4).background(SL.paper.ignoresSafeArea(edges:.bottom))
        }
        .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        .environmentObject(book).environmentObject(meter).tint(SL.blue).foregroundStyle(SL.ink)
        .onChange(of:observing,initial:true) { _,active in meter.update(active) }
        .task(id:scene) {
            guard scene == .active else { return }
            while !Task.isCancelled {
                book.refreshCalls()
                do { try await Task.sleep(for:.seconds(60)) } catch { return }
            }
        }
        .onChange(of:meter.alerts.first) { _,value in if value != nil { book.note("Large upload observed", warning:true) } }
    }
    private var tabs: some View {
        HStack(spacing:0) {
            ForEach(MainTab.allCases,id:\.self) { item in
                Button {
                    stack = []
                    tab = item
                } label: {
                    VStack(spacing:4) {
                        Image(systemName:item.icon).font(.system(size:19,weight:.semibold))
                            .frame(maxWidth:62,minHeight:32)
                            .background(tab == item ? SL.blue.opacity(0.12) : Color.clear,in:Capsule())
                        Text(item.rawValue).font(.caption.weight(tab == item ? .semibold : .regular))
                            .lineLimit(size >= .xxLarge ? 2 : 1).minimumScaleFactor(0.8)
                    }
                     .foregroundStyle(tab == item ? SL.blue : SL.ink.opacity(0.72))
                     .frame(minWidth:size >= .xxLarge ? 100 : 44, maxWidth:.infinity,minHeight:57).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(item.rawValue).accessibilityAddTraits(tab == item ? .isSelected : [])
                 .accessibilityIdentifier("tab.\(item.rawValue)")
            }
        }
    }
    @ViewBuilder func destination(_ place:Place) -> some View {
        switch place {
        case .traffic: TrafficDetail()
        case .sms,.links,.email,.qr,.detective,.receipt,.sharing,.notes: CheckView(mode:place)
        case .pay: PaymentView()
        case .guide: GuideView()
        case .privacy: PrivacyView()
        case .history,.alerts: CasesView(warningsOnly:place == .alerts, full:true)
        case .voice: VoiceView()
        case .calls: CallerLookup()
        case .sos: EmergencyView()
        case .report: PrivacyReportView()
        case .broker: BrokerView()
        case .files: FileCheck()
        case .device: DeviceCheck()
        case .shortcuts: Shortcuts()
        default: SectionPage(place:place)
        }
    }
}
struct Home:View {
    @EnvironmentObject var book:Journal
    @EnvironmentObject var meter:Meter
    @Environment(\.dynamicTypeSize) var size
    @AppStorage("shortcuts") var picks = Shortcuts.defaults
    @AppStorage("homeMeter") var showMeter = true
    @State private var expanded = false
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                Image("VigilShield").resizable().scaledToFit().frame(width:28,height:32).accessibilityHidden(true)
                Text("ShieldLark").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.74).padding(.leading,10)
                Spacer(minLength:2)
                ForEach([Place.alerts,.account,.settings]) { item in
                    NavigationLink(value:item) {
                        Image(systemName:item.icon).font(.system(size:21,weight:.medium))
                            .frame(width:44,height:48).contentShape(Rectangle())
                            .overlay(alignment:.topTrailing) {
                                if item == .alerts && book.entries.contains(where:\.warning) {
                                    Circle().fill(.red).frame(width:8,height:8).padding(9)
                                }
                            }
                    }.foregroundStyle(SL.ink.opacity(0.76)).accessibilityLabel(item.rawValue).accessibilityIdentifier(item.rawValue)
                }
            }.padding(.leading,17).padding(.trailing,6).frame(minHeight:61).background(SL.paper)
            ScrollView {
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:5) {
                        status("SMS setup","minus.circle",.screen)
                        Spacer(minLength:0)
                        status(book.callStatus,book.callsEnabled ? "checkmark.circle" : "minus.circle",.screen)
                        Spacer(minLength:0)
                        status("Voice check","mic",.voice)
                    }.padding(.vertical,8)
                    if showMeter {
                        NavigationLink(value:Place.traffic) { TrafficCard().contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier("home.traffic")
                    } else { RowLink(.traffic,"Open the live meter") }
                    HStack {
                        Text("Quick checks").font(.headline.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        NavigationLink("Edit shortcuts",value:Place.shortcuts).font(.subheadline.weight(.semibold)).frame(minHeight:44)
                    }.padding(.top,12).padding(.bottom,5)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:size.isAccessibilitySize ? 1 : 3),spacing:9) {
                        ForEach(Shortcuts.selected(picks)) { item in
                            NavigationLink(value:item) {
                                VStack(spacing:9) {
                                    Image(systemName:item.icon).font(.title3.weight(.semibold)).foregroundStyle(SL.blue)
                                    Text(item.rawValue).font(.subheadline.weight(.semibold)).minimumScaleFactor(0.78).multilineTextAlignment(.center)
                                }.frame(maxWidth:.infinity,minHeight:78).padding(.horizontal,3).padding(.vertical,3)
                                 .background(SL.paper,in:RoundedRectangle(cornerRadius:16))
                                 .overlay(RoundedRectangle(cornerRadius:16).stroke(SL.edge))
                                 .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("quick." + item.rawValue)
                        }
                    }
                    NavigationLink(value:Place.sos) {
                        Label("SOS instructions",systemImage:"lifepreserver").font(.headline)
                            .frame(maxWidth:.infinity,minHeight:47).overlay(Capsule().stroke(SL.ink.opacity(0.58),lineWidth:1.2))
                    }.padding(.top,10).accessibilityIdentifier("Emergency SOS")
                    Button { withAnimation { expanded.toggle() } } label:{
                        HStack { Text("Protection overview"); Image(systemName:expanded ? "chevron.up":"chevron.down").font(.caption.bold()) }
                            .font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:56)
                    }.padding(.vertical,5)
                    if expanded {
                        VStack(spacing:11) {
                            RowLink(.screen,book.callsEnabled ? "Caller labels loaded" : "Review calls and SMS settings")
                            RowLink(.device,"Check connection and device access")
                            RowLink(.history,"\(book.entries.count) recent events")
                            RowLink(.privacy,"Local processing and permissions")
                        }.padding(.bottom,18)
                    }
                }.padding(.horizontal,16).frame(maxWidth:680).frame(maxWidth:.infinity)
            }
        }.background(SL.page)
    }
    func status(_ text:String,_ icon:String,_ item:Place) -> some View {
        NavigationLink(value:item) {
            HStack(spacing:4) { Image(systemName:icon); Text(text).lineLimit(2).minimumScaleFactor(0.8) }
                .font(.subheadline.weight(.medium)).foregroundStyle(item == .voice ? SL.blue : SL.ink)
                .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct Shortcuts:View {
    static let defaults = "Calls & voice|SMS & links|Before paying"
    @AppStorage("shortcuts") var picks = defaults
    static func selected(_ value:String)->[Place] {
        let items = value.components(separatedBy:"|").compactMap(Place.init(rawValue:)).filter(Place.choices.contains)
        return items.isEmpty ? [.calls,.sms,.pay] : items
    }
    var body:some View {
        List {
            Section("Choose up to six") {
                let choices = Self.selected(picks)
                ForEach(Place.choices) { p in
                    Button {
                        var updated = choices
                        if let i = updated.firstIndex(of:p) { updated.remove(at:i) } else { updated.append(p) }
                        picks = updated.map(\.rawValue).joined(separator:"|")
                    } label:{
                        HStack { Label(p.rawValue,systemImage:p.icon); Spacer(); if choices.contains(p) { Image(systemName:"checkmark") } }
                    }.disabled(choices.contains(p) ? choices.count == 1 : choices.count >= 6)
                     .accessibilityValue(choices.contains(p) ? "Selected" : "Not selected")
                }
            }
            Button("Restore defaults") { picks = Self.defaults }
        }
    }
}
