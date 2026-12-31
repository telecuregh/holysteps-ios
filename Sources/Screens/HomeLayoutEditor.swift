import SwiftUI

enum HomeBlock: String, CaseIterable, Identifiable {
    case shortcuts, plan, week, verse, wellness, devotion, bible, prayer, walk, fitness, journal, sleep, checkIn, rings, season
    var id: String { rawValue }
    static let defaults: [HomeBlock] = [.shortcuts, .plan, .week]
    var title: String {
        switch self {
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
    static func available(_ faith: Bool) -> [HomeBlock] {
        allCases.filter { faith || ![HomeBlock.verse, .devotion, .bible, .prayer, .season].contains($0) }
    }
    static func read(_ raw: String, faith: Bool) -> [HomeBlock] {
        let allowed = Set(available(faith))
        var seen = Set<HomeBlock>()
        let items = raw.split(separator: ",").compactMap { HomeBlock(rawValue: String($0)) }
            .filter { allowed.contains($0) && seen.insert($0).inserted }
        return items.isEmpty ? defaults : items
    }
}

struct EditHomeButton: View {
    let faith: Bool
    let focused: Bool

    init(faith: Bool, focused: Bool = false) {
        self.faith = faith
        self.focused = focused
    }

    @SealedStorage("homeLayout.faith") private var faithLayout = ""
    @SealedStorage("homeLayout.wellness") private var wellnessLayout = ""
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            Label(homeLabel("Edit Home"), systemImage: "slider.horizontal.3")
                .font(.hs(15, .semibold)).frame(maxWidth: .infinity, minHeight: 44)
        }.foregroundStyle(HS.gold)
        .accessibilityIdentifier("edit-home")
        .sheet(isPresented: $editing) {
            HomeLayoutEditor(faith: faith, focused: focused,
                initial: HomeBlock.read(faith ? faithLayout : wellnessLayout, faith: faith)) { items in
                let value = items.map(\.rawValue).joined(separator: ",")
                if faith { faithLayout = value } else { wellnessLayout = value }
            }
        }
    }
}

private struct HomeLayoutEditor: View {
    @Environment(\.dismiss) private var dismiss
    let faith: Bool
    let focused: Bool
    let save: ([HomeBlock]) -> Void
    @State private var shown: [HomeBlock]

    init(faith: Bool, focused: Bool, initial: [HomeBlock], save: @escaping ([HomeBlock]) -> Void) {
        self.faith = faith
        self.focused = focused
        self.save = save
        _shown = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if focused { Text(homeLabel("Choose All tabs in Profile to see Home.")) }
                    Text(homeLabel("Choose and reorder your cards."))
                    if shown.allSatisfy({ [HomeBlock.shortcuts, .rings, .season].contains($0) }) {
                        Text(homeLabel("These cards can be hidden until there’s activity or a seasonal walk."))
                    } else if faith { Text(homeLabel("Seasonal walks appear when available.")) }
                }
                Section(homeLabel("On Home")) {
                    ForEach(shown) { item in
                        HStack {
                            Button { shown.removeAll { $0 == item } } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                    .frame(width: 44, height: 44)
                            }.buttonStyle(.borderless).disabled(shown.count == 1)
                                .accessibilityLabel(Text(homeLabel("Remove") + " " + homeLabel(item.title)))
                            Text(homeLabel(item.title))
                        }
                    }.onMove { shown.move(fromOffsets: $0, toOffset: $1) }
                }
                Section(homeLabel("Add to Home")) {
                    ForEach(HomeBlock.available(faith).filter { !shown.contains($0) }) { item in
                        Button { shown.append(item) } label: {
                            Label(homeLabel(item.title), systemImage: "plus.circle.fill").frame(minHeight: 44)
                        }.buttonStyle(.borderless)
                    }
                }
                Button(homeLabel("Restore defaults")) { shown = HomeBlock.defaults }
                    .buttonStyle(.borderless)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(homeLabel("Edit Home")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(homeLabel("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(homeLabel("Save")) { save(shown); dismiss() } }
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
        case "Edit Home": return localized("Startseite bearbeiten", "Editar inicio", "Modifica Home")
        case "Choose All tabs in Profile to see Home.": return localized("Wähle im Profil „Alle Tabs“, um die Startseite zu sehen.", "Elige Todas las pestañas en Perfil para ver Inicio.", "Scegli Tutte le schede nel Profilo per vedere la Home.")
        case "Choose and reorder your cards.": return localized("Wähle deine Karten und ihre Reihenfolge.", "Elige y ordena tus tarjetas.", "Scegli e riordina le schede.")
        case "Seasonal walks appear when available.": return localized("Saisonale Spaziergänge erscheinen, wenn sie verfügbar sind.", "Las caminatas de temporada aparecen cuando están disponibles.", "Le camminate stagionali appaiono quando disponibili.")
        case "On Home": return localized("Auf der Startseite", "En Inicio", "Nella Home")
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
