import SwiftUI

enum HomeBlock: String, CaseIterable, Identifiable {
    case progress, vision, shortcuts, plan, week, verse, wellness, devotion, bible, prayer, walk, fitness, journal, sleep, checkIn, rings, season
    var id: String { rawValue }
    static let defaults: [HomeBlock] = [.progress, .vision]
    static let primary = defaults + [.shortcuts]
    private static let version = "v2:"

    var title: String {
        switch self {
        case .progress: return "Today’s progress"
        case .vision: return "Vision Board"
        case .shortcuts: return "Your usual"
        case .plan: return "Your day so far"
        case .week: return "This week"
        case .verse: return "Today's Verse"
        case .wellness: return "Wellness"
        case .devotion: return "Devotional"
        case .bible: return "Bible"
        case .prayer: return "Prayer list"
        case .walk: return "Start a walk"
        case .fitness: return "Fitness"
        case .journal: return "Journal"
        case .sleep: return "Sleep"
        case .checkIn: return "Check in"
        case .rings: return "Progress rings"
        case .season: return "Seasonal walk"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .progress: return "chart.bar"
        case .vision: return "rectangle.split.2x1"
        case .shortcuts: return "square.grid.2x2"
        default: return "square.stack.3d.up"
        }
    }

    static func available(_ faith: Bool) -> [HomeBlock] {
        allCases.filter { faith || ![HomeBlock.verse, .devotion, .bible, .prayer, .season].contains($0) }
    }

    private static func parse(_ raw: String, faith: Bool) -> [HomeBlock] {
        let allowed = Set(available(faith))
        let ids = raw.hasPrefix(version) ? String(raw.dropFirst(version.count)) : raw
        var seen = Set<HomeBlock>()
        return ids.split(separator: ",").compactMap { HomeBlock(rawValue: String($0)) }
            .filter { allowed.contains($0) && seen.insert($0).inserted }
    }

    static func read(_ raw: String, faith: Bool) -> [HomeBlock] {
        let items = parse(raw, faith: faith)
        return items.isEmpty ? defaults : items
    }

    // Preserve custom order and an explicit opt-out on upgrade. Newly saved layouts
    // are versioned so no section returns after the user has switched it off.
    static func layout(_ raw: String, faith: Bool,
                       legacyPinned: Bool? = UserDefaults.hs.object(forKey: "visionShortcutPinned") as? Bool) -> [HomeBlock] {
        if raw.hasPrefix(version) { return read(raw, faith: faith) }
        let initial: [HomeBlock] = legacyPinned == false ? [.progress] : defaults
        return initial + parse(raw, faith: faith).filter { !defaults.contains($0) }
    }

    static func encode(_ items: [HomeBlock]) -> String {
        version + items.map(\.rawValue).joined(separator: ",")
    }

    static func move(_ items: [HomeBlock], index: Int, delta: Int) -> [HomeBlock] {
        let target = index + delta
        guard items.indices.contains(index), items.indices.contains(target) else { return items }
        var ordered = items
        let item = ordered.remove(at: index)
        ordered.insert(item, at: target)
        return ordered
    }
}

enum HomeMetric: String, CaseIterable {
    case fitness, faith, wellness, cycle

    static func read(_ raw: String, includeCycle: Bool = true) -> Set<HomeMetric> {
        let ids = raw.components(separatedBy: ",")
        var saved = Set(ids.compactMap { HomeMetric(rawValue: $0) })
        if saved.isEmpty { return HomeProgressVisibility.applicable(focus: 0, cycleAvailable: includeCycle) }
        if ids.contains("autoCycle") && includeCycle { saved.insert(.cycle) }
        return saved
    }

