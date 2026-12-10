import SwiftUI
import MapKit
import CoreLocation

// ═════════════════════════════════════════════════════════════════════════════
// Sharing a walk with its map, safely (Android's ui/screens/WalkShareScreens.kt). The picture is drawn on the phone
// from the TRIMMED route only (WalkPrivacy): no raw coordinates, no GPX, no link with a place in it, and the PNG is
// written from pixels alone, so it carries no location metadata. The owner sees the whole walk with the hidden parts in
// gray; "What others see" shows exactly the picture that will be sent.
// ═════════════════════════════════════════════════════════════════════════════

enum WalkShareStyle: String, CaseIterable, Identifiable, Equatable {
    case map, route, sticker, stats
    var id: String { rawValue }
    /// The styles the share sheet offers. "Map" is the label-free map (LabelFreeMap.swift): no street, place or business
    /// names, so nothing near the hidden ends can point at home. It is the default (owner, Dec 9 2026), as on Android.
    static let offered: [WalkShareStyle] = [.map, .route, .sticker, .stats]
    /// The style a share opens with: the label-free map with the route.
    static let `default`: WalkShareStyle = .map
    var label: String {
        switch self {
        case .route: return "Route only"
        case .map: return "Map"
        case .sticker: return "Sticker"
        case .stats: return "Stats only"
        }
    }
    var detail: String {
        switch self {
        case .route: return "The line of your walk, no streets or names"
        case .map: return "Your route on a quiet map with no street names"
        case .sticker: return "See-through route and numbers for stories"
        case .stats: return "Just the numbers, no route"
        }
    }
}

/// Lengths in the person's unit: "0.25 mi" or "400 m".
func privacyLengthText(_ m: Int, _ unit: DistanceUnit) -> String {
    unit == .miles ? String(format: "%.2f mi", Double(m) / 1609.344) : "\(m) m"
}

/// A zone kind's name on screen ("Home" here is a house, not the Home tab, so Spanish has its own line).
func zoneLabel(_ k: ZoneKind) -> String {
    let t = tr("Zone: " + k.label)
    return t.hasPrefix("Zone: ") ? tr(k.label) : t
}

/// The gold "Share card" button on a finished walk (summary screens).
struct ShareCardButton: View {
    var busy = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up").font(.scaled(16, weight: .semibold)).accessibilityHidden(true)
                T(busy ? "Getting the picture ready…" : "Share card").font(.hs(16, .bold))
            }
            .foregroundStyle(HS.onGold).frame(maxWidth: .infinity, minHeight: 52).background(GoldSatin(shape: Capsule()))
        }
        .buttonStyle(.plain).disabled(busy)
    }
}

/// "Share card" on a walk with a GPS route: opens the share sheet (privacy trims, the label-free map by default).
struct WalkShareButton: View {
    let record: WalkRecord
    @State private var open = false
    var body: some View {
        ShareCardButton { open = true }
            .sheet(isPresented: $open) { WalkShareSheet(record: record) }
    }
}

/// "Share card" for a walk with no GPS route (a timed Prayer Walk, an indoor walk): the same branded card with the
/// HolySteps emblem where the map would be. Made on the phone and handed to the share sheet; nothing is uploaded.
struct WalkStatsShareButton: View {
    let picture: () -> WalkSharePicture
    @State private var busy = false
    @State private var items: [Any]?
    var body: some View {
        ShareCardButton(busy: busy) {
            let p = picture()
            busy = true
            Task { @MainActor in
                let img = await WalkShareCard.render(p)
                busy = false
                guard let img, let url = WalkShareCard.writePNG(img) else { return }
                items = [url, p.message + "\n" + ShareLinks.text(.walk)]
            }
        }
        .sheet(isPresented: Binding(get: { items != nil }, set: { if !$0 { items = nil } })) {
            if let items { ActivitySheet(items: items).presentationDetents([.medium, .large]) }
        }
    }
}

struct WalkShareSheet: View {
    let record: WalkRecord
    /// Faith in Fitness, read when the sheet opens: the card's faith words follow it.
    private let level = FitnessFaith.current
    @ObservedObject private var privacy = MapPrivacyStore.shared
    @State private var secret: WalkShareSecret?
    @State private var firstShare = false
    @State private var startTrim = WalkPrivacy.defaultTrimM
    @State private var endTrim = WalkPrivacy.defaultTrimM
    @State private var hidePace = true
    @State private var hideTime = true
    @State private var othersView = true
    @State private var style = WalkShareStyle.default
    @State private var confirmOnlyMe = false
    @State private var busy = false
    @State private var preview: UIImage?
    @State private var previewFor: WalkSharePicture?
    @State private var shareItems: [Any]?
    /// The Home zone offer (WalkHomeZone.swift): before a share that shows the route when there is no Home zone.
    @State private var homeZone: HomeZoneAsk?
    /// The person chose "Share anyway" for this picture (no zone at all); asked again on every share.
    @State private var sharingAnyway = false

    private var unit: DistanceUnit { DistanceUnit.current }
    /// Never less than the person's own secret length (WalkPrivacy.minChoiceM).
    private var minTrim: Int { WalkPrivacy.minChoiceM(privacy.state.settings) }

