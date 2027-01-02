import SwiftUI
import CallKit
import LocalAuthentication
import UniformTypeIdentifiers
import PDFKit

struct Entry: Identifiable {
    let id = UUID(), date = Date()
    let title:String
    let warning:Bool
    let advice:[Inspection.Signal]
}
@MainActor final class Journal:ObservableObject {
    @Published var entries:[Entry] = []
    @Published private(set) var callStatus = "Checking calls…"
    private var refreshing = false
    private var loadedDay: Int?
    private let callID = (Bundle.main.bundleIdentifier ?? "app.vigil.security") + ".Calls"
    var callsEnabled: Bool { callStatus == "Labels loaded" && CallerLabels.bundled?.current() == true }

    func refreshCalls() {
        guard !refreshing else { return }
        refreshing = true
        CXCallDirectoryManager.sharedInstance.getEnabledStatusForExtension(withIdentifier:callID) { [weak self] status, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil && status == .enabled else {
                    self.loadedDay = nil
                    self.callStatus = error == nil && status == .disabled ? "Calls off" : "Status unknown"
                    self.refreshing = false
                    return
                }
                guard let labels = CallerLabels.bundled else {
                    self.callStatus = "Labels unavailable"
                    self.refreshing = false
                    return
                }
                let day = Int(Date().timeIntervalSince1970 / 86400)
                if self.loadedDay == day {
                    self.refreshing = false
                    return
                }
                // A reload also clears previously installed entries on expiry.
                self.callStatus = labels.current() ? "Loading labels…" : "Labels expired"
                CXCallDirectoryManager.sharedInstance.reloadExtension(withIdentifier:self.callID) { [weak self] loadError in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.refreshing = false
                        self.loadedDay = loadError == nil ? day : nil
                        if loadError != nil { self.callStatus = "Reload failed" }
                        else { self.callStatus = labels.current() ? "Labels loaded" : "Labels expired" }
                    }
                }
            }
        }
    }
    func note(_ title:String,warning:Bool, advice:[Inspection.Signal] = []) {
        entries.insert(Entry(title:title,warning:warning,advice:advice),at:0)
        entries = Array(entries.prefix(100))
    }
    func checked(_ name:String,_ report:Inspection) {
        note(name + " · " + report.heading,warning:!report.signals.isEmpty,advice:report.signals)
    }
}
struct CasesView:View {
    @EnvironmentObject var book:Journal
    @State var warningsOnly = false
    var full = false
    @State var confirm = false
    var body:some View {
        let recent = book.entries.filter { full || Date().timeIntervalSince($0.date) <= 86400 }
        let filtered = recent.filter { !warningsOnly || $0.warning }
        Page {
            Panel {
                HStack {
                    Text(full ? "This session" : "Last 24 hours").font(.headline)
                    Spacer()
                    if !full { NavigationLink(value:Place.history) { Image(systemName:"clock.arrow.circlepath").font(.title3).frame(width:44,height:44) }.accessibilityLabel("Full history") }
                }
                Text("Events · \(recent.count)     Warnings · \(recent.filter(\.warning).count)").font(.subheadline.weight(.medium))
                Text("This session only. Checks stay in memory until cleared or the app closes.").font(.footnote).foregroundStyle(.secondary)
            }
            Picker("Filter",selection:$warningsOnly) { Text("All events").tag(false); Text("Warnings").tag(true) }.pickerStyle(.segmented)
            if filtered.isEmpty { EmptyNote(warningsOnly ? "No warnings this session" : "No events this session",icon:"bell") }
            ForEach(filtered) { entry in
                Panel {
                    DisclosureGroup {
                        ForEach(entry.advice,id:\.title) { signal in
                            Text(signal.title).font(.subheadline.bold()).padding(.top,4)
                            Text(signal.advice).font(.subheadline)
                        }
                        if entry.advice.isEmpty { Text("Only the event label and time were recorded.").font(.footnote).foregroundStyle(.secondary) }
                        Button("Remove event",role:.destructive) { book.entries.removeAll { $0.id == entry.id } }.padding(.top,6)
                    } label:{
                        VStack(alignment:.leading,spacing:4) {
                            Label(entry.title,systemImage:entry.warning ? "exclamationmark.triangle" : "checkmark.circle").font(.subheadline.bold())
                            Text(entry.date,style:.time).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            RowLink(.detective,"Review a message or a screenshot")
            RowLink(.guide,"Recovery after a scam")
            if !book.entries.isEmpty { Button("Clear history",role:.destructive) { confirm = true }.frame(maxWidth:.infinity,minHeight:44) }
        }.navigationTitle(full ? "Full history" : "Cases")
         .confirmationDialog("Clear all events on this iPhone?",isPresented:$confirm) { Button("Clear history",role:.destructive) { book.entries = [] } }
    }
}
struct ScanHub:View {
    var body:some View {
        Page {
            NavigationLink(value:Place.device) {
                VStack(alignment:.leading,spacing:12) {
                    Label("Device security scan",systemImage:"viewfinder").font(.title3.bold())
                    Text("Review device access, connection and call identification.").font(.subheadline)
                    Text("Start device scan").font(.subheadline.bold()).padding(.horizontal,16).padding(.vertical,11).foregroundStyle(.black).background(.white,in:Capsule())
                }.frame(maxWidth:.infinity,alignment:.leading).padding(18).foregroundStyle(.white)
                    .background(LinearGradient(colors:[Color(red:0.10,green:0.24,blue:0.48),Color(red:0.04,green:0.10,blue:0.20)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
            }.buttonStyle(.plain)
            RowLink(.detective,"Check a request, screenshot or payment")
            RowLink(.personal,"Data brokers, app notices and traffic")
            RowLink(.messages,"Links, messages, QR codes and receipts")
            RowLink(.fileTools,"Documents and personal information")
            RowLink(.network,"Call reports and network activity")
        }.navigationTitle("Scan")
    }
}
struct ProtectHub:View {
    var body:some View {
        Page {
            RowLink(.screen,"Automatic screening")
            RowLink(.pay,"Review a request and verify a callback")
            RowLink(.calls,"Caller lookup and voice check")
            RowLink(.personal,"App privacy, ads and data brokers")
            RowLink(.traffic,"Incoming and outgoing data")
            RowLink(.sos,"Get help and respond to an incident")
            RowLink(.setup,"Manage protection settings")
        }.navigationTitle("Protect")
    }
}
struct SectionPage:View {
    let place:Place
    @AppStorage("appearance") var appearance = 0
    @AppStorage("homeMeter") var meter = true
    @EnvironmentObject var book:Journal
    @State var error = ""
    var body:some View {
        Page {
            switch place {
            case .messages:
                RowLink(.sms); RowLink(.email); RowLink(.links); RowLink(.qr,"Check a photo or a QR code"); RowLink(.receipt,"Review text for payment warning signs"); RowLink(.pay)
            case .personal:
                RowLink(.broker); RowLink(.traffic); RowLink(.ads); RowLink(.notes); RowLink(.report); RowLink(.privacy)
            case .fileTools:
                RowLink(.sharing); RowLink(.files,"Check text in a PDF or plain text document"); RowLink(.qr); RowLink(.report)
            case .network:
                RowLink(.traffic); RowLink(.device); RowLink(.calls); RowLink(.report)
            case .account:
                Panel {
                    Label("On this iPhone",systemImage:"iphone").font(.headline)
                    Text("No sign-in required.").font(.subheadline)
                    Text("ShieldLark \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))").font(.footnote).foregroundStyle(.secondary)
                }
                RowLink(.settings); RowLink(.history); RowLink(.privacy); RowLink(.guide)
            case .settings:
                RowLink(.setup,"Calls, SMS, microphone and traffic")
                RowLink(.shortcuts)
                Panel {
                    Text("Appearance").font(.headline)
                    Picker("Appearance",selection:$appearance) { Text("System").tag(0);Text("Light").tag(1);Text("Dark").tag(2) }.pickerStyle(.segmented)
                }
                RowLink(.privacy); RowLink(.history); RowLink(.account)
            case .setup:
                RowLink(.screen); RowLink(.voice,"Starts only when you tap Start"); RowLink(.ads)
                Panel {
                    Toggle("Live traffic on Home",isOn:$meter)
                    Text("Uses interface totals while Home is visible.").font(.footnote).foregroundStyle(.secondary)
                }
                Panel {
                    Label("Email",systemImage:"envelope").font(.headline)
                    Text("Check email text or a screenshot in Scan. This build has no inbox connection.").font(.subheadline)
                }
                AppSettings()
            case .ads:
                Panel {
                    Text("Limit tracking").font(.headline)
                    Text("In iPhone Settings → Privacy & Security → Tracking, turn off Allow Apps to Request to Track. Review previously allowed apps.")
                    Text("In Apple Advertising, turn off Personalized Ads. App account choices are separate.").font(.subheadline)
                }
                RowLink(.notes,"Check policy text for sale and advertising terms");RowLink(.report)
                Panel { Link("Google My Ad Center",destination:URL(string:"https://myadcenter.google.com/")!) }
            case .screen:
                Panel {
                    Label("Screen incoming calls",systemImage:"phone").font(.headline)
                    Text(book.callStatus).font(.subheadline.weight(.semibold))
                    if let labels = CallerLabels.bundled {
                        Text("FCC label list · " + labels.stamp + " UTC").font(.footnote)
                        if !labels.current() { Text("Update the app for current labels. Previously loaded labels may remain if a reload fails.").font(.footnote) }
                    }
                    Button("Refresh status") { book.refreshCalls() }
                    Text("In Settings → Apps → Phone → Call Blocking & Identification, enable ShieldLark. It labels numbers with repeated FCC complaints. It never rejects calls.").font(.subheadline)
                    Button("Open identification settings") {
                        CXCallDirectoryManager.sharedInstance.openSettings { e in
                            DispatchQueue.main.async { error = e == nil ? "" : "Open Phone settings manually on this iPhone." }
                        }
                    }
                    if !error.isEmpty { Text(error).font(.footnote) }
                }
                Panel {
                    Label("Screen SMS on arrival",systemImage:"message").font(.headline)
                    Text("In Settings → Apps → Messages, open the unknown sender or text filtering options and choose ShieldLark. Check your Junk folder for mistakes.").font(.subheadline)
                    Text("Applies to eligible SMS and MMS from unknown senders. Only Messages shows which filter is enabled.").font(.footnote).foregroundStyle(.secondary)
                }
                RowLink(.sms);RowLink(.calls)
            default: RowLink(.privacy)
            }
        }
    }
}
struct AppSettings:View {
    @Environment(\.openURL) var open
    var body:some View { Button("Open ShieldLark settings") { if let url = URL(string:UIApplication.openSettingsURLString) { open(url) } }.frame(minHeight:44) }
}
struct DeviceCheck:View {
    @EnvironmentObject var meter:Meter
    @EnvironmentObject var book:Journal
    @State var access:Bool?
    var body:some View {
        Page {
            Panel {
                Text("Device authentication").font(.headline)
                Text(access == nil ? "Checking…" : access == true ? "Device owner authentication available" : "Authentication unavailable. Review your passcode settings.")
                Divider()
                Text("Connection").font(.headline)
                Text(meter.network)
                Divider()
                Text("Caller identification").font(.headline)
                Text(book.callStatus)
            }
            Text("iOS does not give this scan access to other apps’ files or all their permissions.").font(.footnote).foregroundStyle(.secondary)
            RowLink(.screen); RowLink(.traffic); RowLink(.report)
            Button("Check again") { scan() }.buttonStyle(.borderedProminent)
        }.onAppear { scan() }
    }
    func scan() {
        book.refreshCalls()
        access = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication,error:nil)
        book.note(access == true ? "Device authentication available" : "Check device authentication",warning:access == false)
    }
}
struct Assistant:View {
    @State var topic = 0
    @State var prompt = ""
    @State var chats:[String] = []
    @EnvironmentObject var book:Journal
    @FocusState var typing:Bool
    var body:some View {
        VStack(spacing:0) {
            Picker("Mode",selection:$topic) { Text("Ask").tag(0); Text("Investigate").tag(1); Text("Recover").tag(2) }.pickerStyle(.segmented).padding()
            if topic == 0 {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment:.leading,spacing:14) {
                            if chats.isEmpty {
                                Label("How can I help?",systemImage:"sparkles").font(.title2.bold())
                                Text("Local security assistant · Leave out passwords and codes.").font(.subheadline).foregroundStyle(.secondary)
                                ForEach(["How do I check a caller?", "Why did traffic spike?", "I clicked a suspicious link"],id:\.self) { question in
                                    Button { prompt = question; ask() } label:{ Panel { Text(question).font(.subheadline.weight(.medium)) } }.buttonStyle(.plain).accessibilityIdentifier(question)
                                }
                            }
                            ForEach(chats.indices,id:\.self) { i in
                                HStack {
                                    if i % 2 == 0 { Spacer(minLength:28) }
                                    Text(chats[i]).padding(13).background(i % 2 == 0 ? SL.blue.opacity(0.12) : SL.paper,in:RoundedRectangle(cornerRadius:16)).textSelection(.enabled).id(i)
                                    if i % 2 == 1 { Spacer(minLength:20) }
                                }
                            }
                        }.padding(.horizontal,16).padding(.vertical,5)
                    }.scrollDismissesKeyboard(.interactively).onChange(of:chats.count) { _,count in if count > 0 { reader.scrollTo(count-1,anchor:.bottom) } }
                }
                HStack(alignment:.bottom) {
                    TextField("Ask ShieldLark",text:$prompt,axis:.vertical).lineLimit(1...5).focused($typing).padding(12).background(SL.paper,in:RoundedRectangle(cornerRadius:20))
                    Button(action:ask) { Image(systemName:"arrow.up.circle.fill").font(.system(size:36)).frame(width:44,height:44) }
                        .disabled(prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || prompt.count > 12000).accessibilityLabel("Send")
                }.padding(12)
                if prompt.count > 12000 { Text("Shorten your question to 12,000 characters.").font(.caption) }
            } else if topic == 1 { Page { RowLink(.detective);RowLink(.calls);RowLink(.pay);RowLink(.files);RowLink(.voice) } }
            else { Page { RowLink(.guide);RowLink(.sos);RowLink(.history) } }
        }.background(SL.page).navigationTitle("Ask AI").toolbar {
            if !chats.isEmpty { Button("Clear") { chats = []; prompt = "" } }
        }
    }
    func ask() {
        let question = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !question.isEmpty,question.count <= 12000 else { return }
        typing = false
        let report = Inspection(question)
        let answer = Advisor.answer(question,report:report)
        chats += [question,answer]
        let recovery = Advisor.recovery(question)
        if !recovery.isEmpty {
            book.note("Ask AI · Recovery guidance", warning:true, advice:recovery)
        } else if !report.signals.isEmpty { book.checked("Ask AI",report) }
        prompt = ""
    }
}
struct PaymentView:View {
    @Environment(\.scenePhase) private var phase
    private enum Field { case original, proposed }
    @FocusState private var editing: Field?
    private func clear() {
        editing = nil
        old = ""; new = ""; invalidOld = false; invalidNew = false
        confirmed = false; saved = false
    }
    @State private var old = ""
    @State private var new = ""
    @State private var confirmed = false
    @State private var saved = false
    @State private var invalidOld = false
    @State private var invalidNew = false
    private var canRecord: Bool {
        !invalidOld && !invalidNew && ((old.isEmpty && new.isEmpty) || (PaymentDigits.valid(old) && PaymentDigits.valid(new)))
    }
    private func digits(_ value: Binding<String>, invalid: Binding<Bool>) -> Binding<String> {
        Binding(get: { value.wrappedValue }, set: { input in
            // Reject the whole paste. Never store or silently shorten a full account number.
            let rejected = input.utf8.count > 4 || !input.utf8.allSatisfy { (48...57).contains($0) }
            value.wrappedValue = rejected ? "" : input
            invalid.wrappedValue = rejected
            confirmed = false
            saved = false
        })
    }
    @EnvironmentObject var book:Journal
    var body:some View {
        Page {
            Panel {
                Label("Compare payment details",systemImage:"creditcard").font(.headline)
                Text("Use only the final four digits. A match doesn’t verify the full account.").font(.subheadline)
                SecureField("Saved account · last 4",text:digits($old, invalid:$invalidOld)).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    .focused($editing, equals: .original).accessibilityIdentifier("payment.original")
                if invalidOld || (!old.isEmpty && !PaymentDigits.valid(old)) {
                    Text("Enter exactly four digits for the saved account.").font(.footnote)
                }
                SecureField("New request · last 4",text:digits($new, invalid:$invalidNew)).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    .focused($editing, equals: .proposed).accessibilityIdentifier("payment.proposed")
                if invalidNew || (!new.isEmpty && !PaymentDigits.valid(new)) {
                    Text("Enter exactly four digits for the new request.").font(.footnote)
                }
                if PaymentDigits.valid(old) && PaymentDigits.valid(new) {
                    Text(old == new ? "Last four match. Confirm by phone." : "Account details changed. Pause payment.").font(.headline)
                }
            }
            Panel {
                Text("Call a number you already trust. Verify the payee, amount and full destination.").font(.subheadline)
                Toggle("I verified by callback",isOn:$confirmed).disabled(!canRecord).accessibilityIdentifier("payment.confirm")
                if !old.isEmpty || !new.isEmpty || invalidOld || invalidNew {
                    Button("Clear both fields", action:clear)
                }
                Button(saved ? "Recorded in Cases" : "Record callback") {
                    book.note("Payment callback confirmed by you",warning:false)
                    saved = true
                }.disabled(!canRecord || !confirmed || saved).accessibilityIdentifier("payment.record")
            }
            RowLink(.receipt);RowLink(.detective)
        }
        .toolbar { ToolbarItemGroup(placement:.keyboard) { Spacer(); Button("Done") { editing = nil } } }
        .onChange(of:phase) { _, state in
            // A stale callback confirmation must not carry over from an interrupted comparison.
            if state == .background { clear() }
        }
    }
}
struct EmergencyView:View {
    var body:some View {
        Page {
            Panel {
                Label("Immediate danger?",systemImage:"lifepreserver").font(.headline)
                Text("Use your iPhone’s Emergency SOS or dial your local emergency number. This screen hasn’t called or notified anyone.")
                Link("How to use iPhone Emergency SOS",destination:URL(string:"https://support.apple.com/en-us/104992")!)
            }
            RowLink(.guide,"Sent money, shared a code or allowed remote access")
            RowLink(.calls,"Check a suspicious number")
        }
    }
}
struct CallerLookup:View {
    @State var phone = ""
    @FocusState var focus:Bool
    @EnvironmentObject var book:Journal
    static let index = Bundle.main.url(forResource:"fcc-voice",withExtension:"bin").flatMap { try? Data(contentsOf:$0,options:.mappedIfSafe) }.flatMap { ComplaintIndex($0) }
    var body:some View {
        Page {
            Panel {
                Text("Who is calling?").font(.headline)
                TextField("US phone number",text:$phone).keyboardType(.phonePad).focused($focus).textFieldStyle(.roundedBorder)
                if !phone.isEmpty {
                    let result = ComplaintIndex.summary(phone,index:Self.index)
                    Text(result.0).font(.headline)
                    Text(result.1).font(.subheadline)
                    Button("Clear") { phone = ""; focus = false }
                } else { Text("Checks public FCC complaint records on this iPhone.").font(.footnote).foregroundStyle(.secondary) }
            }
            RowLink(.voice,"Check a spoken request");RowLink(.screen);RowLink(.detective)
        }.toolbar { ToolbarItemGroup(placement:.keyboard) { Spacer(); Button("Done") { focus = false } } }
    }
}