    // Until changed explicitly, Cycle follows tracking status even when other metrics are edited.
    static func toggle(_ raw: String, metric: HomeMetric, enabled: Bool, includeCycle: Bool) -> String {
        let auto = metric != .cycle && (raw.isEmpty || raw.components(separatedBy: ",").contains("autoCycle"))
        var metrics = read(raw, includeCycle: includeCycle)
        if enabled { metrics.insert(metric) } else { metrics.remove(metric) }
        var ids = allCases.filter { metrics.contains($0) }.map(\.rawValue)
        if auto && metrics.contains(where: { $0 != .cycle }) {
            ids.removeAll { $0 == HomeMetric.cycle.rawValue }
            ids.append("autoCycle")
        }
        return ids.joined(separator: ",")
    }

    fileprivate func details(faith: Bool) -> (title: String, symbol: String, tint: Color) {
        switch self {
        case .fitness: return ("Fitness", "shoeprints.fill", Color(hex: HS.isLight ? 0x00755E : 0x75DEBD))
        case .faith: return faith ? ("Faith", "book", HS.gold) : ("Mind", "leaf", HS.gold)
        case .wellness: return ("Wellness", "heart.text.square", Color(hex: HS.isLight ? 0x5647B5 : 0xBBB3FF))
        case .cycle: return ("Cycle", "calendar.badge.clock", Color(hex: HS.isLight ? 0xAD3156 : 0xFFA8BA))
        }
    }
}

struct EditHomeButton: View {
    let faith: Bool
    let focus: Int
    let lifeStage: String
    @EnvironmentObject private var store: AppStore
    @SealedStorage("homeLayout.faith") private var faithLayout = ""
    @SealedStorage("homeLayout.wellness") private var wellnessLayout = ""
    @SealedStorage("homeMetrics.faith") private var faithMetrics = ""
    @SealedStorage("homeMetrics.wellness") private var wellnessMetrics = ""
    @SealedStorage("homeGoal.faith") private var faithGoal = ""
    @SealedStorage("homeGoal.wellness") private var wellnessGoal = ""

    init(faith: Bool, focus: Int, lifeStage: String) {
        self.faith = faith
        self.focus = focus
        self.lifeStage = lifeStage
    }