    var body: some View {
        let settings = privacy.state.settings
        let trimmed = secret.map { s -> TrimmedWalk in
            var e = s; e.startTrimM = startTrim; e.endTrimM = endTrim
            return WalkPrivacy.trim(record.route, settings, e)
        }
        let gate = WalkPrivacy.mapShareGate(settings, readable: privacy.readable)
        // No route at all while the zones can't be read: a picture must never go out without them.
        // Teen Mode: never a map, a route or a start time on the picture (feature F4; Texas SCOPE, design codes).
        let mapAllowed = !TeenProfile.isTeen && trimmed.map { !$0.tooShort } == true && !settings.hideMap && gate != .zonesUnreadable
        let effStyle = mapAllowed ? (WalkShareStyle.offered.contains(style) ? style : .default) : .stats
        let stats = trimmed.map { t in mapAllowed ? WalkPrivacy.sharedStats(record, t, unit: unit, hidePace: hidePace) : WalkPrivacy.coarseStats(record, unit: unit) }
        let picture = trimmed.flatMap { t in stats.map { s in makePicture(effStyle, t, s) } }
        return HSSheet(title: tr("Share this walk")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink {
                        MapPrivacyView(fallbackCenter: record.route.first.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }, preview: record.route)
                    } label: {
                        HStack {
                            Image(systemName: "lock.shield").foregroundStyle(HS.gold)
                            T("Map privacy").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                            Spacer()
                            D("›").font(.hs(18)).foregroundStyle(HS.textMuted)
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    }
                    .buttonStyle(.plain)

                    if !settings.explained { explainer }

                    if gate == .zonesUnreadable {
                        // The encrypted zone file is there but can't be opened yet (the phone hasn't been unlocked
                        // since it restarted): only the numbers can be shared until it opens.
                        VStack(alignment: .leading, spacing: 6) {
                            T("Unlock your iPhone to load your private zones. Until then, only the numbers can be shared.")
                                .font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                            Button { privacy.retry() } label: { T("Try again").font(.hs(13, .bold)).foregroundStyle(HS.gold) }
                                .buttonStyle(.plain)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    } else if !settings.hasHomeZone, let tip = HomeZoneSuggestion.current(settings), tip.count >= WalkPrivacy.clusterMinWalks {
                        // Two or more walks start near the same place: offer to hide it (worked out on this phone).
                        HomeZoneSuggestionCard(count: tip.count) {
                            homeZone = HomeZoneAsk(mode: .suggestion, fallback: record.route.first, preview: record.route)
                        }
                    }

                    HStack(spacing: 8) {
                        chip("What others see", othersView) { othersView = true }
                        chip("Your full walk", !othersView) { othersView = false }
                    }
                    if othersView {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16).fill(HS.overlay(0.06))
                            if let preview, previewFor == picture {
                                Image(uiImage: preview).resizable().scaledToFit().padding(8)
                                    .accessibilityLabel(tr("Preview of the picture others will see"))
                            } else {
                                ProgressView().tint(HS.gold)
                            }
                        }
                        .frame(height: 420)
                        if trimmed != nil && !mapAllowed && gate != .zonesUnreadable {
                            T(settings.hideMap ? "Your settings hide the map on every share, so this picture has the numbers only, rounded down."
                              : "Too little of this walk is left after the hidden parts, so the map stays off and the numbers are rounded down.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    } else {
                        WalkMapView(route: record.route, follow: false, shownToOthers: trimmed?.visible, zones: settings.zones)
                            .frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 16))
                        T("Only you see this. Gray parts and your private zones are left off the picture.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        D(tr("Your full walk") + ": " + "\(milesText(Double(record.distanceM))) \(unit.short) · \(clock(record.activeSec)) · \(record.steps.formatted()) " + tr("steps"))
                            .font(.hs(13)).foregroundStyle(HS.text)
                        if let s = stats {
                            D(tr("Others see") + ": " + "\(tr(s.distanceText)) \(unit.short) · \(s.minutes) min · \(s.steps.formatted()) " + tr("steps"))
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        if trimmed?.tooShort == true { T("Not enough is left to show a map.").font(.hs(12)).foregroundStyle(HS.textMuted) }
                    }

                    T("Style").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 6)
                    ForEach(WalkShareStyle.offered) { st in
                        let enabled = mapAllowed || st == .stats
                        let sel = effStyle == st
                        Button { style = st } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    D(tr(st.label) + (st == .default ? " · " + tr("recommended") : "")).font(.hs(14, .semibold))
                                        .foregroundStyle(enabled ? HS.text : HS.textSubtle)
                                    T(st.detail).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                if sel { Image(systemName: "checkmark").foregroundStyle(HS.gold) }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(sel ? HS.goldButton.opacity(0.16) : HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sel ? HS.goldEdge : HS.overlay(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain).disabled(!enabled)
                        .accessibilityAddTraits(sel ? .isSelected : [])
                    }

                    T("Hide on this walk").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 6)
                    trimSlider("At the start: {0}", $startTrim)
                    trimSlider("At the end: {0}", $endTrim)
                    T("Give or take this walk's own random 100 m, plus your private zones.").font(.hs(11)).foregroundStyle(HS.textSubtle)

                    Toggle(isOn: $hidePace) { T("Hide pace").font(.hs(14)).foregroundStyle(HS.text) }.tint(HS.goldButton)
                    Toggle(isOn: $hideTime) {
                        VStack(alignment: .leading, spacing: 2) {
                            T("Hide start time").font(.hs(14)).foregroundStyle(HS.text)
                            T("Shows the day only").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    .tint(HS.goldButton)
                    .disabled(TeenProfile.isTeen)   // Teen Mode: the start time is always hidden

                    VStack(alignment: .leading, spacing: 4) {
                        T("This share is a picture. HolySteps doesn't post it anywhere: you pick where it goes next.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                        D(tr("Your usual audience") + ": " + tr(settings.audience.label)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.05)))

                    Button {
                        // A picture with the route: a Home zone first (or an explicit "Share anyway" with no zone).
                        if effStyle != .stats && !sharingAnyway {
                            switch gate {
                            case .needsZoneOrShareAnyway:
                                homeZone = HomeZoneAsk(mode: .noZones, fallback: record.route.first, preview: record.route); return
                            case .offerHomeZone:
                                privacy.update { $0.homeAsked = true }
                                homeZone = HomeZoneAsk(mode: .offer, fallback: record.route.first, preview: record.route); return
                            case .ok, .zonesUnreadable: break
                            }
                        }
                        if settings.audience == .onlyMe { confirmOnlyMe = true } else { share(picture) }
                    } label: {
                        T(busy ? "Getting the picture ready…" : "Share picture").font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                    }
                    .disabled(busy || !settings.explained || picture == nil)
                    .opacity(busy || !settings.explained || picture == nil ? 0.5 : 1)
                    .padding(.top, 6)
                }
                .padding(20)
            }
        }
        .task {
            // The first share ever: the explainer must be read. The trim never goes under the person's secret length.
            firstShare = !privacy.state.settings.explained
            let s = privacy.secretFor(record.id)
            let st = privacy.state.settings
            startTrim = min(max(s.startTrimM ?? st.trimM, minTrim), WalkPrivacy.maxTrimM)
            endTrim = min(max(s.endTrimM ?? st.trimM, minTrim), WalkPrivacy.maxTrimM)
            hidePace = st.hidePace
            hideTime = st.hideStartTime || TeenProfile.isTeen
            secret = s
        }
        .task(id: picture) {
            guard let picture else { return }
            // A short pause, so dragging a slider doesn't draw a picture for every step.
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            let img = await WalkShareCard.render(picture)
            if Task.isCancelled { return }
            preview = img; previewFor = picture
        }
        .confirmationDialog(tr("Share anyway?"), isPresented: $confirmOnlyMe, titleVisibility: .visible) {
            Button(tr("Share")) { share(picture) }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("Your usual audience is Only me. The picture goes only where you send it next.") }
        .sheet(item: $homeZone) { ask in
            HomeZoneSheet(ask: ask) { choice in
                homeZone = nil
                switch choice {
                case .added, .cancel: break                       // back to the preview, which now hides the zone
                case .shareAnyway:
                    sharingAnyway = true
                    if settings.audience == .onlyMe { confirmOnlyMe = true } else { share(picture) }
                case .notNow:
                    if settings.audience == .onlyMe { confirmOnlyMe = true } else { share(picture) }
                }
            }
        }
        .onChange(of: settings.zones.count) { _, _ in sharingAnyway = false }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
            if let items = shareItems { ActivitySheet(items: items).presentationDetents([.medium, .large]) }
        }
    }

    private var explainer: some View {
        VStack(alignment: .leading, spacing: 6) {
            T("Before you share").font(.hs(15, .bold)).foregroundStyle(HS.text)
            D(tr("Shared pictures never show where a walk starts or ends. HolySteps hides at least {0} at each end (a length picked at random just for you, moved a little on each walk) and everything inside your private zones.")
                .replacingOccurrences(of: "{0}", with: privacyLengthText(WalkPrivacy.leastHiddenM(privacy.state.settings), unit)))
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            T("The distance, time and steps on the picture count only the part people can see.")
                .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            Button { privacy.update { $0.explained = true } } label: {
                T("I understand").font(.hs(13, .bold)).foregroundStyle(HS.onGold)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(Capsule().fill(HS.goldButton))
            }
            .buttonStyle(.plain).padding(.top, 4)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
    }

    private func chip(_ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(label).font(.hs(13, .semibold)).foregroundStyle(on ? HS.onGold : HS.textSecondary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(on ? AnyShapeStyle(HS.goldButton) : AnyShapeStyle(HS.cardFill)))
                .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(on ? 1 : 0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func trimSlider(_ template: String, _ value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            D(tr(template).replacingOccurrences(of: "{0}", with: privacyLengthText(value.wrappedValue, unit))).font(.hs(13)).foregroundStyle(HS.textSecondary)
            Slider(value: Binding(get: { Double(value.wrappedValue) },
                                  set: { value.wrappedValue = min(max(Int(($0 / 100).rounded()) * 100, minTrim), WalkPrivacy.maxTrimM) }),
                   in: Double(minTrim)...Double(WalkPrivacy.maxTrimM), step: 100)
                .tint(HS.goldButton)
        }
    }

    /// Everything the picture shows, from the trimmed walk alone.
    private func makePicture(_ style: WalkShareStyle, _ t: TrimmedWalk, _ s: SharedWalkStats) -> WalkSharePicture {
        // The visible part starts after the hidden stretch, so a shown time is moved on by that much.
        let shift = hideTime || t.fullM <= 0 ? 0 : Double(record.activeSec) * (t.hiddenStartM / t.fullM)
        let when = record.start.addingTimeInterval(shift)
        let fmt: Date.FormatStyle = hideTime ? .dateTime.weekday(.abbreviated).month(.abbreviated).day()
                                             : .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
        // "Prayer walk", the prayer minutes and a verse only for a prayer walk at Full (Faith in Fitness), as on Android.
        let prayerWalk = WalkShareWords.isPrayerWalk(level, prayed: record.prayer == true)
        let day = Calendar(identifier: .gregorian).ordinality(of: .day, in: .year, for: record.start) ?? 1
        let extras = WalkSharePicture.faithExtras(prayerWalk: prayerWalk, faith: level != .off, prayerMinutes: s.minutes, dayOfYear: day)
        return WalkSharePicture(style: style, pieces: style == .stats ? [] : t.pieces, stats: s,
                                line: FitnessWords.shareLine(level),
                                dateLine: when.formatted(fmt.locale(I18n.shared.locale)),
                                prayerWalk: prayerWalk, faith: level != .off, prayerLine: extras.line, verse: extras.verse)
    }

    private func share(_ picture: WalkSharePicture?) {
        guard let picture, !busy else { return }
        busy = true
        sharingAnyway = false   // "Share anyway" counts for this one picture only
        let settings = privacy.state.settings
        // This walk's own trims are kept with it, so sharing it again later looks exactly the same. What the person's
        // own setting gives anyway (never under the secret length) isn't stored as the walk's own.
        let usual = max(settings.trimM, WalkPrivacy.minChoiceM(settings))
        privacy.setWalkTrims(record.id, start: startTrim == usual ? nil : startTrim, end: endTrim == usual ? nil : endTrim)
        if firstShare { privacy.update { $0.explained = true } }
        Task { @MainActor in
            var img: UIImage? = previewFor == picture ? preview : nil
            if img == nil { img = await WalkShareCard.render(picture) }
            busy = false
            guard let img, let url = WalkShareCard.writePNG(img) else { return }
            shareItems = [url, picture.message + "\n" + ShareLinks.text(.walk)]
        }
    }
}

// MARK: - Map privacy settings

/// Map privacy: the start/end trim, private zones (added at the current location or by long-pressing a map; no
/// address is ever looked up on a server), the usual audience, and what shares leave out. Reached from the share
/// sheet and from Profile › Your data. [fallbackCenter]/[preview] give the zone map something to center on.
struct MapPrivacyView: View {
    var fallbackCenter: CLLocationCoordinate2D? = nil
    var preview: [RoutePoint] = []
    @ObservedObject private var privacy = MapPrivacyStore.shared
    @State private var trim = WalkPrivacy.defaultTrimM
    @State private var kind = ZoneKind.home
    @State private var radius = WalkPrivacy.defaultZoneM
    @State private var picking = false
    @State private var pickCenter: CLLocationCoordinate2D?
    @State private var pressed: CLLocationCoordinate2D?
    @State private var note = ""
    @State private var locating = false
    @State private var suggestHome = false

    private var unit: DistanceUnit { DistanceUnit.current }
    /// The person's secret length: the slider never goes under it.
    private var floorTrim: Int { WalkPrivacy.minChoiceM(privacy.state.settings) }

    var body: some View {
        let s = privacy.state.settings
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    T("Walk pictures you share never show where you start or finish. Hidden parts are left off the picture and out of its numbers, on old walks too.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)

                    if !privacy.readable {
                        HStack(alignment: .top) {
                            T("Unlock your iPhone to load your private zones. Until then, only the numbers can be shared.")
                                .font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button { privacy.retry() } label: { T("Try again").font(.hs(13, .bold)).foregroundStyle(HS.gold) }.buttonStyle(.plain)
                        }
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    } else if !s.hasHomeZone, let tip = HomeZoneSuggestion.current(s), tip.count >= WalkPrivacy.clusterMinWalks {
                        HomeZoneSuggestionCard(count: tip.count) { suggestHome = true }
                    }

                    T("Hide the start and end").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 8)
                    D(tr("{0} at each end").replacingOccurrences(of: "{0}", with: privacyLengthText(max(trim, floorTrim), unit))).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    Slider(value: Binding(get: { Double(max(trim, floorTrim)) }, set: { trim = min(max(Int(($0 / 100).rounded()) * 100, floorTrim), WalkPrivacy.maxTrimM) }),
                           in: Double(floorTrim)...Double(max(WalkPrivacy.maxTrimM, floorTrim + 100)), step: 100,
                           onEditingChanged: { editing in if !editing { let v = trim; privacy.update { $0.trimM = v } } })
                        .tint(HS.goldButton)
                    T("Measured along your route. It never goes under a length picked at random just for you, and each walk moves it by up to 100 m.").font(.hs(11)).foregroundStyle(HS.textSubtle)

                    T("Private zones").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 10)
                    T("Nothing inside a zone is ever shown. Add your home, work, a school, family or a place you visit often.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    if s.zones.isEmpty { T("No zones yet.").font(.hs(13)).foregroundStyle(HS.textSubtle) }
                    ForEach(s.zones) { z in
                        HStack(spacing: 10) {
                            Image(systemName: z.kind.symbol).foregroundStyle(HS.gold).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                D(zoneLabel(z.kind)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                D(tr("{0} across").replacingOccurrences(of: "{0}", with: privacyLengthText(z.radiusM * 2, unit))).font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                            Button { privacy.removeZone(z.id) } label: { T("Remove").font(.hs(13)).foregroundStyle(Color(hex: 0xF87171)) }
                                .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.08), lineWidth: 1))
                    }
                    if s.zones.count < WalkPrivacy.maxZones { addZone(s) }
                    T("Zones are kept only on this phone, encrypted. HolySteps never looks up an address on a server. Each circle's center is moved a little at random, once, so it doesn't point at the exact spot.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)

                    T("Usual audience").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 10)
                    ForEach(ShareAudience.allCases) { a in
                        let sel = s.audience == a
                        Button { privacy.update { $0.audience = a } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    T(a.label).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T(a.detail).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                if sel { Image(systemName: "checkmark").foregroundStyle(HS.gold) }
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(sel ? HS.goldButton.opacity(0.16) : HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sel ? HS.goldEdge : HS.overlay(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sel ? .isSelected : [])
                    }
                    T("Shares are pictures you send yourself. HolySteps never posts your walks.").font(.hs(11)).foregroundStyle(HS.textSubtle)

                    T("On every share").font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 10)
                    toggle("Hide pace on shares", "", Binding(get: { s.hidePace }, set: { v in privacy.update { $0.hidePace = v } }))
                    toggle("Hide start time", "Shows the day only", Binding(get: { s.hideStartTime }, set: { v in privacy.update { $0.hideStartTime = v } }))
                    toggle("Hide map entirely", "Share the numbers only, rounded down", Binding(get: { s.hideMap }, set: { v in privacy.update { $0.hideMap = v } }))
                }
                .padding(20).padding(.bottom, 60)
            }
        }
        .navigationTitle(D(tr("Map privacy")))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { trim = privacy.state.settings.trimM }
        .sheet(isPresented: $suggestHome) {
            HomeZoneSheet(ask: HomeZoneAsk(mode: .suggestion, fallback: nil, preview: preview)) { _ in suggestHome = false }
        }
    }

