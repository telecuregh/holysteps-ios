import SwiftUI
import PhotosUI
import ImageIO
import UserNotifications

struct VisionGoal: Codable, Identifiable, Equatable {
    var id = UUID()
    var year: Int
    var title = ""
    var category = "Personal"
    var inspiration = ""
    var memory = ""
    var photo: Data?
    var milestones: [String] = []
    var checked: Set<String> = []
    var finished = false
    var metric = "Manual"
    var target = 30
    var origin: UUID?
    var guide: [String]?
    var completedGuide: Set<String>?
    var suggestedActions: [String] {
        if let guide { return guide }
        let words = Set(title.lowercased().split { !$0.isLetter }.map { String($0) })
        let groups: [(String,[String])] = [
            ("save savings emergency debt finances financial budget money",["Write down your target and what you already have.", "Work out what you can set aside each payday.", "Make your first contribution and note the balance.", "Compare the balance with your target each month."]),
            ("home house mortgage condo apartment property",["List three things your new home must have.", "Compare two neighborhoods and typical prices.", "Estimate the full cost, including moving and repairs.", "Arrange a viewing and check it against your list."]),
            ("business startup shop brand launch customers sales company",["Describe who you want to help and what they need.", "Talk to three potential customers.", "Show them a small sample of your product or service.", "Use their feedback to improve your first offer."]),
            ("career job promotion interview resume salary",["Find two roles you would like to have.", "Choose one skill they both require and practice it.", "Update your résumé with a result that shows that skill.", "Apply or ask for a conversation about the role."]),
            ("trip travel holiday vacation passport flight paris japan abroad",["Choose a destination and two possible dates.", "Check travel documents and entry requirements.", "Compare transport, accommodation and daily costs.", "Confirm your dates and make a packing list."]),
            ("spanish french italian language german speak",["Choose a conversation you want to have.", "Learn five phrases for that conversation.", "Practice them out loud with a recording or a friend.", "Try the conversation without reading your notes."]),
            ("education degree exam study studying course school college certificate learn",["Choose one skill you want to demonstrate.", "Find a lesson and schedule a short practice session.", "Try a practice exercise without help.", "Check the result and revisit the hardest part."]),
            ("reading read books book",["Pick a book you want to finish.", "Choose a regular reading time and place.", "Read the first few pages and mark your place.", "Return at your chosen time and note one idea you learned."]),
            ("fitness run running race walking walk marathon gym exercise health",["Choose a comfortable activity and a realistic goal.", "Pick a time and prepare your gear.", "Try a short session at an easy pace.", "Note how it felt and plan your next session."]),
            ("family friends marriage relationships children partner parents",["Choose someone you want to spend time with.", "Ask what they would enjoy doing together.", "Pick a time that works for both of you.", "Afterward, decide when to meet again."]),
            ("wellness confidence peace rest stress sleep",["Notice one time of day that feels rushed.", "Choose one small change that could make it calmer.", "Try the change for a few days.", "Write down what helped and what you want to keep."]),
            ("car vehicle driving",["Decide what you need for your everyday journeys.", "Compare two options including insurance and upkeep.", "Check condition and history before committing.", "Review the full cost against your budget."]),
            ("write writing novel art music create painting draw",["Describe the finished piece in one sentence.", "Make a rough first draft or sketch.", "Ask a trusted person for feedback.", "Review the feedback and finish your next version."]),
        ]
        let topic = groups.first { pair in pair.0.split(separator:" ").contains { words.contains(String($0)) } }
        let categoryMatch = groups.first { pair in pair.0.split(separator:" ").contains { String($0) == category.lowercased() } }
        return topic?.1 ?? categoryMatch?.1 ?? ["Describe what finishing this goal would look like.","Choose one thing you can do in ten minutes.","Set aside time and give it a try.","Write down what worked and decide what to do next."]
    }
    var guideChecks: Set<String> { completedGuide ?? [] }
    func toggleAction(_ action:String) -> Self {
        guard suggestedActions.contains(action) else { return self }
        var g = self
        g.guide = suggestedActions
        var checks = guideChecks
        if !checks.insert(action).inserted { checks.remove(action) }
        g.completedGuide = checks
        if !checks.isEmpty { g.pending = false }
        return g
    }
    func editAction(_ old:String?, text:String) -> Self {
        let clean = text.trimmingCharacters(in:.whitespacesAndNewlines)
        var items = suggestedActions
        var checks = guideChecks
        if items.contains(clean) { return self }
        if let old, let i = items.firstIndex(of:old) {
            let checked = checks.remove(old) != nil
            if clean.isEmpty { items.remove(at:i) }
            else { items[i] = clean; if checked { checks.insert(clean) } }
        } else if !clean.isEmpty { items.append(clean) }
        var g = self
        g.guide = items
        g.completedGuide = checks
        return g
    }
    var due: String?
    var pending: Bool?
    var achievedOn: String?
    func ideas(done:Bool,today:String) -> [String] {
        if done { return ["What made the biggest difference? Save that lesson while it’s fresh.", "Add a photo that reminds you of this moment.", "Who helped you get here? Consider sending a thank-you message."] }
        let words = Set(title.lowercased().split { !$0.isLetter }.map { String($0) })
        let groups: [(String,[String])] = [
            ("home house mortgage apartment property condo",["Compare two neighborhoods you like. Check the commute and what everyday life would cost.", "List costs beyond the purchase price, such as moving, repairs and insurance.", "Write down three things the home must have and one you could compromise on."]),
            ("save savings saving money emergency budget finances financial debt loan",["Pick one recurring expense and check whether you still use it.", "Look at last week’s spending. Choose one change that would be easy to repeat.", "Set a calendar reminder to review your balance after payday."]),
            ("trip travel holiday vacation passport abroad flight japan paris london",["Compare the same trip on two different dates before booking.", "Check the entry requirements for your destination before you buy tickets.", "Choose one experience you really want and estimate what it will cost."]),
            ("business startup company shop customers sales launch brand",["Ask one potential customer what they do today to solve the problem you want to fix.", "Describe what you offer in one sentence. Ask someone to explain it back to you.", "Make the smallest version you can show to a real customer this week."]),
            ("career job promotion interview resume work salary",["Save a job description you like and highlight one skill you could practice.", "Write down one result you’re proud of and how you made it happen.", "Ask someone in the role you want what they wish they had learned earlier."]),
            ("spanish french german language italian speak",["Learn a phrase you can use in a conversation today.", "Listen to a short clip and repeat the last sentence out loud.", "Record a one-minute introduction. Listen back and choose one phrase to improve."]),
            ("read reading books book",["Keep your book somewhere you already spend time each day.", "Try reading a few pages before opening your usual evening apps.", "Tell someone one idea you remember from your last chapter."]),
            ("education degree study studying exam learn college school course certificate skills",["Put a short practice session on your calendar and decide what you’ll practice.", "Close your notes and explain one idea in your own words.", "Try a practice question. Use the result to choose what to revisit."]),
            ("family marriage children relationships friends partner parents",["Invite someone to choose an activity you can do together this week.", "Send a message naming something specific you appreciate about them.", "Set aside a little time together without phones or other interruptions."]),
            ("run running walk walking fitness health gym workout marathon exercise",["Pick a comfortable activity and a time that fits your usual day.", "Prepare what you need tonight so it’s easier to begin tomorrow.", "Think back to a day when movement felt easy. What made it work?"]),
            ("wellness confidence rest sleep calm stress peace",["Protect a few quiet minutes in a part of your day that feels rushed.", "Think of a recent moment when you felt at ease. What could you repeat?", "Choose one nonessential commitment you could put off this week."]),
            ("car vehicle driving",["Compare two options using insurance and upkeep as well as price.", "List the features you actually need for your everyday journeys.", "Ask an owner what surprised them about the cost of maintenance."]),
            ("write writing art create music draw painting",["Set a timer for ten minutes and make a rough first draft.", "Save one example you admire and name a detail you want to practice.", "Show a small piece of your work to someone you trust and ask for one suggestion."]),
        ]
        let match = groups.first { group in group.0.split(separator:" ").contains { words.contains(String($0)) } }
        let byCategory = groups.first { group in group.0.split(separator:" ").contains { String($0) == category.lowercased() } }
        var result = match?.1 ?? byCategory?.1 ?? ["Set aside ten minutes today to begin. What could you do with what you already have?", "Choose someone who has done this before and ask what helped them get started.", "Picture what finishing would look like. Write down one sign that you’re getting closer."]
        if let due, due < today { result.append("Your date has passed. Keep what you’ve done and pick a date that fits your life now.") }
        return result
    }
    func marked(_ complete: Bool) -> Self {
        var g = self
        g.finished = complete
        g.pending = false
        g.achievedOn = complete ? VisionRoute.key(Date()) : nil
        if !complete && g.total > 1 && g.checked.isSuperset(of:g.milestones), let last = g.milestones.last { g.checked.remove(last) }
        return g
    }
    var route: VisionRoute?
    var measure: String { route?.unit ?? (metric == "Manual" ? "Milestones" : metric) }
    static func guided(_ year: Int) -> Self {
        var g = Self(year:year)
        g.route = VisionRoute()
        g.metric = "Roadmap"
        return g
    }
    static let categories = ["Personal","Health","Family","Career","Finances","Education","Business","Travel","Relationships","Lifestyle","Wellness","Custom"]
    static let metrics = ["Roadmap","Manual","Steps","Workout days","Journal days"]
    var total: Int { metric == "Manual" ? max(1, milestones.count) : max(1, target) }
    func progress(_ recorded: Int) -> Int {
        if let route { return route.amount }
        if metric != "Manual" { return max(0, recorded) }
        return finished ? total : checked.intersection(milestones).count
    }
    func nextYear() -> Self {
        var copy = self
        copy.year += 1
        copy.due = nil; copy.achievedOn = nil
        copy.origin = id
        copy.id = UUID()
        copy.memory = ""
        if var r = route { r.start = r.amount; r.entries = [:]; copy.route = r }
        copy.milestones.removeAll { checked.contains($0) }
        copy.checked = []
        copy.finished = false
        return copy
    }
}

