import AppIntents
import SwiftUI

/// Siri, Shortcuts, Spotlight and the Action button. "Hey Siri, today's verse in HolySteps" answers without opening
/// the app; the others open HolySteps straight to the right screen.
enum QuickRoute: Identifiable, Hashable {
    case prayerWalk, breathPrayer, faithCoach, sanctuary
    /// A screen from the search catalog, by its title (a tapped reminder opens it, as Android's open_route does).
    case feature(String)
    /// A guided routine from Coach.routines, by id (the Morning stretch nudge's "routine:wake_stretch").
    case routine(String)
    /// An invite link (holysteps://join?c=… or https://holysteps.org/join?c=…); nil when the link isn't valid.
    case invite(InviteInbox.Invite?)
    /// A HolySteps Link code opened from its link (holysteps://link#… or https://holysteps.org/link#…); nil when incomplete.
    case link(HSLink.Pairing?)
    /// A sermon opened from its link (holysteps.org/sermon/<id> or /s/sermon/<id>), by its library id.
    case sermon(String)
    /// A youth-group code from its link (holysteps.org/join#y=…): Teen Mode's content-only plan code.
    case youthCode(String)
    /// A Scripture Duel challenge opened from its link (holysteps.org/duel#d=CODE) or a typed code: the 12-character code.
    case duelChallenge(String)
    /// My Faith Family, opened from its link (holysteps.org/family#t=TOKEN): the token, or nil for a link without one.
    case faithFamily(String?)
    /// A step milestone's study card (a tapped milestone notification, "milestone:<id>"). Never for a teen.
    case stepMilestone(String)
    var id: String { "\(self)" }
}

@MainActor
private func open(_ route: QuickRoute) { TabRouter.shared.quick = route }

struct TodayVerseIntent: AppIntent {
    static let title: LocalizedStringResource = "Today's verse"
    static let description = IntentDescription("Hear today's Bible verse from HolySteps.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let v = DailyVerses.forDay()
        let es = I18n.shared.language == "es"
        let line = es ? "\(v.es) \(DailyVerses.spanishRef(v.ref))" : "\(v.text) \(v.ref)"
        return .result(dialog: "\(line)")
    }
}

/// "Start a walk": the plain walk, in words that suit every Faith in Fitness level and Wellness mode.
struct StartWalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a walk"
    static let description = IntentDescription("Open HolySteps ready to start a walk.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { open(.prayerWalk); return .result() }
}

/// Only said by name ("Start a prayer walk"); it opens the same walk screen, which follows Faith in Fitness.
struct StartPrayerWalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a prayer walk"
    static let description = IntentDescription("Open HolySteps ready to start a walk.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { open(.prayerWalk); return .result() }
}

struct BreathPrayerIntent: AppIntent {
    static let title: LocalizedStringResource = "Breath prayer"
    static let description = IntentDescription("Breathe and pray with gentle haptics.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { open(.breathPrayer); return .result() }
}

struct SanctuaryIntent: AppIntent {
    static let title: LocalizedStringResource = "Spatial Sanctuary"
    static let description = IntentDescription("Open a quiet place to pray, with sound all around you.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { open(.sanctuary); return .result() }
}

struct FaithCoachIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Faith Chat"
    static let description = IntentDescription("Ask about faith, prayer and scripture.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        open(.faithCoach)
        return .result()
    }
}

struct PrayIntent: AppIntent {
    static let title: LocalizedStringResource = "Pray"
    static let description = IntentDescription("Open your prayers in HolySteps.")
    static let openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { TabRouter.shared.open(tab: 1, faith: 0); return .result() }
}

struct HolyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TodayVerseIntent(), phrases: ["Today's verse in \(.applicationName)", "Read me a verse in \(.applicationName)"],
                    shortTitle: "Today's verse", systemImageName: "book")
        // The plain walk first, with the plain phrases; the prayer walk keeps only its own name (Faith in Fitness).
        AppShortcut(intent: StartWalkIntent(), phrases: ["Start a walk in \(.applicationName)", "Start a \(.applicationName) walk"],
                    shortTitle: "Start a walk", systemImageName: "figure.walk")
        AppShortcut(intent: StartPrayerWalkIntent(), phrases: ["Start a prayer walk in \(.applicationName)"],
                    shortTitle: "Prayer walk", systemImageName: "figure.walk")
        AppShortcut(intent: BreathPrayerIntent(), phrases: ["Breath prayer in \(.applicationName)", "Breathe with \(.applicationName)"],
                    shortTitle: "Breath prayer", systemImageName: "wind")
        AppShortcut(intent: SanctuaryIntent(), phrases: ["Open the sanctuary in \(.applicationName)"],
                    shortTitle: "Sanctuary", systemImageName: "headphones")
        AppShortcut(intent: FaithCoachIntent(), phrases: ["Open Faith Chat in \(.applicationName)", "Talk to my faith coach in \(.applicationName)"],
                    shortTitle: "Faith Chat", systemImageName: "bubble.left.and.text.bubble.right")
        AppShortcut(intent: PrayIntent(), phrases: ["Pray with \(.applicationName)", "Open my prayers in \(.applicationName)"],
                    shortTitle: "Pray", systemImageName: "heart")
    }
}