    @ViewBuilder private func addZone(_ s: MapPrivacySettings) -> some View {
        T("Add a zone").font(.hs(14, .semibold)).foregroundStyle(HS.text).padding(.top, 8)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ZoneKind.allCases) { k in
                    let on = k == kind
                    Button { kind = k } label: {
                        D(zoneLabel(k)).font(.hs(13, .semibold)).foregroundStyle(on ? HS.onGold : HS.textSecondary)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(on ? AnyShapeStyle(HS.goldButton) : AnyShapeStyle(HS.cardFill)))
                            .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(on ? 1 : 0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        D(tr("Size: {0} across").replacingOccurrences(of: "{0}", with: privacyLengthText(radius * 2, unit))).font(.hs(13)).foregroundStyle(HS.textSecondary)
        Slider(value: Binding(get: { Double(radius) }, set: { radius = min(max(Int(($0 / 100).rounded()) * 100, WalkPrivacy.minZoneM), WalkPrivacy.maxZoneM) }),
               in: Double(WalkPrivacy.minZoneM)...Double(WalkPrivacy.maxZoneM), step: 100)
            .tint(HS.goldButton)
        HStack(spacing: 8) {
            Button {
                locating = true; note = ""
                Task { @MainActor in
                    if let here = await currentPlace() {
                        privacy.addZone(kind: kind, lat: here.latitude, lon: here.longitude, radiusM: radius)
                        note = "Zone added."
                    } else {
                        note = "Your location isn't available. Allow location for HolySteps, or pick the place on the map."
                    }
                    locating = false
                }
            } label: { smallChip(locating ? "Finding you…" : "Use where I am now", on: false) }
            .buttonStyle(.plain).disabled(locating)
            Button {
                note = ""
                if picking { picking = false; return }
                Task { @MainActor in
                    pickCenter = fallbackCenter
                    if pickCenter == nil { pickCenter = await currentPlace() }
                    if pickCenter == nil { note = "Turn on location, or open a recorded walk and add the zone from its share screen." }
                    else { pressed = nil; picking = true }
                }
            } label: { smallChip("Pick on the map", on: picking) }
            .buttonStyle(.plain)
        }
        if picking, let c = pickCenter {
            T("Long-press the place to hide.").font(.hs(12)).foregroundStyle(HS.textMuted)
            WalkMapView(route: preview, follow: false, zones: s.zones, onLongPress: { pressed = $0 }, showStart: false, focus: c, marker: pressed)
                .frame(height: 280).clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel(tr("Map for choosing a private zone"))
            if let p = pressed {
                Button {
                    privacy.addZone(kind: kind, lat: p.latitude, lon: p.longitude, radiusM: radius)
                    picking = false; pressed = nil; note = "Zone added."
                } label: {
                    D(tr("Add {0} zone here").replacingOccurrences(of: "{0}", with: zoneLabel(kind))).font(.hs(13, .bold)).foregroundStyle(HS.onGold)
                        .padding(.horizontal, 16).padding(.vertical, 8).background(Capsule().fill(HS.goldButton))
                }
                .buttonStyle(.plain)
            }
        }
        if !note.isEmpty { T(note).font(.hs(12)).foregroundStyle(HS.textMuted) }
    }

    private func smallChip(_ label: String, on: Bool) -> some View {
        T(label).font(.hs(13, .semibold)).foregroundStyle(on ? HS.onGold : HS.textSecondary)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(on ? AnyShapeStyle(HS.goldButton) : AnyShapeStyle(HS.cardFill)))
            .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(on ? 1 : 0.22), lineWidth: 1))
    }

    private func toggle(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(14)).foregroundStyle(HS.text)
                if !sub.isEmpty { T(sub).font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
        }
        .tint(HS.goldButton)
    }

    /// Where the phone is now, if location is allowed (for adding a zone). Stays on the phone; never looked up.
    @MainActor private func currentPlace() async -> CLLocationCoordinate2D? {
        let rec = WalkRecorder.shared
        if rec.started, rec.outdoor, let last = rec.route.last { return CLLocationCoordinate2D(latitude: last.lat, longitude: last.lon) }
        return await OneShotLocation().current()
    }
}