struct VisionBook: Codable {
    var goals: [VisionGoal] = []
    var reflections: [Int: String] = [:]
}

enum VisionPin {
    static let changed = Notification.Name("visionShortcutChanged")
    private static let key = "visionShortcutPinned"
    static var enabled: Bool { !PhoneProfiles.switching && UserDefaults.hs.bool(forKey: key) }
    static func set(_ value: Bool) {
        guard !PhoneProfiles.switching else { return }
        UserDefaults.hs.set(value, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

struct VisionPinSwitch: View {
    @State private var pinned = VisionPin.enabled
    var body: some View {
        Toggle(isOn: Binding(get: { pinned }, set: { VisionPin.set($0) })) {
            T("Show Vision Board in Your usual").font(.hs(15)).foregroundStyle(HS.text)
        }.tint(HS.gold).padding(.vertical, 8)
        .onAppear { pinned = VisionPin.enabled }
        .onReceive(NotificationCenter.default.publisher(for: VisionPin.changed)) { _ in pinned = VisionPin.enabled }
    }
}

struct VisionBoardLauncher<Content: View>: View {
    let label: () -> Content
    init(@ViewBuilder label: @escaping () -> Content) { self.label = label }
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var log = ActivityLog.shared
    @ObservedObject private var coach = CoachLog.shared
    @State private var book = VisionBook()
    @State private var year = Int(AppStore.dayKey().prefix(4)) ?? 2026
    @State private var showing = false
    @State private var edit: VisionGoal?
    @State private var remove: VisionGoal?
    @State private var reflection = ""
    @State private var error = ""
    @State private var loaded = false
    private let key = "visionBoard.v1"
    private var current: Int { Int(AppStore.dayKey().prefix(4)) ?? 2026 }

    private func load() {
        guard !PhoneProfiles.switching, (UserDefaults.hs as? SealedDefaults)?.openNow(.fg) == true else { loaded = false; return }
        do {
            if let data = UserDefaults.hs.data(forKey: key) { book = try JSONDecoder().decode(VisionBook.self, from: data) }
            else { book = VisionBook() }
            // Retain user-authored goals and notes. Retire old automatic religious activity links.
            for i in book.goals.indices {
                if !VisionGoal.categories.contains(book.goals[i].category) { book.goals[i].category = "Personal" }
                if !VisionGoal.metrics.contains(book.goals[i].metric) { book.goals[i].metric = "Manual" }
            }
            loaded = true
        } catch { loaded = false }
    }

    @discardableResult private func save(_ updated: VisionBook) -> Bool {
        guard loaded, !PhoneProfiles.switching, (UserDefaults.hs as? SealedDefaults)?.openNow(.fg) == true,
              let bytes = try? JSONEncoder().encode(updated), bytes.count <= 6_000_000 else {
            error = "Couldn’t save. Unlock your phone or reduce the number of photos."
            return false
        }
        UserDefaults.hs.set(bytes, forKey: key)
        guard UserDefaults.hs.data(forKey: key) == bytes else { error = "Couldn’t save your changes. Please retry."; return false }
        book = updated
        return true
    }

    private func counts(_ y: Int) -> [String: Int] {
        let today = AppStore.dayKey()
        let prefix = String(y) + "-"
        func valid(_ day: String) -> Bool { day.hasPrefix(prefix) && day <= today }
        var history = LivingHome.stepHistory().merging(steps.stepsByDay, uniquingKeysWith: max)
        history[today] = max(history[today] ?? 0, steps.today)
        let workouts = Set(coach.days.keys).union(log.days.keys.filter { log.did(.workoutSet, on: $0) })
        return ["Steps": history.filter { valid($0.key) }.values.reduce(0,+),
                "Workout days": workouts.filter(valid).count,
                "Journal days": Set(store.journal.map { AppStore.dayKey($0.created) }).filter(valid).count]
    }
    var body: some View {
        Button {
            load()
            if loaded {
                year = current
                section = 0; filter = 0; selectedGoal = nil
                reflection = book.reflections[year] ?? ""
                showing = true
            } else { error = "Your board is unavailable. Unlock this phone and try again." }
        } label: { label() }.buttonStyle(.plain)
        .fullScreenCover(isPresented: $showing) { board.tint(visionPurple).foregroundStyle(visionInk).preferredColorScheme(.light) }
        .alert(tr("Vision Board"), isPresented: Binding(get: { !showing && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { T(error) }
    }

    @State private var section = 0
    @State private var filter = 0
    @State private var selectedGoal: UUID?
    private var yearGoals: [VisionGoal] { book.goals.filter { $0.year == year } }
    private var board: some View {
        let goals = yearGoals
        let values = counts(year)
        return NavigationStack {
            ScrollView {
                VStack(spacing:18) {
                    VisionHeader(year:year, section:$section, select:select)
                    if section == 0 {
                        VisionCollage(goals:goals, year:year) { id in selectedGoal = id }
                    }
                    if section == 1 {
                        Picker(tr("Show goals"),selection:$filter) {
                            T("All (\(goals.count))").tag(0)
                            T("In Progress").tag(1)
                            T("Achieved").tag(2)
                            T("Pending").tag(3)
                        }.pickerStyle(.segmented)
                    }
                    if section == 2 { VisionReport(goals:goals,values:values) }
                    if section == 3 {
                        VStack(alignment:.leading,spacing:12) {
                            T("My highlights").font(.title2.bold())
                            TextField(tr("What are you proud of this year?"),text:$reflection,axis:.vertical).lineLimit(4...10).textFieldStyle(.roundedBorder)
                            Button(tr("Save reflection")) { _ = saveReflection() }.buttonStyle(.bordered)
                        }.visionPanel()
                    }
                    if section < 2 {
                        Button { edit = VisionGoal(year:year,pending:true) } label: {
                            Label(tr("Create New Goal"),systemImage:"plus").visionPrimary()
                        }
                    }
                    if section == 0, let focus = goals.first(where:{ $0.progress(values[$0.metric] ?? 0) < $0.total }) {
                        VisionIdeaCard(goal:focus,done:false).id(focus.id)
                    }
                    ForEach(goals) { g in
                        let n = g.progress(values[g.metric] ?? 0)
                        let done = n >= g.total
                        let status = done ? 2 : (g.pending == true ? 3 : 1)
                        if section == 0 || (section == 1 && (filter == 0 || filter == status)) || (section == 3 && (done || !g.memory.isEmpty)) {
                            VisionRow(goal:g,value:n,details:{ selectedGoal = g.id },change:update)
                        }
                    }
                    if section == 1 && goals.isEmpty { T("Your goals for this year will appear here.").foregroundStyle(.secondary) }
                }.frame(maxWidth:680).padding(.horizontal,16).padding(.bottom,28).frame(maxWidth:.infinity)
            }
            .background(visionPaper).navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Button(tr("Done")) { if saveReflection() { showing = false } } }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        Button(tr("This year")) { select(current) }
                        Button(tr("Yearly reflection")) { section = 3 }
                        ShareLink(item:goals.map { $0.title }.joined(separator:"\n")) { Label(tr("Share goal titles"),systemImage:"square.and.arrow.up") }.disabled(goals.isEmpty)
                    } label: { Image(systemName:"gearshape") }.accessibilityLabel(tr("Vision Board Settings"))
                }
            }
            .hsDestination(item:$selectedGoal) { id in
                goalDetails(id)
            }
            .sheet(item: $edit) { goal in
                VisionEditor(goal: goal, isNew: !book.goals.contains { $0.id == goal.id }) { updated in
                    var b = book
                    if let index = b.goals.firstIndex(where: { $0.id == updated.id }) { b.goals[index] = updated }
                    else { b.goals.append(updated) }
                    if save(b) { edit = nil; filter = 0; return true }
                    return false
                }
            }
            .alert(tr("Delete this vision?"), isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { goal in
                Button(tr("Delete"), role: .destructive) { selectedGoal = nil; var b = book; b.goals.removeAll { $0.id == goal.id }; save(b) }
                Button(tr("Cancel"), role: .cancel) {}
            }
            .alert(tr("Vision Board"), isPresented: Binding(get: { edit == nil && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { T(error) }
        }
    }
    @ViewBuilder private func goalDetails(_ id:UUID) -> some View {
        let values = counts(year)
                if let g = book.goals.first(where:{ $0.id == id }) {
                    ScrollView {
                        VStack(spacing:16) {
                            VisionRow(goal:g,value:g.progress(values[g.metric] ?? 0),details:nil,change:update)
                            if let photo = g.photo, let image = UIImage(data:photo) {
                                Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:18))
                            }
                            if !g.inspiration.isEmpty { VisionNote(title:"Why this goal?",text:g.inspiration) }
                            if g.milestones.isEmpty && (!g.finished || g.guide != nil) {
                                VisionActions(goal:g,update:update).id(g.id)
                            }
                            VisionIdeaCard(goal:g,done:g.progress(values[g.metric] ?? 0) >= g.total)
                            VisionJournal(goal:g,update:update)
                            if g.route == nil && !g.finished { VisionReminder() }
                            if let route = g.route { VisionGuide(goal:g,route:route,update:update) }
                            if !g.milestones.isEmpty {
                                ForEach(g.milestones,id:\.self) { m in
                                    Button { var changed = g; if !changed.checked.insert(m).inserted { changed.checked.remove(m) }; changed.finished = false; update(changed) } label: {
                                        Label(m,systemImage:g.checked.contains(m) ? "checkmark.circle.fill" : "circle").frame(maxWidth:.infinity,alignment:.leading)
                                    }
                                    .accessibilityLabel(Text(verbatim: m))
                                    .accessibilityValue(Text(tr(g.checked.contains(m) ? "Checked" : "Unchecked")))
                                    .accessibilityHint(Text(tr(g.checked.contains(m) ? "Mark incomplete" : "Mark complete")))
                                }
                            }
                            if g.year < 9999 && g.progress(values[g.metric] ?? 0) < g.total {
                                Button(tr("Carry forward to \(g.year + 1)")) { var b = book; b.goals.append(g.nextYear()); save(b) }
                                    .disabled(book.goals.contains { $0.origin == g.id })
                            }
                            Button(tr("Delete goal"),role:.destructive) { remove = g }
                        }.padding().frame(maxWidth:680)
                    }.background(visionPaper).navigationTitle(tr("Goal Details"))
                        .toolbar { ToolbarItem(placement:.topBarTrailing) { Button(tr("Edit")) { edit = g } } }
                }
    }
    private func saveReflection() -> Bool {
        if reflection == (book.reflections[year] ?? "") { return true }
        var b = book; b.reflections[year] = reflection
        return save(b)
    }
    private func select(_ y: Int) {
        if saveReflection() { year = y; reflection = book.reflections[y] ?? "" }
    }
    private func update(_ goal: VisionGoal) {
        var b = book
        guard let i = b.goals.firstIndex(where: { $0.id == goal.id }) else { return }
        b.goals[i] = goal
        save(b)
    }

}

private struct VisionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var goal: VisionGoal
    let isNew: Bool
    let onSave: (VisionGoal) -> Bool
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var error = ""
    private var range: ClosedRange<Date> {
        let c = VisionRoute.calendar
        return c.date(from:DateComponents(year:goal.year,month:1,day:1))! ... c.date(from:DateComponents(year:goal.year,month:12,day:31))!
    }
    private var day: Binding<Date> {
        Binding(get:{
            if let s = goal.due {
                let parts = s.split(separator:"-").compactMap { Int($0) }
                if parts.count == 3, let date = VisionRoute.calendar.date(from:DateComponents(year:goal.year,month:parts[1],day:parts[2])) { return date }
            }
            return range.upperBound
        },set:{ goal.due = VisionRoute.key($0) })
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    T("What do you want to achieve?").font(.headline)
                    TextField(tr("Buy my first home"),text:$goal.title,axis:.vertical).textFieldStyle(.roundedBorder).lineLimit(1...4)
                    HStack {
                        PhotosPicker(selection:$photo,matching:.images) { Label(tr(goal.photo == nil ? "Add photo" : "Change photo"),systemImage:"photo") }
                        Spacer()
                        if goal.photo != nil { Button(tr("Remove photo")) { photo = nil; goal.photo = nil } }
                    }
                    if let data = goal.photo,let img = UIImage(data:data) {
                        Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:170).clipShape(RoundedRectangle(cornerRadius:12))
                    }
                    T("Category · Optional").font(.headline)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4)) {
                        ForEach(VisionGoal.categories,id:\.self) { c in
                            Button { goal.category = c } label: {
                                VStack { Image(systemName:visionIcon(c)).foregroundStyle(.orange).font(.title2); T(c).font(.caption.bold()).minimumScaleFactor(0.7).lineLimit(1) }
                                    .frame(maxWidth:.infinity,minHeight:64).background(.white,in:RoundedRectangle(cornerRadius:10))
                                    .overlay(RoundedRectangle(cornerRadius:10).stroke(goal.category == c ? visionPurple : visionInk.opacity(0.12),lineWidth:1.5))
                            }.buttonStyle(.plain)
                            .accessibilityAddTraits(goal.category == c ? .isSelected : [])
                        }
                    }
                    TextField(tr("Why this matters to me (optional)"),text:$goal.inspiration,axis:.vertical).textFieldStyle(.roundedBorder)
                    if goal.due == nil { Button { goal.due = VisionRoute.key(range.upperBound) } label: { Label(tr("Add target date"),systemImage:"calendar") } }
                    else {
                        DatePicker(tr("Target date"),selection:day,in:range,displayedComponents:.date)
                        Button(tr("Remove date")) { goal.due = nil }
                    }
                    if !isNew { TextField(tr("Notes"),text:$goal.memory,axis:.vertical).textFieldStyle(.roundedBorder) }
                    if !error.isEmpty { T(error).foregroundStyle(.red) }
                }.frame(maxWidth:640).padding().frame(maxWidth:.infinity)
            }.background(visionPaper).foregroundStyle(visionInk)
            .safeAreaInset(edge:.bottom) {
                Button {
                    goal.title = goal.title.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !onSave(goal) { error = "Unable to save. Try a smaller photo." }
                } label: { T(busy ? "Preparing photo…" : "Save Goal").visionPrimary() }
                .disabled(busy || goal.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).padding().background(.regularMaterial)
            }
            .navigationTitle(tr(isNew ? "Create a New Goal" : "Edit Goal")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(tr("Cancel")) { dismiss() } } }
            .task(id: photo) {
                guard let item = photo else { return }
                busy = true; defer { busy = false }
                guard let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled,
                      let src = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary),
                      let jpeg = UIImage(cgImage: thumb).jpegData(compressionQuality: 0.72) else { error = "Choose another photo."; return }
                goal.photo = jpeg; error = ""
            }
        }
    }
}