/// Shows the screen a shortcut asked for, over whatever tab is open.
struct QuickRouteScreen: View {
    let route: QuickRoute
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            if !TeenProfile.allows(route) { TeenNotHereView(reason: "community") } else {
            switch route {
            case .prayerWalk: WalkSetupView(prayer: true)
            case .breathPrayer: BreathPrayerView()
            case .faithCoach: FaithCoachView()
            case .sanctuary: SpatialSanctuaryView()
            case .invite(let i): JoinInviteView(invite: i)
            case .youthCode(let c): TeenYouthCodeView(initial: c)
            // Teens get the Teen Mode message (TeenGuard "DuelsView"): no challenges for 13-17 in this version.
            case .duelChallenge(let c): TeenGuard(screen: "DuelsView") { DuelChallengeScreen(code: c) }
            // Teens see "My groups" only: the token is ignored (no prompt, nothing stored).
            case .faithFamily(let t): FaithFamilyView(offerToken: TeenProfile.isTeen ? nil : t).toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left").font(.scaled(17, weight: .semibold)) }
                        .accessibilityLabel(tr("Back"))
                }
            }
            case .stepMilestone(let id): StepStudyCard(id: id)
            case .link(let p): CycleLockGate { LinkFromURLView(pairing: p) }   // it sends cycle data: the Cycle lock applies
            case .sermon(let id):
                Group {
                    if let s = SermonLibrary.sermon(id) { SermonPlayerView(sermon: s).toolbar(.hidden, for: .navigationBar) }
                }
            case .routine(let id):
                Group {
                    if let r = Coach.routines.first(where: { $0.id == id }) {
                        RoutinePlayerView(routine: r)
                            // The morning nudge's own routine: opening it (same as Android) counts as taken up.
                            .onAppear { if id == MorningStretch.routineId { MorningStretch.opened() } }
                    }
                }
            case .feature(let title):
                Group {
                    if let f = AppFeature.all(gender: store.gender).first(where: { $0.title == AppFeature.renamed(title) }) {
                        switch f.target {
                        case .view(let make): make()
                        case .sleep: SleepView()
                        case .tab: EmptyView()
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "chevron.left").font(.scaled(17, weight: .semibold)) }
                            .accessibilityLabel(tr("Back"))
                    }
                }
            }
            }
        }
        // This screen covers the tab bar's chip: an ambient sound still shows here, with Stop.
        .safeAreaInset(edge: .bottom, spacing: 0) { AmbientChip() }
        .onAppear {
            // The activity timeline (AppTelemetry): a screen key for where this opened, masked in the health area.
            switch route {
            case .prayerWalk: AppTelemetry.screen("walk")
            case .breathPrayer: AppTelemetry.screen("breathe")
            case .faithCoach: AppTelemetry.screen("faith")
            case .sanctuary: AppTelemetry.screen("sanctuary")
            case .feature(let title): AppTelemetry.screen(title: title)
            case .routine: AppTelemetry.screen("workout")
            case .invite: AppTelemetry.screen("community")
            case .link: AppTelemetry.screen("link_computer")
            case .sermon: AppTelemetry.screen("sermon")
            case .youthCode: AppTelemetry.screen("teen_youth_code")
            case .duelChallenge: if !TeenProfile.isTeen { AppTelemetry.screen("duel_challenge") }
            case .faithFamily: AppTelemetry.screen("community")
            case .stepMilestone: AppTelemetry.screen("walk")
            }
        }
    }
}
