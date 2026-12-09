import SwiftUI
import MapKit
import CoreLocation

// ═════════════════════════════════════════════════════════════════════════════
// Home-safe sharing (owner decision D1). A walk picture with its route, shared with no private zone, can give home
// away: people who see several of them can fit a circle through the visible ends (WalkPrivacyTests' attack test).
// So the first such share offers a Home zone, placed where the person's walks most often start (worked out here on
// the phone from walks.json; nothing is looked up or sent), and a share with no zone at all needs an explicit
// "Share anyway". When two or more walks start within 150 m of each other, the app suggests the zone by itself.
// The saved zone's center is moved a random 30–55% of its size (WalkPrivacy.newZone), so it never marks the spot.
// ═════════════════════════════════════════════════════════════════════════════

/// Why the Home zone sheet is open.
struct HomeZoneAsk: Identifiable {
    enum Mode { case noZones, offer, suggestion }
    let id = UUID()
    let mode: Mode
    /// Where to center when there's no suggestion (this walk's first point).
    var fallback: RoutePoint?
    /// The walk shown on the map (owner only).
    var preview: [RoutePoint] = []
}

enum HomeZoneChoice { case added, shareAnyway, notNow, cancel }

/// The suggestion from this phone's own walks (WalkPrivacy.homeSuggestion), or nil when there are none.
@MainActor
enum HomeZoneSuggestion {
    static func current(_ settings: MapPrivacySettings) -> (lat: Double, lon: Double, count: Int)? {
        WalkPrivacy.homeSuggestion(starts: WalkPrivacy.walkStarts(WalkStore.shared.walks), zones: settings.zones)
    }
}

/// "Most of your walks start near the same place. Hide it?" (shown on the share sheet and in Map privacy).
struct HomeZoneSuggestionCard: View {
    let count: Int
    let onAdd: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "house").foregroundStyle(HS.gold).accessibilityHidden(true)
                T("Hide where your walks start").font(.hs(14, .bold)).foregroundStyle(HS.text)
            }
            D(tr("{0} of your walks start near the same place. Add a Home zone there, and nothing inside it is ever shown.")
                .replacingOccurrences(of: "{0}", with: "\(count)"))
                .font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            Button(action: onAdd) {
                T("Add a Home zone").font(.hs(13, .bold)).foregroundStyle(HS.onGold)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(Capsule().fill(HS.goldButton))
            }
            .buttonStyle(.plain)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
    }
}

/// The Home zone offer: a map centered on where the walks usually start (long-press to move it), a size, and
/// "Hide this area". With no zone at all it also offers "Share anyway"; as a one-time offer, "Not now".
struct HomeZoneSheet: View {
    let ask: HomeZoneAsk
    let onDone: (HomeZoneChoice) -> Void
    @ObservedObject private var privacy = MapPrivacyStore.shared
    @State private var picked: CLLocationCoordinate2D?
    @State private var suggested = 0
    @State private var radius = WalkPrivacy.defaultHomeZoneM
    @State private var locating = false
    @State private var note = ""

    private var unit: DistanceUnit { DistanceUnit.current }

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        T("Hide where your walks start").font(.hs(22, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T(intro).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        if suggested >= WalkPrivacy.clusterMinWalks {
                            D(tr("{0} of your walks start near here. Long-press the map to move it.").replacingOccurrences(of: "{0}", with: "\(suggested)"))
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        } else {
                            T("Long-press the map to move it.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        if let c = picked {
                            WalkMapView(route: ask.preview, follow: false,
                                        zones: [PrivateZone(id: "preview", kind: .home, lat: c.latitude, lon: c.longitude, radiusM: radius)],
                                        onLongPress: { picked = $0 }, showStart: false, focus: c, marker: c)
                                .frame(height: 280).clipShape(RoundedRectangle(cornerRadius: 16))
                                .accessibilityLabel(tr("Map for choosing a private zone"))
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                T("There's no walk with a GPS route to center on yet.").font(.hs(13)).foregroundStyle(HS.textMuted)
                                Button {
                                    locating = true; note = ""
                                    Task { @MainActor in
                                        picked = await OneShotLocation().current()
                                        if picked == nil { note = "Your location isn't available. Allow location for HolySteps, or pick the place on the map." }
                                        locating = false
                                    }
                                } label: {
                                    T(locating ? "Finding you…" : "Use where I am now").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                }
                                .buttonStyle(.plain).disabled(locating)
                            }
                        }
                        D(tr("Size: {0} across").replacingOccurrences(of: "{0}", with: privacyLengthText(radius * 2, unit))).font(.hs(13)).foregroundStyle(HS.textSecondary)
                        Slider(value: Binding(get: { Double(radius) }, set: { radius = min(max(Int(($0 / 100).rounded()) * 100, WalkPrivacy.minZoneM), WalkPrivacy.maxZoneM) }),
                               in: Double(WalkPrivacy.minZoneM)...Double(WalkPrivacy.maxZoneM), step: 100)
                            .tint(HS.goldButton)
                        T("The zone stays only on this phone, encrypted. Its center is moved a little at random when it's saved, so it never marks the exact spot.")
                            .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
                        if !note.isEmpty { T(note).font(.hs(12)).foregroundStyle(HS.textMuted) }

                        GoldButton(title: "Hide this area") {
                            guard let c = picked else { note = "Pick the place on the map first."; return }
                            if privacy.addZone(kind: .home, lat: c.latitude, lon: c.longitude, radiusM: radius) { onDone(.added) }
                            else { note = "This zone couldn't be saved. Unlock your iPhone and try again." }
                        }
                        .disabled(picked == nil || !privacy.readable)
                        switch ask.mode {
                        case .noZones:
                            Button { onDone(.shareAnyway) } label: {
                                T("Share anyway, without a zone").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                        case .offer:
                            Button { onDone(.notNow) } label: {
                                T("Not now").font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                        case .suggestion:
                            EmptyView()
                        }
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { onDone(.cancel) } } }
        }
        .task {
            // Where the walks usually start (this phone's own walks; nothing is sent), else this walk's first point.
            if let s = HomeZoneSuggestion.current(privacy.state.settings) {
                picked = CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon); suggested = s.count
            } else if let f = ask.fallback {
                picked = CLLocationCoordinate2D(latitude: f.lat, longitude: f.lon)
            }
        }
    }

    private var intro: String {
        switch ask.mode {
        case .noZones:
            return "This picture shows part of your route and you have no private zone yet. People who see a few of your walks could work out where they start. Add a Home zone: nothing inside it is ever shown."
        case .offer, .suggestion:
            return "Add a Home zone so the place your walks start is never shown, on this walk and every walk you share."
        }
    }
}
