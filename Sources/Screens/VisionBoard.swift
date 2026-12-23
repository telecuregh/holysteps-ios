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
                        let next = goal.milestones.first { !goal.checked.contains($0) } ?? goal.title
                        Text(name + (goal.route.map { $0.action(goal.target,year:goal.year,today:Date()) } ?? ("Next step · " + next))).foregroundStyle(HS.textMuted)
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
                reflection = book.reflections[year] ?? ""
                showing = true
            } else { error = "Your board is unavailable. Unlock this phone and try again." }
        } label: { summary(current) }.buttonStyle(.plain)
        .onAppear { load() }
        .fullScreenCover(isPresented: $showing) { board }
        .alert("Vision Board", isPresented: Binding(get: { !showing && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
    }

    private var board: some View {
        let goals = book.goals.filter { $0.year == year }
        let values = counts(year)
        return NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    HStack {
                        Button { select(year-1) } label: { Image(systemName: "chevron.left").frame(width: 44,height: 44) }.disabled(year <= 1900).accessibilityLabel("Previous year")
                        Spacer()
                        Button("This year") { select(current) }
                        Spacer()
                        Button { select(year+1) } label: { Image(systemName: "chevron.right").frame(width: 44,height: 44) }.disabled(year >= 9999).accessibilityLabel("Next year")
                    }
                    summary(year)
                    Button { edit = VisionGoal.guided(year) } label: { Label("Add a vision", systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                    ForEach(goals) { goal in tile(goal, goal.progress(values[goal.metric] ?? 0)) }
                    if !goals.isEmpty || book.reflections[year] != nil {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(String(year) + " reflection").font(.headline)
                                TextField("What changed in you this year?", text: $reflection, axis: .vertical).lineLimit(3...9).textFieldStyle(.roundedBorder)
                                Button("Save reflection") { var b = book; b.reflections[year] = reflection; save(b) }
                                    .disabled(reflection == (book.reflections[year] ?? ""))
                            }.foregroundStyle(HS.text)
                        }
                    }
                }.frame(maxWidth: 680).padding().frame(maxWidth: .infinity)
            }.background(HSBackground()).navigationTitle("My Vision Board").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { if saveReflection() { showing = false } } } }
            .sheet(item: $edit) { goal in
                VisionEditor(goal: goal) { updated in
                    var b = book
                    if let index = b.goals.firstIndex(where: { $0.id == updated.id }) { b.goals[index] = updated }
                    else { b.goals.append(updated) }
                    if save(b) { edit = nil; return true }
                    return false
                }
            }
            .alert("Delete this vision?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { goal in
                Button("Delete", role: .destructive) { var b = book; b.goals.removeAll { $0.id == goal.id }; save(b) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Vision Board", isPresented: Binding(get: { edit == nil && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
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

    private func tile(_ goal: VisionGoal, _ progress: Int) -> some View {
        let done = progress >= goal.total
        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                if let data = goal.photo, let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 15))
                }
                HStack {
                    Text(goal.category.uppercased()).font(.caption.bold()).tracking(1.5).foregroundStyle(HS.gold)
                    Spacer()
                    Button("Edit") { edit = goal }
                    Button(role: .destructive) { remove = goal } label: { Image(systemName: "trash") }.accessibilityLabel("Delete vision")
                }
                Text(goal.title).font(.title3.bold())
                if !goal.inspiration.isEmpty { Text(goal.inspiration).italic().foregroundStyle(HS.textMuted) }
                ProgressView(value: min(1, Double(progress)/Double(goal.total))).tint(done ? .green : HS.gold).animation(.easeOut(duration:0.35),value:progress)
                Text("\(progress) / \(goal.total) · " + goal.measure + (done ? " · Achieved!" : "")).font(.subheadline.bold())
                if let route = goal.route { VisionGuide(goal:goal,route:route,update:update) }
                ForEach(goal.milestones, id: \.self) { m in
                    Button {
                        var g = goal
                        if !g.checked.insert(m).inserted { g.checked.remove(m) }
                        g.finished = false
                        update(g)
                    } label: {
                        Label(m, systemImage: goal.checked.contains(m) ? "checkmark.circle.fill" : "circle").frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
                if goal.metric == "Manual" && goal.milestones.isEmpty {
                    Button(done ? "Reopen vision" : "Mark achieved") { var g = goal; g.finished.toggle(); update(g) }.buttonStyle(.bordered)
                }
                if !goal.memory.isEmpty { Text("My story").bold(); Text(goal.memory) }
                if done && goal.memory.isEmpty { Button("Remember this moment") { edit = goal } }
                if !done && goal.year < 9999 {
                    let copied = book.goals.contains { $0.origin == goal.id }
                    Button((copied ? "Carried to " : "Carry forward to ") + String(goal.year+1)) {
                        var b = book; b.goals.append(goal.nextYear()); save(b)
                    }.disabled(copied)
                }
            }.foregroundStyle(HS.text)
        }
    }
}

