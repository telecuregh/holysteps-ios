import SwiftUI
import PhotosUI
import ImageIO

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
    static let categories = ["Personal","Faith","Health","Family","Career","Finances","Relationships"]
    static let metrics = ["Manual","Steps","Workout days","Bible reading days","Prayer days","Journal days"]
    var total: Int { metric == "Manual" ? max(1, milestones.count) : max(1, target) }
    func progress(_ recorded: Int) -> Int {
        if metric != "Manual" { return max(0, recorded) }
        return finished ? total : checked.intersection(milestones).count
    }
    func nextYear() -> Self {
        var copy = self
        copy.year += 1
        copy.origin = id
        copy.id = UUID()
        copy.memory = ""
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
                "Bible reading days": store.readDays.filter(valid).count,
                "Prayer days": store.prayerDays.filter(valid).count,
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
                        Text(name + "one small step for today could be “" + next + "”.").foregroundStyle(HS.textMuted)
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
                    Button { edit = VisionGoal(year: year) } label: { Label("Add a vision", systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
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
                ProgressView(value: min(1, Double(progress)/Double(goal.total))).tint(done ? .green : HS.gold)
                Text("\(progress) / \(goal.total) · " + (goal.metric == "Manual" ? "Milestones" : goal.metric) + (done ? " · Achieved!" : "")).font(.subheadline.bold())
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
                if done && goal.memory.isEmpty { Button("Write a memory or testimony") { edit = goal } }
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
    @State private var lines = ""
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("My vision for " + String(goal.year)) {
                    TextField("What would you like to achieve?", text: $goal.title, axis: .vertical)
                    Picker("Category", selection: $goal.category) { ForEach(VisionGoal.categories, id: \.self) { Text($0) } }
                    TextField("Scripture, affirmation, prayer or inspiration", text: $goal.inspiration, axis: .vertical)
                    if let data = goal.photo, let img = UIImage(data: data) { Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 150) }
                    PhotosPicker(selection: $photo, matching: .images) { Label(busy ? "Preparing photo…" : "Choose photo", systemImage: "photo") }
                    if goal.photo != nil { Button("Remove photo") { photo = nil; goal.photo = nil } }
                }
                Section("Track progress") {
                    Picker("Measure", selection: $goal.metric) { ForEach(VisionGoal.metrics, id: \.self) { Text($0) } }
                    if goal.metric != "Manual" {
                        TextField("Target", value: $goal.target, format: .number).keyboardType(.numberPad)
                        Text("Counts recorded activity in this calendar year. Milestones are extra reminders.").font(.footnote)
                    }
                    TextField("One milestone per line", text: $lines, axis: .vertical).lineLimit(3...10)
                }
                Section("Memories & testimony") { TextField("What helped you get here?", text: $goal.memory, axis: .vertical) }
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
                    }.disabled(busy || goal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (goal.metric != "Manual" && !(1...100000000).contains(goal.target)))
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