/// One reading of where the phone is, asked for once (When In Use), with a time limit. Nothing is stored or sent.
@MainActor
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var cont: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    func current(timeout: TimeInterval = 8) async -> CLLocationCoordinate2D? {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        return await withCheckedContinuation { c in
            cont = c
            if status == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.finish(nil)
            }
        }
    }

    private func finish(_ c: CLLocationCoordinate2D?) {
        guard let k = cont else { return }
        cont = nil
        manager.stopUpdatingLocation()
        k.resume(returning: c)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.cont != nil else { return }
            switch self.manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: self.manager.requestLocation()
            case .denied, .restricted: self.finish(nil)
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let c = locations.last?.coordinate
        Task { @MainActor in self.finish(c) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}

// MARK: - The picture

/// A verse on a Prayer Walk card (English; drawn with tr).
struct WalkVerse: Equatable {
    let text: String
    let ref: String
}

/// Faith in Fitness on walk shares (Android's WalkShareWords): "Prayer walk" only at Full, for a walk the person
/// prayed on; everything else is shared as a plain walk.
enum WalkShareWords {
    static func isPrayerWalk(_ level: FitnessFaith, prayed: Bool) -> Bool { level == .full && prayed }
    static func kicker(_ prayerWalk: Bool) -> String { prayerWalk ? "Prayer walk" : "Walk done" }
    static func message(_ prayerWalk: Bool, distance: String) -> String {
        tr(prayerWalk ? "I just finished a {0} prayer walk on HolySteps." : "I just walked {0} with HolySteps.")
            .replacingOccurrences(of: "{0}", with: distance)
    }
}

/// Everything the share picture shows. [pieces] are already trimmed; nothing else about the route is passed in.
struct WalkSharePicture: Equatable {
    let style: WalkShareStyle
    let pieces: [[RoutePoint]]
    let stats: SharedWalkStats
    /// The closing line: faith at Full or Light (Faith in Fitness), the neutral twin otherwise.
    let line: String
    let dateLine: String
    var prayerWalk = false
    /// Faith in Fitness is Full or Light: the HolySteps emblem (it has a cross) is on the card only then.
    var faith = false
    /// "22 minutes in prayer": Prayer Walks with faith on only (nil otherwise).
    var prayerLine: String? = nil
    /// A verse for a Prayer Walk, faith on only.
    var verse: WalkVerse? = nil

    var kicker: String { WalkShareWords.kicker(prayerWalk) }
    var distance: String { "\(tr(stats.distanceText)) \(stats.unit.short)" }
    var detail: String {
        (stats.coarse ? tr("\(stats.minutes)+ min") : "\(stats.minutes) min") + " · "
            + (stats.coarse ? tr("\(stats.steps.formatted())+ steps") : tr("\(stats.steps.formatted()) steps"))
    }
    /// The share sheet's words (the link names only the kind of share, never a place).
    var message: String { WalkShareWords.message(prayerWalk, distance: distance) }
    /// The card shows the route (so the privacy line is printed under it).
    var showsRoute: Bool { style != .stats && pieces.flatMap { $0 }.count >= 2 }

    /// Faith content on the card follows Faith in Fitness: with it Off there is no prayer line and no verse.
    static func faithExtras(prayerWalk: Bool, faith: Bool, prayerMinutes: Int, dayOfYear: Int) -> (line: String?, verse: WalkVerse?) {
        guard faith && prayerWalk else { return (nil, nil) }
        let v = WalkCardFormat.verse(dayOfYear: dayOfYear)
        return (WalkCardFormat.prayerLine(placesPrayed: 0, prayerMinutes: prayerMinutes), WalkVerse(text: v.text, ref: v.ref))
    }

    /// A card for a walk with no route: exact numbers (nothing about a place is on it). [km] nil estimates the distance
    /// from the steps and the person's stride. Pace only when [showPace].
    static func noRoute(sec: Int, steps: Int, km: Double?, unit: DistanceUnit, showPace: Bool, level: FitnessFaith,
                        prayed: Bool, start: Date) -> WalkSharePicture {
        let dist = km ?? Double(max(0, steps)) * WalkBody.current.strideM / 1000
        let tenths = max(0, Int(floor(unit.fromKm(dist) * 10 + 1e-9)))
        var pace: Int? = nil
        if showPace, WalkCardFormat.pace(sec: sec, km: dist, unit: unit) != nil { pace = Int(Double(sec) / unit.fromKm(dist)) }
        let stats = SharedWalkStats(distanceTenths: tenths, minutes: max(0, sec) / 60, steps: max(0, steps), paceSecPerUnit: pace,
                                    coarse: false, unit: unit, seconds: max(0, sec))
        let prayerWalk = WalkShareWords.isPrayerWalk(level, prayed: prayed)
        let day = Calendar(identifier: .gregorian).ordinality(of: .day, in: .year, for: start) ?? 1
        let extras = faithExtras(prayerWalk: prayerWalk, faith: level != .off, prayerMinutes: max(0, sec) / 60, dayOfYear: day)
        return WalkSharePicture(style: .stats, pieces: [], stats: stats, line: FitnessWords.shareLine(level),
                                dateLine: start.formatted(Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
                                    .locale(I18n.shared.locale)),
                                prayerWalk: prayerWalk, faith: level != .off, prayerLine: extras.line, verse: extras.verse)
    }
}

/// Draws the share picture on the phone (HolySteps night navy with the gold accent, the logo, no sparkle icons). The
/// default is the route on a label-free map (LabelFreeMapRender). The PNG is made from pixels (no EXIF, no GPS) and
/// handed to the share sheet: nothing is uploaded.
enum WalkShareCard {
    static let cardSize = CGSize(width: 1080, height: 1920)
    static let stickerSize = CGSize(width: 1080, height: 1350)
    /// The map panel.
    static let box = CGRect(x: 60, y: 214, width: 960, height: 886)
    static let gold = Color(hex: 0xDEBE82)
    static let ink = Color(hex: 0xF4ECDD)
    static let navy = Color(hex: 0x0B1530)

    @MainActor static func render(_ p: WalkSharePicture) async -> UIImage? {
        if p.style == .sticker {
            let r = ImageRenderer(content: WalkStickerArt(p: p).frame(width: stickerSize.width, height: stickerSize.height))
            r.scale = 1; r.isOpaque = false
            return r.uiImage
        }
        var mapImage: UIImage? = nil
        var points: [[CGPoint]]? = nil
        if p.showsRoute {
            if p.style == .map, let shot = await LabelFreeMapRender.shot(p.pieces, size: box.size, pad: 110) {
                mapImage = shot.image; points = shot.points
            } else {
                points = fit(p.pieces, in: CGRect(origin: .zero, size: box.size), pad: 90)
            }
        }
        let r = ImageRenderer(content: WalkCardArt(p: p, mapImage: mapImage, routePoints: points).frame(width: cardSize.width, height: cardSize.height))
        r.scale = 1
        return r.uiImage
    }

    /// A PNG in the app's temporary folder (the last one is replaced), for the share sheet. Pixels only.
    static func writePNG(_ img: UIImage) -> URL? {
        guard let data = img.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HolySteps walk.png")
        try? FileManager.default.removeItem(at: url)
        do { try data.write(to: url, options: [.atomic]) } catch { return nil }
        return url
    }

    /// Web Mercator (unit square), for laying the route out with its true shape.
    static func mercator(_ p: RoutePoint) -> CGPoint {
        let lat = min(max(p.lat, -85), 85) * .pi / 180
        return CGPoint(x: (p.lon + 180) / 360, y: (1 - log(tan(lat) + 1 / cos(lat)) / .pi) / 2)
    }

    /// The trimmed pieces fitted into [rect] keeping their shape, with [pad] all round.
    static func fit(_ pieces: [[RoutePoint]], in rect: CGRect, pad: CGFloat) -> [[CGPoint]] {
        let all = pieces.flatMap { $0 }.map(mercator)
        guard all.count >= 2 else { return [] }
        let minX = all.map(\.x).min() ?? 0, maxX = all.map(\.x).max() ?? 0
        let minY = all.map(\.y).min() ?? 0, maxY = all.map(\.y).max() ?? 0
        let sw = max(maxX - minX, 1e-9), sh = max(maxY - minY, 1e-9)
        let s = min((rect.width - 2 * pad) / sw, (rect.height - 2 * pad) / sh)
        let ox = rect.minX + (rect.width - sw * s) / 2, oy = rect.minY + (rect.height - sh * s) / 2
        return pieces.map { $0.map { let m = mercator($0); return CGPoint(x: (m.x - minX) * s + ox, y: (m.y - minY) * s + oy) } }
    }

    /// A column label in the app's language. "TIME" means a clock time elsewhere, so the card's words have their own
    /// Spanish lines ("Walk card: TIME" → "TIEMPO").
    static func word(_ en: String) -> String {
        let key = "Walk card: " + en
        let t = tr(key)
        return t == key ? tr(en) : t
    }

    /// The card's three columns: time, steps and (when shown) pace. Labels are English (drawn with word()).
    static func columns(_ s: SharedWalkStats) -> [(value: String, label: String)] {
        var c: [(value: String, label: String)] = [
            (value: s.coarse ? WalkCardFormat.durationWords(s.seconds) + "+" : WalkCardFormat.duration(s.seconds), label: "TIME"),
            (value: WalkCardFormat.steps(s.steps) + (s.coarse ? "+" : ""), label: "STEPS"),
        ]
        if let pace = s.paceText { c.append((value: pace, label: "PACE /" + s.unit.short.uppercased())) }
        return c
    }
}

/// The route as lines (casing under ink). There are no start or finish dots: every end of a visible piece borders a
/// hidden part, so a dot would point straight at it. Instead each end fades out over its last stretch, so no exact
/// point is marked (design audit DC-02).
struct WalkRouteLines: View {
    let lines: [[CGPoint]]
    let casing: Color
    let ink: Color
    let casingWidth: CGFloat
    let lineWidth: CGFloat
    /// How much of a piece's length fades out at each end (and never more than [maxFade] points).
    var fadeShare: CGFloat = 0.08
    var maxFade: CGFloat = 90
    private static let fadeSteps = 8

    var body: some View {
        Canvas { ctx, _ in
            // The solid middle of every piece first, then its two fading ends on top, casing under ink each time.
            var solid = Path()
            var fades: [(Path, Double)] = []
            for l in lines where l.count >= 2 {
                let split = RouteFade.split(l, fadeShare: fadeShare, maxFade: maxFade, steps: WalkRouteLines.fadeSteps)
                if split.middle.count >= 2 {
                    solid.move(to: split.middle[0])
                    for p in split.middle.dropFirst() { solid.addLine(to: p) }
                }
                for (pts, alpha) in split.ends where pts.count >= 2 {
                    var p = Path()
                    p.move(to: pts[0])
                    for q in pts.dropFirst() { p.addLine(to: q) }
                    fades.append((p, alpha))
                }
            }
            ctx.stroke(solid, with: .color(casing), style: StrokeStyle(lineWidth: casingWidth, lineCap: .butt, lineJoin: .round))
            for (p, a) in fades { ctx.stroke(p, with: .color(casing.opacity(a)), style: StrokeStyle(lineWidth: casingWidth, lineCap: .butt, lineJoin: .round)) }
            ctx.stroke(solid, with: .color(ink), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, lineJoin: .round))
            for (p, a) in fades { ctx.stroke(p, with: .color(ink.opacity(a)), style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt, lineJoin: .round)) }
        }
    }
}