private struct VisionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var goal: VisionGoal
    let onSave: (VisionGoal) -> Bool
    private var validRoute: Bool {
        guard let r = goal.route else {return true}
        return (1...100000000).contains(goal.target) && (0...goal.target).contains(r.start) && r.amount <= goal.target
    }
    @State private var lines = ""
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("My vision for " + String(goal.year)) {
                    TextField("What would you like to achieve?", text: $goal.title, axis: .vertical)
                    if let route = goal.route {
                        Picker("Measure",selection:Binding(get:{route.unit},set:{goal.route?.unit = $0})) {
                            ForEach(VisionRoute.units,id: \.self) { Text($0.capitalized).tag($0) }
                        }.disabled(!route.entries.isEmpty)
                        LabeledContent("Target") { TextField("Target",value:$goal.target,format:.number).multilineTextAlignment(.trailing).keyboardType(.numberPad) }
                        Picker("Finish by",selection:Binding(get:{route.month},set:{goal.route?.month = $0})) {
                            ForEach(1...12,id: \.self) { m in Text(VisionRoute.calendar.monthSymbols[m-1]).tag(m) }
                        }
                        LabeledContent("Starting amount") {
                            TextField("Already done",value:Binding(get:{route.start},set:{goal.route?.start = $0}),format:.number).multilineTextAlignment(.trailing).keyboardType(.numberPad)
                        }
                        if !validRoute { Text("Use a positive target up to 100 million and a starting amount within your goal.").font(.footnote) }
                        else { Text(route.action(goal.target,year:goal.year,today:Date())).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                DisclosureGroup("Personalize your goal") {
                    Picker("Category", selection: $goal.category) { ForEach(VisionGoal.categories, id: \.self) { Text($0) } }
                    TextField("Why this matters to me", text: $goal.inspiration, axis: .vertical)
                    if let data = goal.photo, let img = UIImage(data: data) { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 150) }
                    PhotosPicker(selection: $photo, matching: .images) { Label(busy ? "Preparing photo…" : "Choose photo", systemImage: "photo") }
                    if goal.photo != nil { Button("Remove photo") { photo = nil; goal.photo = nil } }
                    if goal.route?.entries.isEmpty != false {
                        Picker("Tracking", selection:Binding(get:{goal.metric},set:{ newValue in
                            goal.metric = newValue
                            goal.route = newValue == "Roadmap" ? VisionRoute() : nil
                        })) { ForEach(VisionGoal.metrics,id: \.self) { Text($0).tag($0) } }
                    }
                    if goal.route == nil && goal.metric != "Manual" {
                        TextField("Target",value:$goal.target,format:.number).keyboardType(.numberPad)
                    }
                    TextField("Optional steps, one per line",text:$lines,axis:.vertical).lineLimit(2...10)
                    TextField("What helped you get here?",text:$goal.memory,axis:.vertical)
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }.onAppear { lines = goal.milestones.joined(separator: "\n") }
            .navigationTitle("My vision").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        goal.title = goal.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        var seen = Set<String>()
                        goal.milestones = lines.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
                        goal.checked.formIntersection(goal.milestones)
                        if !goal.milestones.isEmpty || goal.metric != "Manual" { goal.finished = false }
                        if !onSave(goal) { error = "Unable to save. Try a smaller photo." }
                    }.disabled(!validRoute || busy || goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (goal.metric != "Manual" && !(1...100000000).contains(goal.target)))
                }
            }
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