    var body: some View {
        // Use Profile's existing navigation stack, keeping the destination independent
        // of the settings row's lifetime and other sheets presented by Profile.
        NavigationLink {
            let available = HomeProgressVisibility.cycleAvailable(gender: store.gender, lifeStage: lifeStage)
            let applicable = HomeProgressVisibility.applicable(focus: focus, cycleAvailable: available)
            HomeLayoutEditor(
                faith: faith, applicable: applicable, cycleDefault: HomeProgressVisibility.cycleDefault(store: store),
                initial: HomeBlock.layout(faith ? faithLayout : wellnessLayout, faith: faith),
                metrics: faith ? faithMetrics : wellnessMetrics,
                goal: faith ? faithGoal : wellnessGoal
            ) { items, metrics, goal in
                guard !PhoneProfiles.switching else { return }
                if faith {
                    faithLayout = HomeBlock.encode(items)
                    faithMetrics = metrics
                    faithGoal = goal
                } else {
                    wellnessLayout = HomeBlock.encode(items)
                    wellnessMetrics = metrics
                    wellnessGoal = goal
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        } label: {
            SettingsRow(symbol: "slider.horizontal.3", title: homeLabel("Edit Home"),
                        value: homeLabel("Progress, Vision Board and shortcuts"), hex: HS.goldEdgeHex)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(homeLabel("Edit Home")))
        .accessibilityIdentifier("edit-home")
    }
}

private struct HomeLayoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    let faith: Bool
    let applicable: Set<HomeMetric>
    let cycleDefault: Bool
    let save: ([HomeBlock], String, String) -> Void
    @State private var shown: [HomeBlock]
    @State private var metrics: String
    @State private var goal: String
    @State private var expanded = false

    init(faith: Bool, applicable: Set<HomeMetric>, cycleDefault: Bool,
         initial: [HomeBlock], metrics: String, goal: String, save: @escaping ([HomeBlock], String, String) -> Void) {
        self.faith = faith
        self.applicable = applicable
        self.cycleDefault = cycleDefault
        self.save = save
        _shown = State(initialValue: initial)
        _metrics = State(initialValue: metrics)
        _goal = State(initialValue: goal)
    }

    private var rows: [HomeBlock] { shown + HomeBlock.primary.filter { !shown.contains($0) } }
    private var extras: [HomeBlock] {
        HomeBlock.available(faith).filter { !shown.contains($0) && !HomeBlock.primary.contains($0) }
    }
    private var enabled: Set<HomeMetric> {
        HomeMetric.read(metrics, includeCycle: cycleDefault).intersection(applicable)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    group("Home sections") {
                        ForEach(rows) { item in
                            if item != rows.first { Divider() }
                            sectionRow(item)
                        }
                    }
                    if shown.allSatisfy({ [HomeBlock.shortcuts, .rings, .season].contains($0) }) {
                        Text(homeLabel("These cards can be hidden until there’s activity or a seasonal walk."))
                            .foregroundStyle(HS.textMuted).font(.hs(13)).padding(.top, 8)
                    }
                    if shown.contains(.progress) { progress }
                    if shown.contains(.vision) {
                        group(HomeBlock.vision.title) {
                            VisionFeaturedGoalPicker(selected: $goal).frame(minHeight: 56)
                        }
                    }
                    otherCards
                    Button {
                        shown = HomeBlock.defaults
                        metrics = ""
                        goal = ""
                        expanded = false
                    } label: {
                        Text(homeLabel("Restore defaults")).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("edit-home-restore")
                }
            }
            Button {
                save(shown, metrics, goal)
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    Text(homeLabel("Save changes"))
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                }
                .padding(.horizontal).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 50)
                .font(.hs(15, .bold)).foregroundStyle(HS.onGold).background(GoldSatin(shape: Capsule()))
            }
            .accessibilityLabel(Text(homeLabel("Save changes")))
            .accessibilityIdentifier("edit-home-save")
            .padding(.vertical, 6)
        }
        .padding(.horizontal, 18).frame(maxWidth: 560)
        .buttonStyle(.plain).foregroundStyle(HS.text).font(.hs(14, .medium))
        .frame(maxWidth: .infinity).background(HS.bgMid.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").accessibilityHidden(true)
                    Text(homeLabel("Settings"))
                }.frame(minHeight: 44).foregroundStyle(HS.gold).contentShape(Rectangle())
            }.accessibilityIdentifier("edit-home-back")
            Text(homeLabel("Edit Home")).font(.custom("Fraunces-SemiBold", size: 32))
                .accessibilityAddTraits(.isHeader)
            Text(homeLabel("Choose what you see and move it up or down."))
                .font(.hs(14)).foregroundStyle(HS.textMuted)
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(homeLabel(title)).font(.hs(14, .semibold)).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content)
                .frame(maxWidth: .infinity).padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 20).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(HS.text.opacity(0.09), lineWidth: 1)
                    .allowsHitTesting(false))
        }.padding(.top, 18)
    }

    private func rowLabel(_ title: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.hs(16)).foregroundStyle(tint).frame(width: 19)
            Text(homeLabel(title)).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8).accessibilityHidden(true)
    }

    private func sectionRow(_ item: HomeBlock) -> some View {
        let active = shown.contains(item)
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            rowLabel(item.title, item.symbol, HS.gold)
            HStack(spacing: 0) {
                moveButton(item, -1)
                moveButton(item, 1)
                Toggle(homeLabel(item.title), isOn: Binding(
                    get: { shown.contains(item) },
                    set: { on in
                        if on { shown.append(item) }
                        else { shown.removeAll { $0 == item } }
                    }))
                    .labelsHidden().tint(HS.goldButton)
                    .disabled(active && shown.count == 1)
                    .accessibilityLabel(Text(homeLabel(item.title)))
                    .accessibilityIdentifier("home-section-" + item.id)
            }
        }.frame(minHeight: 50)
    }

    private func moveButton(_ item: HomeBlock, _ delta: Int) -> some View {
        let index = shown.firstIndex(of: item)
        let canMove = index.map { shown.indices.contains($0 + delta) } ?? false
        let title = homeLabel(delta < 0 ? "Move up" : "Move down") + " " + homeLabel(item.title)
        return Button {
            guard let index else { return }
            shown = HomeBlock.move(shown, index: index, delta: delta)
        } label: {
            Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
                .font(.hs(13, .semibold)).foregroundStyle(HS.gold.opacity(canMove ? 1 : 0.3))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.disabled(!canMove).accessibilityLabel(Text(title))
    }

    private var progress: some View {
        let items = HomeMetric.allCases.filter { applicable.contains($0) }
        return group(HomeBlock.progress.title) {
            ForEach(items, id: \.self) { item in
                let detail = item.details(faith: faith)
                if item != items.first { Divider() }
                HStack(spacing: 10) {
                    rowLabel(detail.title, detail.symbol, detail.tint)
                    Toggle(homeLabel(detail.title), isOn: Binding(
                        get: { enabled.contains(item) },
                        set: { metrics = HomeMetric.toggle(metrics, metric: item, enabled: $0, includeCycle: cycleDefault) }
                    ))
                    .labelsHidden().tint(HS.goldButton)
                    .disabled(enabled.contains(item) && enabled.count == 1)
                    .accessibilityLabel(Text(homeLabel(detail.title)))
                    .accessibilityIdentifier("home-metric-" + item.rawValue)
                }.frame(minHeight: 50)
            }
        }
    }

    @ViewBuilder private var otherCards: some View {
        if !extras.isEmpty {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Text(homeLabel("Add to Home"))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }.foregroundStyle(HS.textMuted).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            if expanded {
                ForEach(extras) { item in
                    Button { shown.append(item) } label: {
                        Label(homeLabel(item.title), systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                }
            }
        }
    }
}

private func homeLabel(_ key: String) -> String {
    func localized(_ de: String, _ es: String, _ it: String) -> String {
        switch I18n.shared.language.components(separatedBy: "-")[0] {
        case "de": return de
        case "es": return es
        case "it": return it
        default: return tr(key)
        }
    }
    switch key {
        case "These cards can be hidden until there’s activity or a seasonal walk.": return localized("Diese Karten können bis zu einer Aktivität oder einem saisonalen Spaziergang ausgeblendet bleiben.", "Estas tarjetas pueden quedar ocultas hasta que haya actividad o una caminata de temporada.", "Queste schede possono restare nascoste fino a quando non ci sono attività o una camminata stagionale.")
        case "Progress, Vision Board and shortcuts": return localized("Fortschritt, Vision Board und Kurzbefehle", "Progreso, tablero de metas y accesos directos", "Progressi, bacheca degli obiettivi e scorciatoie")
        case "Choose what you see and move it up or down.": return localized("Wähle aus, was du siehst, und ändere die Reihenfolge.", "Elige qué ver y muévelo hacia arriba o abajo.", "Scegli cosa vedere e spostalo in alto o in basso.")
        case "Home sections": return localized("Bereiche der Startseite", "Secciones de inicio", "Sezioni della Home")
        case "Save changes": return localized("Änderungen speichern", "Guardar cambios", "Salva modifiche")
        case "Edit Home": return localized("Startseite bearbeiten", "Editar inicio", "Modifica Home")
        case "Move up": return localized("Nach oben", "Subir", "Sposta su")
        case "Move down": return localized("Nach unten", "Bajar", "Sposta giù")
        case "Add to Home": return localized("Zur Startseite hinzufügen", "Agregar a Inicio", "Aggiungi alla Home")
        case "Restore defaults": return localized("Standard wiederherstellen", "Restaurar valores predeterminados", "Ripristina impostazioni iniziali")
        case "Progress rings": return localized("Fortschrittsringe", "Anillos de progreso", "Anelli dei progressi")
        case "Seasonal walk": return localized("Saisonaler Spaziergang", "Caminata de temporada", "Camminata stagionale")
        case "Your usual": return localized("Häufig genutzt", "Lo que más usas", "Le tue attività abituali")
        case "Your day so far": return localized("Dein Tag bisher", "Tu día hasta ahora", "La tua giornata finora")
        default: return tr(key)
    }
}