/// The story-sized card (Map, Route only or Stats only), drawn at 1080 × 1920 like Android's WalkShareCard.card:
/// logo and wordmark, the kind of walk in a gold pill, the map panel, the distance large, then time, steps and pace.
struct WalkCardArt: View {
    let p: WalkSharePicture
    let mapImage: UIImage?
    /// The route's points inside the panel (nil: no route on this card).
    let routePoints: [[CGPoint]]?

    private let m: CGFloat = 72
    /// The width inside the side margins (1080 − 2 × 72).
    private let inner: CGFloat = 936
    private var gold: Color { WalkShareCard.gold }
    private var ink: Color { WalkShareCard.ink }

    var body: some View {
        let box = WalkShareCard.box
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0x0B1530), Color(hex: 0x1E2F5C)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [gold.opacity(0.180), gold.opacity(0)], center: UnitPoint(x: 0.5, y: 1.02), startRadius: 0, endRadius: 810)

            header

            panel.frame(width: box.width, height: box.height)
                .clipShape(RoundedRectangle(cornerRadius: 44))
                .overlay(RoundedRectangle(cornerRadius: 44).strokeBorder(gold.opacity(0.431), lineWidth: 2.5))
                .position(x: box.midX, y: box.midY)
            if p.showsRoute {
                Text(verbatim: tr("Start and end hidden for privacy")).font(.system(size: 23)).foregroundStyle(ink.opacity(0.549))
                    .frame(width: 1000).position(x: 540, y: box.maxY + 32)
            }

            // The distance, large, in the person's unit.
            (Text(verbatim: tr(p.stats.distanceText)).font(.system(size: 168, weight: .bold, design: .serif)).foregroundColor(ink)
             + Text(verbatim: " " + p.stats.unit.short).font(.system(size: 60, weight: .bold)).foregroundColor(gold))
                .lineLimit(1).minimumScaleFactor(0.5).frame(width: 936).position(x: 540, y: 1244)

            columns.frame(width: inner, height: 120).position(x: 540, y: 1418)

            faithOrLine.frame(width: inner).position(x: 540, y: 1600)

            footer.frame(width: inner, height: 140).position(x: 540, y: 1794)
        }
        .frame(width: 1080, height: 1920)
    }

    private var header: some View {
        ZStack(alignment: .topLeading) {
            WalkCardMark(faith: p.faith).frame(width: 92, height: 92).position(x: 118, y: 118)
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: "HOLYSTEPS").font(.system(size: 34, weight: .bold)).tracking(7.5).foregroundStyle(ink)
                Text(verbatim: p.dateLine).font(.system(size: 26)).foregroundStyle(ink.opacity(0.725)).lineLimit(1)
            }
            .frame(width: 560, alignment: .leading).position(x: 468, y: 120)
            Text(verbatim: tr(p.kicker).uppercased()).font(.system(size: 24, weight: .bold)).tracking(5.3).foregroundStyle(gold)
                .lineLimit(1).padding(.horizontal, 24).frame(height: 52)
                .background(Capsule().fill(gold.opacity(0.118)))
                .overlay(Capsule().strokeBorder(gold.opacity(0.588), lineWidth: 2))
                .frame(width: inner, alignment: .trailing).position(x: 540, y: 118)
        }
        .frame(width: 1080, height: 214)
    }

    @ViewBuilder private var panel: some View {
        let size = WalkShareCard.box.size
        ZStack {
            Color(hex: LabelFreeStyle.land)
            if let routePoints, !routePoints.isEmpty {
                if let mapImage { Image(uiImage: mapImage).resizable().frame(width: size.width, height: size.height) }
                // A soft gold glow, a navy casing and the gold line (ends fade, no start or finish dots).
                WalkRouteLines(lines: routePoints, casing: gold.opacity(0.188), ink: .clear, casingWidth: 38, lineWidth: 0)
                WalkRouteLines(lines: routePoints, casing: WalkShareCard.navy.opacity(0.9), ink: gold, casingWidth: 24, lineWidth: 12)
                if mapImage != nil {
                    Text(verbatim: LabelFreeMap.attribution).font(.system(size: 19)).foregroundStyle(ink.opacity(0.745))
                        .padding(.horizontal, 13).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 14).fill(WalkShareCard.navy.opacity(0.6)))
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            } else {
                // No route on the picture: a quiet panel with the HolySteps emblem and soft gold rings.
                ForEach(0..<3, id: \.self) { i in
                    let r: CGFloat = [380, 300, 220][i], a: Double = [0.102, 0.157, 0.235][i]
                    Circle().stroke(gold.opacity(a), lineWidth: 2).frame(width: r * 2, height: r * 2)
                }
                WalkCardMark(faith: p.faith).frame(width: 300, height: 300)
            }
        }
    }

    private var columns: some View {
        let cols = WalkShareCard.columns(p.stats)
        return HStack(spacing: 0) {
            ForEach(Array(cols.enumerated()), id: \.offset) { i, c in
                HStack(spacing: 0) {
                    if i > 0 { Rectangle().fill(gold.opacity(0.235)).frame(width: 2, height: 102) }
                    VStack(spacing: 10) {
                        Text(verbatim: c.value).font(.system(size: 62, weight: .bold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.4)
                        Text(verbatim: WalkShareCard.word(c.label)).font(.system(size: 23, weight: .bold)).tracking(4).foregroundStyle(gold.opacity(0.863))
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 12).frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Faith (Faith in Fitness on, Prayer Walks): prayer and a verse. Otherwise the card's quiet line.
    private var faithOrLine: some View {
        VStack(spacing: 14) {
            if let line = p.prayerLine {
                Text(verbatim: tr(line)).font(.system(size: 38, weight: .bold, design: .serif)).foregroundStyle(gold).lineLimit(1).minimumScaleFactor(0.5)
            }
            if let v = p.verse {
                Text(verbatim: "\u{201C}" + tr(v.text) + "\u{201D}").font(.system(size: 31, design: .serif)).italic().foregroundStyle(ink.opacity(0.882))
                    .multilineTextAlignment(.center).lineLimit(3).lineSpacing(4).padding(.horizontal, 20)
                Text(verbatim: tr(v.ref)).font(.system(size: 25, weight: .bold)).tracking(2.5).foregroundStyle(gold)
            } else if p.prayerLine == nil {
                Text(verbatim: tr(p.line)).font(.system(size: 36, design: .serif)).foregroundStyle(gold).multilineTextAlignment(.center)
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: tr("Get HolySteps free:")).font(.system(size: 26)).foregroundStyle(ink.opacity(0.784))
                Text(verbatim: "holysteps.org/get").font(.system(size: 30, weight: .bold)).foregroundStyle(gold)
            }
            Spacer()
            if let qr = QR.image(ShareLinks.text(.walk)) {
                Image(uiImage: qr).interpolation(.none).resizable().frame(width: 124, height: 124)
                    .padding(8).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// The HolySteps emblem on a card. The emblem carries a cross, so with Faith in Fitness Off (and in Wellness) the card
/// shows a plain gold walking mark instead (S2: no crosses on a Fitness share card).
struct WalkCardMark: View {
    let faith: Bool
    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            if faith, let logo = UIImage(named: "brand_logo") {
                Image(uiImage: logo).resizable().interpolation(.high).frame(width: d, height: d)
            } else {
                ZStack {
                    Circle().fill(Color(hex: 0x1E2F5C))
                    Circle().strokeBorder(WalkShareCard.gold, lineWidth: max(2, d * 0.04))
                    Image(systemName: "figure.walk").resizable().scaledToFit().foregroundStyle(WalkShareCard.gold).frame(width: d * 0.48, height: d * 0.48)
                }
                .frame(width: d, height: d)
            }
        }
    }
}

/// A see-through picture: the route and the numbers, with a soft shadow so it reads on any photo. 1080 × 1350.
struct WalkStickerArt: View {
    let p: WalkSharePicture
    var body: some View {
        let shadow = Color.black.opacity(0.6)
        VStack(spacing: 0) {
            WalkRouteLines(lines: WalkShareCard.fit(p.pieces, in: CGRect(x: 0, y: 0, width: 900, height: 900), pad: 70),
                           casing: Color.black.opacity(0.6), ink: .white, casingWidth: 26, lineWidth: 14)
                .frame(width: 900, height: 900).padding(.top, 40)
            Text(verbatim: p.distance).font(.system(size: 96, weight: .bold)).foregroundStyle(.white).shadow(color: shadow, radius: 8, y: 2)
                .padding(.top, 20)
            Text(verbatim: p.detail).font(.system(size: 42)).foregroundStyle(.white).shadow(color: shadow, radius: 8, y: 2)
            if let pace = p.stats.paceText {
                Text(verbatim: "\(pace) /\(p.stats.unit.short)").font(.system(size: 36)).foregroundStyle(.white).shadow(color: shadow, radius: 8, y: 2)
            }
            Text(verbatim: tr(p.kicker).uppercased() + " · HOLYSTEPS").font(.system(size: 30, weight: .bold)).foregroundStyle(WalkShareCard.gold)
                .shadow(color: shadow, radius: 8, y: 2).padding(.top, 14)
            Spacer(minLength: 0)
        }
        .frame(width: 1080, height: 1350)
    }
}