struct VisionRoute: Codable, Equatable {
    var unit = "sessions"
    var month = 12
    var start = 0
    var entries: [String:Int] = [:]
    static let units = ["sessions","savings","pages","km","tasks","hours","items"]
    var amount: Int { start + entries.values.reduce(0,+) }
    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",c.year!,c.month!,c.day!)
    }
    static var calendar: Calendar { Calendar(identifier: .gregorian) }
    func deadline(_ year: Int) -> Date {
        let c = Self.calendar
        let first = c.date(from: DateComponents(year:year, month:month, day:1))!
        return c.date(byAdding:.day, value:c.range(of:.day,in:.month,for:first)!.count-1, to:first)!
    }
    func remainingDays(_ year: Int, today: Date) -> Int {
        let c = Self.calendar
        let jan = c.date(from:DateComponents(year:year,month:1,day:1))!
        return (c.dateComponents([.day], from:max(jan,c.startOfDay(for:today)), to:deadline(year)).day ?? 0)+1
    }
    func lastWeek(_ today: Date) -> Int {
        (0..<7).reduce(0) { total, i in
            let date = Self.calendar.date(byAdding:.day,value: -i,to:today)!
            return total + (entries[VisionRoute.key(date)] ?? 0)
        }
    }
    func pace(_ target: Int, year: Int, today: Date, span: Int) -> Int {
        let days = max(1,remainingDays(year,today:today))
        return (max(0,target-amount)*min(span,days)+days-1)/days
    }
    func paceLabel(_ target:Int, year:Int, today:Date) -> String {
        let days = remainingDays(year,today:today)
        guard days > 0 else { return "" }
        let week = pace(target,year:year,today:today,span:7)
        if days == 1 { return "Today  +\(week)" }
        let short = "Next \(min(days,7)) days  +\(week)"
        if days <= 7 { return short }
        let monthTarget = pace(target,year:year,today:today,span:30)
        return "\(short)    •    Next \(min(days,30)) days  +\(monthTarget)"
    }
    func milestone(_ target: Int) -> Int {
        [10,25,50,75,100].map { (target*$0+99)/100 }.first { $0 > amount } ?? target
    }
    func action(_ target: Int, year: Int, today: Date) -> String {
        if amount >= target { return "You did it. Take a moment to remember what worked." }
        if year > Self.calendar.component(.year,from:today) { return "Get ready by setting aside time for your first step." }
        if remainingDays(year,today:today) <= 0 { return "Keep your progress. Choose a new deadline or carry this goal forward." }
        let n = pace(target,year:year,today:today,span:1)
        if let logged = entries[VisionRoute.key(today)], logged > 0 { return "You added \(logged) today. Nice work. Next stop is \(milestone(target))." }
        switch unit {
        case "savings": return "Set aside \(n) today. A smaller amount still counts."
        case "pages": return "Read \(n) more " + (n == 1 ? "page." : "pages.")
        case "sessions": return "Set aside 15 minutes for one focused session."
        case "tasks": return "Pick the smallest unfinished task and spend 10 minutes on it."
        case "hours": return "Block an hour on your calendar for focused work."
        case "km": return "Plan a comfortable route. Aim for \(n) km if it feels right."
        default: return "Work on \(n) more " + (n == 1 ? "item." : "items.")
        }
    }
}

