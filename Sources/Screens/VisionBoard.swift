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
    var due: String?
    var route: VisionRoute?
    var measure: String { route?.unit ?? (metric == "Manual" ? "Milestones" : metric) }
    static func guided(_ year: Int) -> Self {
        var g = Self(year:year)
        g.route = VisionRoute()
        g.metric = "Roadmap"
        return g
    }
    static let categories = ["Personal","Health","Family","Career","Finances","Education","Business","Travel","Relationships","Custom"]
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
        copy.due = nil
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

struct VisionBoardHome: View {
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
    private func summary(_ y: Int) -> some View {
        let goals = book.goals.filter { $0.year == y }
        let values = goals.isEmpty ? [:] : counts(y)
        let complete = goals.filter { $0.progress(values[$0.metric] ?? 0) >= $0.total }.count
        let first = goals.first { $0.progress(values[$0.metric] ?? 0) < $0.total }
        let name = store.name.split(separator: " ").first.map { String($0) + ", " } ?? ""
        return GlassCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: "rectangle.grid.2x2.fill").foregroundStyle(HS.gold)
                    Text("My Vision Board").font(.headline)
                    Spacer()
                    Text(String(y)).foregroundStyle(HS.gold)
                    if !showing { Image(systemName: "chevron.right") }
                }
                if goals.isEmpty {
                    Text("What would you love to look back on this year?").foregroundStyle(HS.textMuted)
                } else {
                    Text("\(complete) of \(goals.count) visions achieved").font(.subheadline.bold())
                    ProgressView(value: Double(complete) / Double(goals.count)).tint(HS.gold)
                    if let goal = first {
                        let next = goal.title
                        Text("In progress · " + next).foregroundStyle(HS.textMuted)
                    } else { Text(name + "you did it! What do you want to remember?").foregroundStyle(HS.textMuted) }
                }
            }.foregroundStyle(HS.text).multilineTextAlignment(.leading)
        }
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
        } label: { summary(current) }.buttonStyle(.plain)
        .onAppear { load() }
        .fullScreenCover(isPresented: $showing) { board.tint(visionPurple).foregroundStyle(visionInk).preferredColorScheme(.light) }
        .alert("Vision Board", isPresented: Binding(get: { !showing && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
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
                        Picker("Show goals",selection:$filter) {
                            Text("All (\(goals.count))").tag(0)
                            Text("In Progress").tag(1)
                            Text("Completed").tag(2)
                        }.pickerStyle(.segmented)
                    }
                    if section == 2 { VisionReport(goals:goals,values:values) }
                    if section == 3 {
                        VStack(alignment:.leading,spacing:12) {
                            Text("My highlights").font(.title2.bold())
                            TextField("What are you proud of this year?",text:$reflection,axis:.vertical).lineLimit(4...10).textFieldStyle(.roundedBorder)
                            Button("Save reflection") { _ = saveReflection() }.buttonStyle(.bordered)
                        }.visionPanel()
                    }
                    if section < 2 {
                        Button { edit = VisionGoal(year:year) } label: {
                            Label("Create New Goal",systemImage:"plus").visionPrimary()
                        }
                    }
                    ForEach(goals) { g in
                        let n = g.progress(values[g.metric] ?? 0)
                        let done = n >= g.total
                        if section == 0 || (section == 1 && (filter == 0 || (filter == 2) == done)) || (section == 3 && done) {
                            VisionRow(goal:g,value:n,details:{ selectedGoal = g.id },change:update)
                        }
                    }
                    if section == 1 && goals.isEmpty { Text("Your goals for this year will appear here.").foregroundStyle(.secondary) }
                }.frame(maxWidth:680).padding(.horizontal,16).padding(.bottom,28).frame(maxWidth:.infinity)
            }
            .background(visionPaper).navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Button("Done") { if saveReflection() { showing = false } } }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        Button("This year") { select(current) }
                        Button("Yearly reflection") { section = 3 }
                        ShareLink(item:goals.map { $0.title }.joined(separator:"\n")) { Label("Share goal titles",systemImage:"square.and.arrow.up") }.disabled(goals.isEmpty)
                    } label: { Image(systemName:"gearshape") }.accessibilityLabel("Vision Board Settings")
                }
            }
            .navigationDestination(item:$selectedGoal) { id in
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
            .alert("Delete this vision?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { goal in
                Button("Delete", role: .destructive) { selectedGoal = nil; var b = book; b.goals.removeAll { $0.id == goal.id }; save(b) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Vision Board", isPresented: Binding(get: { edit == nil && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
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
                            if !g.memory.isEmpty { VisionNote(title:"Notes",text:g.memory) }
                            if let route = g.route { VisionGuide(goal:g,route:route,update:update) }
                            if !g.milestones.isEmpty {
                                ForEach(g.milestones,id:\.self) { m in
                                    Button { var changed = g; if !changed.checked.insert(m).inserted { changed.checked.remove(m) }; changed.finished = false; update(changed) } label: {
                                        Label(m,systemImage:g.checked.contains(m) ? "checkmark.circle.fill" : "circle").frame(maxWidth:.infinity,alignment:.leading)
                                    }
                                }
                            }
                            if g.year < 9999 && g.progress(values[g.metric] ?? 0) < g.total {
                                Button("Carry forward to " + String(g.year+1)) { var b = book; b.goals.append(g.nextYear()); save(b) }
                                    .disabled(book.goals.contains { $0.origin == g.id })
                            }
                            Button("Delete goal",role:.destructive) { remove = g }
                        }.padding().frame(maxWidth:680)
                    }.background(visionPaper).navigationTitle("Goal Details")
                        .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("Edit") { edit = g } } }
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
                    Text("What do you want to achieve?").font(.headline)
                    TextField("Buy my first home",text:$goal.title,axis:.vertical).textFieldStyle(.roundedBorder).lineLimit(1...4)
                    HStack {
                        PhotosPicker(selection:$photo,matching:.images) { Label(goal.photo == nil ? "Add photo" : "Change photo",systemImage:"photo") }
                        Spacer()
                        if goal.photo != nil { Button("Remove photo") { photo = nil; goal.photo = nil } }
                    }
                    if let data = goal.photo,let img = UIImage(data:data) {
                        Image(uiImage:img).resizable().scaledToFit().frame(maxHeight:170).clipShape(RoundedRectangle(cornerRadius:12))
                    }
                    Text("Category · Optional").font(.headline)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4)) {
                        ForEach(VisionGoal.categories,id:\.self) { c in
                            Button { goal.category = c } label: {
                                VStack { Image(systemName:visionIcon(c)).foregroundStyle(.orange).font(.title2); Text(c).font(.caption.bold()).minimumScaleFactor(0.7).lineLimit(1) }
                                    .frame(maxWidth:.infinity,minHeight:64).background(.white,in:RoundedRectangle(cornerRadius:10))
                                    .overlay(RoundedRectangle(cornerRadius:10).stroke(goal.category == c ? visionPurple : visionInk.opacity(0.12),lineWidth:1.5))
                            }.buttonStyle(.plain)
                        }
                    }
                    TextField("Why this matters to me (optional)",text:$goal.inspiration,axis:.vertical).textFieldStyle(.roundedBorder)
                    if goal.due == nil { Button { goal.due = VisionRoute.key(range.upperBound) } label: { Label("Add target date",systemImage:"calendar") } }
                    else {
                        DatePicker("Target date",selection:day,in:range,displayedComponents:.date)
                        Button("Remove date") { goal.due = nil }
                    }
                    if !isNew { TextField("Notes",text:$goal.memory,axis:.vertical).textFieldStyle(.roundedBorder) }
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }.frame(maxWidth:640).padding().frame(maxWidth:.infinity)
            }.background(visionPaper).foregroundStyle(visionInk)
            .safeAreaInset(edge:.bottom) {
                Button {
                    goal.title = goal.title.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !onSave(goal) { error = "Unable to save. Try a smaller photo." }
                } label: { Text(busy ? "Preparing photo…" : "Save Goal").visionPrimary() }
                .disabled(busy || goal.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).padding().background(.regularMaterial)
            }
            .navigationTitle(isNew ? "Create a New Goal" : "Edit Goal").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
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
    @State private var reminder = ""
    var body: some View {
        let today = Date()
        let key = VisionRoute.key(today)
        let days = route.remainingDays(goal.year,today:today)
        let left = max(0,goal.target-route.amount)
        let paceText: String = route.paceLabel(goal.target,year:goal.year,today:today)
        VStack(alignment:.leading,spacing:12) {
            Label("My Roadmap",systemImage:"point.topleft.down.to.point.bottomright.curvepath").font(.headline)
            Text(route.action(goal.target,year:goal.year,today:today))
            if left > 0 {
                Text("Next milestone  ·  " + String(route.milestone(goal.target)) + " of " + String(goal.target)).font(.subheadline.bold()).foregroundStyle(HS.gold)
                if days > 0 {
                    Text("By " + route.deadline(goal.year).formatted(date:.abbreviated,time:.omitted) + "  ·  " + String(left) + " left")
                    Text(verbatim: paceText).font(.footnote)
                }
                if goal.year == VisionRoute.calendar.component(.year,from:today) {
                    HStack {
                        TextField("Amount to add",text:$input).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                        Button("Log progress") {
                            guard let n = Int(input), n > 0, n <= left else {return}
                            var r = route; r.entries[key,default:0] += n
                            var g = goal; g.route = r; update(g); input = ""
                        }.buttonStyle(.borderedProminent).disabled((Int(input) ?? 0) <= 0 || (Int(input) ?? 0) > left)
                    }
                    if !input.isEmpty && ((Int(input) ?? 0) <= 0 || (Int(input) ?? 0) > left) { Text("Enter a whole number from 1 to \(left).").font(.caption) }
                }
            }
            if route.entries[key] != nil {
                Button("Undo today’s entries") {
                    var g = goal; g.route?.entries.removeValue(forKey:key); update(g)
                }.font(.footnote)
            }
            DisclosureGroup("Weekly review") {
                VStack(alignment:.leading,spacing:10) {
                    Text("Last 7 days  +\(route.lastWeek(today))")
                    Text("What helped this week? Choose one thing to repeat. If your pace feels too fast, edit your deadline.")
                    Button("Remind me next week") {
                        Task {
                            let center = UNUserNotificationCenter.current()
                            do {
                                guard try await center.requestAuthorization(options:[.alert,.sound]) else { reminder = "Reminders are off in Settings."; return }
                                let note = UNMutableNotificationContent()
                                note.title = "Weekly review"; note.body = "Take a moment to review your roadmap."
                                let trigger = UNTimeIntervalNotificationTrigger(timeInterval:604800,repeats:false)
                                try await center.add(UNNotificationRequest(identifier:"vision.review",content:note,trigger:trigger))
                                reminder = "Review reminder set for next week."
                            } catch { reminder = "Couldn’t set a reminder." }
                        }
                    }
                    if !reminder.isEmpty { Text(reminder).font(.caption) }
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
    ["Family":"person.3.fill","Health":"heart.fill","Finances":"banknote.fill","Career":"briefcase.fill","Travel":"airplane","Education":"graduationcap.fill","Business":"building.2.fill","Relationships":"heart.circle","Personal":"target","Lifestyle":"house.fill"][category] ?? "ellipsis.circle"
}
private struct VisionNote: View {
    let title:String
    let text:String
    var body: some View { VStack(alignment:.leading,spacing:8) { Text(title).font(.headline); Text(text) }.visionPanel() }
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
                    Text("My Vision Board").font(.title.bold())
                    Text("Vision, Goals & Growth").font(.subheadline.bold())
                }.padding(.top,14)
            }.frame(height:172).clipped().padding(.horizontal,-16)
            HStack(spacing:6) {
                ForEach(0..<4,id:\.self) { i in
                    Button { section = i } label: {
                        VStack(spacing:9) {
                            Image(systemName:symbols[i]).font(.title2).foregroundStyle([Color.orange,visionPurple,Color.blue,Color.pink][i])
                            Text(names[i]).font(.caption.bold()).minimumScaleFactor(0.75).lineLimit(2)
                        }.frame(maxWidth:.infinity,minHeight:84).background(.white,in:RoundedRectangle(cornerRadius:12))
                            .overlay(RoundedRectangle(cornerRadius:12).stroke(section == i ? visionPurple : visionPurple.opacity(0.12),lineWidth:1.5))
                            .shadow(color:.black.opacity(0.09),radius:4,y:3)
                    }.buttonStyle(.plain)
                }
            }
        }
        HStack {
            Button { select(year-1) } label: { Image(systemName:"chevron.left").frame(width:44,height:44) }.disabled(year<=1900)
            Spacer()
            Text("My " + String(year) + " " + ["Vision","Goals","Progress","Highlights"][section]).font(.title2.bold())
            Spacer()
            Button { select(year+1) } label: { Image(systemName:"chevron.right").frame(width:44,height:44) }.disabled(year>=9999)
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
            Text(categories.isEmpty ? "What do you want to achieve?" : categories.joined(separator:"  •  ")).font(.headline.italic()).multilineTextAlignment(.center)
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
                    Text(goal.category).font(.caption.bold()).padding(.horizontal,8).padding(.vertical,3).background(visionPurple.opacity(0.09),in:Capsule())
                }
                Spacer()
                Text(done ? "Completed" : "In progress").font(.caption.bold()).foregroundStyle(visionGreen).padding(6).background(visionGreen.opacity(0.1),in:Capsule())
            }
            if goal.total > 1 { ProgressView(value:fraction).tint(visionGreen) }
            if let day = goal.due { Label(day,systemImage:"calendar").font(.subheadline) }
            HStack {
                if goal.metric == "Manual" {
                    Button {
                        var g = goal; g.finished = !done
                        if done && !g.milestones.isEmpty { g.checked.remove(g.milestones.last!) }
                        change(g)
                    } label: { Label(done ? "Reopen" : "Mark complete",systemImage:done ? "arrow.uturn.backward" : "checkmark.circle") }.buttonStyle(.borderedProminent)
                }
                if let details { Button("View Details",action:details).buttonStyle(.bordered) }
            }.font(.subheadline.bold())
        }.visionPanel()
    }
}
private struct VisionReport: View {
    let goals:[VisionGoal]
    let values:[String:Int]
    var body: some View {
        let done = goals.filter { $0.progress(values[$0.metric] ?? 0) >= $0.total }
        let ratio = Double(done.count)/Double(max(1,goals.count))
        VStack(alignment:.leading,spacing:18) {
            HStack(spacing:20) {
                ZStack {
                    Circle().stroke(visionInk.opacity(0.08),lineWidth:12)
                    Circle().trim(from:0,to:CGFloat(ratio)).stroke(visionGreen,style:StrokeStyle(lineWidth:12,lineCap:.round)).rotationEffect(.degrees(-90))
                    VStack { Text(ratio.formatted(.percent.precision(.fractionLength(0)))).font(.title.bold()); Text("Completed").font(.caption) }
                }.frame(width:125,height:125)
                VStack(alignment:.leading,spacing:12) {
                    Text("\(goals.count) total goals")
                    Text("\(goals.count-done.count) in progress")
                    Text("\(done.count) completed")
                }.font(.subheadline.bold())
            }
            Text("Category progress").font(.headline)
            ForEach(VisionGoal.categories,id:\.self) { c in
                let total = goals.filter { $0.category == c }.count
                let n = done.filter { $0.category == c }.count
                if total > 0 {
                    HStack { Label(c,systemImage:visionIcon(c)); Spacer(); Text("\(n) of \(total)") }
                    ProgressView(value:Double(n)/Double(total)).tint(visionGreen)
                }
            }
        }.visionPanel()
    }
}