private struct VisionGuide: View {
    let goal: VisionGoal
    let route: VisionRoute
    let update: (VisionGoal) -> Void
    @State private var input = ""
    var body: some View {
        let today = Date()
        let key = VisionRoute.key(today)
        let days = route.remainingDays(goal.year,today:today)
        let left = max(0,goal.target-route.amount)
        let paceText: String = route.paceLabel(goal.target,year:goal.year,today:today)
        VStack(alignment:.leading,spacing:12) {
            Label(tr("My Roadmap"),systemImage:"point.topleft.down.to.point.bottomright.curvepath").font(.headline)
            T(route.action(goal.target,year:goal.year,today:today))
            if left > 0 {
                T("Next milestone  ·  \(route.milestone(goal.target)) of \(goal.target)").font(.subheadline.bold()).foregroundStyle(HS.gold)
                if days > 0 {
                    let date = route.deadline(goal.year).formatted(date:.abbreviated,time:.omitted)
                    T("By \(date)  ·  \(left) left")
                    T(paceText).font(.footnote)
                }
                if goal.year == VisionRoute.calendar.component(.year,from:today) {
                    HStack {
                        TextField(tr("Amount to add"),text:$input).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                        Button(tr("Log progress")) {
                            guard let n = Int(input), n > 0, n <= left else {return}
                            var r = route; r.entries[key,default:0] += n
                            var g = goal; g.route = r; update(g); input = ""
                        }.buttonStyle(.borderedProminent).disabled((Int(input) ?? 0) <= 0 || (Int(input) ?? 0) > left)
                    }
                    if !input.isEmpty && ((Int(input) ?? 0) <= 0 || (Int(input) ?? 0) > left) { T("Enter a whole number from 1 to \(left).").font(.caption) }
                }
            }
            if route.entries[key] != nil {
                Button(tr("Undo today’s entries")) {
                    var g = goal; g.route?.entries.removeValue(forKey:key); update(g)
                }.font(.footnote)
            }
            DisclosureGroup(tr("Weekly review")) {
                VStack(alignment:.leading,spacing:10) {
                    T("Last 7 days  +\(route.lastWeek(today))")
                    T("What helped this week? Choose one thing to repeat. If your pace feels too fast, edit your deadline.")
                    VisionReminder()
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
            }
        }.padding(14).background(HS.gold.opacity(0.08),in:RoundedRectangle(cornerRadius:16))
    }
}
private let visionInk = Color(red:0.10,green:0.055,blue:0.24)
private let visionPurple = Color(red:0.40,green:0.055,blue:0.68)
private let visionPaper = Color(red:0.975,green:0.97,blue:0.995)
private let visionGreen = Color(red:0.01,green:0.61,blue:0.38)
private extension View {
    func visionPanel() -> some View {
        padding(16).frame(maxWidth:.infinity,alignment:.leading).background(.white,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(visionPurple.opacity(0.1))).shadow(color:visionInk.opacity(0.06),radius:6,y:3)
    }
    func visionPrimary() -> some View {
        font(.headline).foregroundStyle(.white).frame(maxWidth:.infinity).padding(.vertical,15)
            .background(LinearGradient(colors:[visionPurple,Color(red:0.27,green:0.025,blue:0.47)],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:13))
    }
}
private func visionIcon(_ category:String) -> String {
    ["Family":"person.3.fill","Health":"heart.fill","Finances":"banknote.fill","Career":"briefcase.fill","Travel":"airplane","Education":"graduationcap.fill","Business":"building.2.fill","Relationships":"heart.circle","Personal":"target","Lifestyle":"house.fill","Wellness":"leaf.fill"][category] ?? "ellipsis.circle"
}
private struct VisionNote: View {
    let title:String
    let text:String
    var body: some View { VStack(alignment:.leading,spacing:8) { T(title).font(.headline); Text(text) }.visionPanel() }
}
private struct VisionHeader: View {
    let year:Int
    @Binding var section:Int
    let select:(Int)->Void
    let names = ["My Board","My Goals","Progress","Highlights"]
    let symbols = ["square.grid.2x2.fill","target","chart.bar.fill","trophy.fill"]
    var body: some View {
        VStack(spacing:-22) {
            ZStack(alignment:.top) {
                Color.clear.frame(height:172).overlay { Image("vision_sun.jpg").resizable().scaledToFill() }.clipped()
                VStack(spacing:6) {
                    T("My Vision Board").font(.title.bold())
                    T("Vision, Goals & Growth").font(.subheadline.bold())
                }.padding(.top,14)
            }.frame(height:172).clipped().padding(.horizontal,-16)
            HStack(spacing:6) {
                ForEach(0..<4,id:\.self) { i in
                    Button { section = i } label: {
                        VStack(spacing:9) {
                            Image(systemName:symbols[i]).font(.title2).foregroundStyle([Color.orange,visionPurple,Color.blue,Color.pink][i])
                            T(names[i]).font(.caption.bold()).minimumScaleFactor(0.75).lineLimit(2)
                        }.frame(maxWidth:.infinity,minHeight:84).background(.white,in:RoundedRectangle(cornerRadius:12))
                            .overlay(RoundedRectangle(cornerRadius:12).stroke(section == i ? visionPurple : visionPurple.opacity(0.12),lineWidth:1.5))
                            .shadow(color:.black.opacity(0.09),radius:4,y:3)
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(section == i ? .isSelected : [])
                }
            }
        }
        HStack {
            Button { select(year-1) } label: { Image(systemName:"chevron.left").frame(width:44,height:44) }
                .accessibilityLabel(tr("Previous year"))
                .disabled(year <= 1900)
            Spacer()
            T(["My \(year) Vision", "My \(year) Goals", "My \(year) Progress", "My \(year) Highlights"][section]).font(.title2.bold())
            Spacer()
            Button { select(year+1) } label: { Image(systemName:"chevron.right").frame(width:44,height:44) }
                .accessibilityLabel(tr("Next year"))
                .disabled(year >= 9999)
        }
    }
}
private struct VisionCollage: View {
    let goals:[VisionGoal]
    let year:Int
    let select:(UUID)->Void
    var body: some View {
        let photos = goals.filter { $0.photo != nil }
        VStack(spacing:12) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:3),spacing:0) {
                ForEach(0..<max(6,photos.count),id:\.self) { i in
                    let g = i < photos.count ? photos[i] : nil
                    let img = (g?.photo).flatMap { UIImage(data:$0) } ?? UIImage(named:"vision_\(i%6).jpg")
                    Color.white.aspectRatio(1.1,contentMode:.fit).overlay {
                        if let img { Image(uiImage:img).resizable().scaledToFill() }
                    }.clipped().overlay(Rectangle().stroke(.white,lineWidth:3)).shadow(radius:3)
                        .rotationEffect(.degrees(i%2 == 0 ? -3 : 3)).onTapGesture { if let g { select(g.id) } }
                        .accessibilityLabel(g?.title ?? "Inspiration")
                }
            }
            let categories = VisionGoal.categories.filter { c in goals.contains { $0.category == c } }
            Text(categories.isEmpty ? tr("What do you want to achieve?") : categories.map(tr).joined(separator:"  •  ")).font(.headline.italic()).multilineTextAlignment(.center)
        }
    }
}
private struct VisionRow: View {
    let goal:VisionGoal
    let value:Int
    let details:(()->Void)?
    let change:(VisionGoal)->Void
    var body: some View {
        let done = value >= goal.total
        let fraction = min(1,Double(value)/Double(goal.total))
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:visionIcon(goal.category)).font(.title2).foregroundStyle(.orange)
                VStack(alignment:.leading,spacing:5) {
                    Text(goal.title).font(.headline)
                    T(goal.category).font(.caption.bold()).padding(.horizontal,8).padding(.vertical,3).background(visionPurple.opacity(0.09),in:Capsule())
                }
                Spacer()
                if goal.metric == "Manual" && goal.milestones.isEmpty {
                    Menu {
                        Button(tr("Pending")) { var g = goal.marked(false); g.pending = true; change(g) }
                        Button(tr("In progress")) { change(goal.marked(false)) }
                        Button(tr("Achieved")) { change(goal.marked(true)) }
                    } label: {
                        Text(tr(done ? "Achieved" : (goal.pending == true ? "Pending" : "In progress")) + " ▾").font(.caption.bold()).padding(6).background(visionGreen.opacity(0.1),in:Capsule())
                    }
                } else { T(done ? "Achieved" : "In progress").font(.caption.bold()) }
            }
            if goal.total > 1 { ProgressView(value:fraction).tint(visionGreen) }
            if let day = goal.achievedOn, done { Label(tr("Achieved \(day)"),systemImage:"checkmark.seal.fill").foregroundStyle(visionGreen).font(.subheadline) }
            else if let day = goal.due { Label(day,systemImage:"calendar").font(.subheadline) }
            HStack {
                if goal.metric == "Manual" {
                    Button {
                        change(goal.marked(!done))
                    } label: { Label(tr(done ? "Reopen" : "Mark complete"),systemImage:done ? "arrow.uturn.backward" : "checkmark.circle") }.buttonStyle(.borderedProminent)
                }
                if let details { Button(tr(done ? "View Details" : "View steps"),action:details).buttonStyle(.bordered) }
            }.font(.subheadline.bold())
        }.visionPanel()
    }
}
private struct VisionReport: View {
    let goals:[VisionGoal]
    let values:[String:Int]
    var body: some View {
        let done = goals.filter { $0.progress(values[$0.metric] ?? 0) >= $0.total }
        let pending = goals.filter { $0.pending == true && $0.progress(values[$0.metric] ?? 0) < $0.total }.count
        let ratio = Double(done.count)/Double(max(1,goals.count))
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:20) {
                ZStack {
                    Circle().stroke(visionInk.opacity(0.08),lineWidth:12)
                    Circle().trim(from:0,to:CGFloat(ratio)).stroke(visionGreen,style:StrokeStyle(lineWidth:12,lineCap:.round)).rotationEffect(.degrees(-90))
                    VStack { Text(ratio.formatted(.percent.precision(.fractionLength(0)))).font(.title.bold()); T("Completed").font(.caption) }
                }.frame(width:125,height:125)
                VStack(alignment:.leading,spacing:12) {
                    T("\(goals.count) total goals")
                    T("\(pending) pending")
                    T("\(goals.count-done.count-pending) in progress")
                    T("\(done.count) completed")
                }.font(.subheadline.bold())
            }
            T("Category progress").font(.headline)
            ForEach(VisionGoal.categories,id:\.self) { c in
                let total = goals.filter { $0.category == c }.count
                let n = done.filter { $0.category == c }.count
                if total > 0 {
                    HStack { Label(tr(c),systemImage:visionIcon(c)); Spacer(); T("\(n) of \(total)") }
                    ProgressView(value:Double(n)/Double(total)).tint(visionGreen)
                }
            }
        }.visionPanel()
    }
}

private struct VisionJournal: View {
    let goal: VisionGoal
    let update:(VisionGoal)->Void
    @State private var note = ""
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            T("My reflections").font(.headline)
            if !goal.memory.isEmpty { Text(goal.memory).font(.subheadline) }
            TextField(tr("What changed today?"),text:$note,axis:.vertical).textFieldStyle(.roundedBorder)
            Button(tr("Add reflection")) {
                var g = goal
                let entry = VisionRoute.key(Date()) + "  ·  " + note.trimmingCharacters(in:.whitespacesAndNewlines)
                g.memory = g.memory.isEmpty ? entry : entry + "\n\n" + g.memory
                update(g)
            }.disabled(note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }.onChange(of:goal.memory) { _ in note = "" }.visionPanel()
    }
}

private struct VisionReminder: View {
    @State private var reminder = ""
    var body: some View {
                    Button(tr("Remind me next week")) {
                        Task {
                            let center = UNUserNotificationCenter.current()
                            do {
                                guard try await center.requestAuthorization(options:[.alert,.sound]) else { reminder = "Reminders are off in Settings."; return }
                                let note = UNMutableNotificationContent()
                                note.title = "Weekly review"; note.body = "Take a moment to review your vision board."
                                let trigger = UNTimeIntervalNotificationTrigger(timeInterval:604800,repeats:false)
                                try await center.add(UNNotificationRequest(identifier:"vision.review",content:note,trigger:trigger))
                                reminder = "Review reminder set for next week."
                            } catch { reminder = "Couldn’t set a reminder." }
                        }
                    }
                    if !reminder.isEmpty { T(reminder).font(.caption) }
    }
}

private struct VisionIdeaCard:View {
    let goal:VisionGoal
    let done:Bool
    @State private var index = 0
    var body: some View {
        let now = Date()
        let options = goal.ideas(done:done,today:VisionRoute.key(now))
        let offset = VisionRoute.calendar.ordinality(of:.day,in:.year,for:now) ?? 1
        VStack(alignment:.leading,spacing:10) {
            Label(tr(done ? "Celebrate your goal" : "Today’s idea"),systemImage:"lightbulb.fill").foregroundStyle(visionPurple).font(.subheadline.bold())
            Text(goal.title).font(.headline)
            T(options[(index + offset - 1) % options.count]).fixedSize(horizontal:false,vertical:true)
            Button(tr("Another idea")) { index += 1 }.font(.subheadline.bold())
        }.visionPanel()
    }
}

private struct VisionActions: View {
    let goal: VisionGoal
    let update: (VisionGoal)->Void
    @State private var editing = false
    @State private var original: String?
    @State private var draft = ""
    private var clean:String { draft.trimmingCharacters(in:.whitespacesAndNewlines) }
    private func edit(_ item:String?) {
        original = item
        draft = item ?? ""
        editing = true
    }
    var body: some View {
        let actions = goal.suggestedActions
        let checks = goal.guideChecks
        let next = actions.first { !checks.contains($0) }
        VStack(alignment:.leading,spacing:12) {
            HStack {
                T("How to get there").font(.headline)
                Spacer()
                T("\(checks.count) of \(actions.count)").font(.subheadline.bold()).foregroundStyle(visionPurple)
            }
            if !actions.isEmpty {
                ProgressView(value:Double(checks.count),total:Double(actions.count)).tint(visionGreen)
            }
            ForEach(actions,id:\.self) { item in
                HStack(alignment:.center,spacing:6) {
                    Button { update(goal.toggleAction(item)) } label: {
                        HStack(alignment:.top,spacing:10) {
                            Image(systemName:checks.contains(item) ? "checkmark.circle.fill" : "circle").foregroundStyle(checks.contains(item) ? visionGreen : visionPurple).font(.title3)
                            VStack(alignment:.leading,spacing:3) {
                                if next == item { T("UP NEXT").font(.caption2.bold()).foregroundStyle(visionPurple) }
                                Text(item).strikethrough(checks.contains(item)).fixedSize(horizontal:false,vertical:true)
                            }
                        }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityValue(tr(checks.contains(item) ? "Done" : "To do"))
                    Menu {
                        Button(tr("Edit")) { edit(item) }
                        Button(tr("Remove"),role:.destructive) { update(goal.editAction(item,text:"")) }
                    } label: { Image(systemName:"ellipsis").frame(width:44,height:44) }.accessibilityLabel(tr("Edit or remove") + " " + item)
                }
            }
            if next == nil && !actions.isEmpty && !goal.finished {
                T("You finished your plan. Mark the goal complete when you reach it, or add another step.").font(.subheadline)
            }
            Button { edit(nil) } label: { Label(tr("Add a step"),systemImage:"plus") }
        }.visionPanel()
        .alert(tr(original == nil ? "Add a step" : "Edit step"),isPresented:$editing) {
            TextField(tr("What will you do?"),text:$draft)
            Button(tr("Save")) { update(goal.editAction(original,text:clean)) }.disabled(clean.isEmpty || actions.contains(clean))
            Button(tr("Cancel"),role:.cancel) {}
        }
    }
}
