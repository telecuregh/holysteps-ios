import SwiftUI

// Ported from Android's ui/components/Components.kt, SubTabs.kt and ToolGrid.kt (Harmony dark).

/// Android's GlassCard in Harmony: see-through frosted glass — a faint white veil over the page, a sheen from the
/// top-left, an optional colored corner glow, and a hairline edge that is brighter at the top. Radius 20, padding 16.
struct GlassCard<Content: View>: View {
    var glow: Color? = nil
    /// The warm, brighter glass used for the main card on a screen (on Dark and Canvas Light: framed in metallic gold).
    var warm = false
    /// Where the card's own glow sits (top left unless a screen asks otherwise).
    var glowAt = UnitPoint(x: 0.12, y: 0.08)
    /// How strong the card's own glow is; nil keeps the look's usual strength.
    var glowOpacity: Double? = nil
    var padding: CGFloat = 16
    /// Gold is the app's one accent: a card's own glow is drawn as soft gold whatever color it was given, unless the
    /// color means something (danger, crisis) and the card keeps it.
    var keepGlowColor = false
    let content: Content

    init(glow: Color? = nil, warm: Bool = false, glowAt: UnitPoint = UnitPoint(x: 0.12, y: 0.08), glowOpacity: Double? = nil,
         padding: CGFloat = 16, keepGlowColor: Bool = false, @ViewBuilder content: () -> Content) {
        self.glow = glow; self.warm = warm; self.glowAt = glowAt; self.glowOpacity = glowOpacity; self.padding = padding
        self.keepGlowColor = keepGlowColor; self.content = content()
    }

    /// The glow actually drawn: the given color only when it is kept, soft gold otherwise.
    private var shownGlow: Color? {
        guard let glow else { return nil }
        return keepGlowColor ? glow : HS.goldButton
    }
    /// A gold glow is half as strong as a colored one was, so it reads as light on the glass, not as a color.
    private func glowAlpha(_ usual: Double) -> Double { (glowOpacity ?? usual) * (keepGlowColor ? 1 : 0.5) }

    private static func stops(_ s: [(UInt32, Double)]) -> [Gradient.Stop] { s.map { Gradient.Stop(color: Color(hex: $0.0), location: $0.1) } }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { g in
                    let w = g.size.width
                    switch HS.mode {
                    case .canvasLight:
                        // Canvas Light: warm ivory glass (the main card glows warm gold from the top), lit at the upper left.
                        ZStack {
                            if warm {
                                LinearGradient(stops: Self.stops([(0xFFF8EC, 0), (0xF4EBDB, 0.6), (0xEFE4D1, 1)]), startPoint: UnitPoint(x: 0.41, y: 0), endPoint: UnitPoint(x: 0.59, y: 1))
                                RadialGradient(colors: [Color(hex: 0xFFDEA0, alpha: 0.6), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: w * 0.73)
                                RadialGradient(colors: [Color(hex: 0xE6C4A0, alpha: 0.45), .clear], center: UnitPoint(x: 0.15, y: 0.85), startRadius: 0, endRadius: w * 0.5)
                            } else {
                                LinearGradient(stops: Self.stops([(0xFCF9F3, 0), (0xF3ECE0, 0.6), (0xEEE5D6, 1)]), startPoint: UnitPoint(x: 0.37, y: 0), endPoint: UnitPoint(x: 0.63, y: 1))
                            }
                            if let glow = shownGlow {
                                RadialGradient(colors: [glow.opacity(glowAlpha(0.30)), .clear], center: glowAt, startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(stops: [.init(color: Color.white.opacity(0.7), location: 0), .init(color: .clear, location: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                    case .sea:
                        // Sea: slate glass over the ring pattern, the same on every card.
                        ZStack {
                            Color(hex: 0x1E2A36).opacity(warm ? 0.70 : 0.64)
                            if let glow = shownGlow {
                                RadialGradient(colors: [glow.opacity(glowAlpha(0.28)), .clear], center: glowAt, startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.8))
                        }
                    case .dark:
                        // Dark: rich navy glass, lit with a faint cool sheen at the upper left. The main card is warm: a
                        // golden glow from the top over deep plum-free navy.
                        ZStack {
                            if warm {
                                LinearGradient(stops: Self.stops([(0x342D20, 0), (0x22251C, 0.6), (0x141815, 1)]), startPoint: UnitPoint(x: 0.41, y: 0), endPoint: UnitPoint(x: 0.59, y: 1))
                                RadialGradient(colors: [Color(hex: 0xD6A05A, alpha: 0.38), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: w * 0.73)
                                RadialGradient(colors: [Color(hex: 0xAA6E5A, alpha: 0.22), .clear], center: UnitPoint(x: 0.18, y: 0.8), startRadius: 0, endRadius: w * 0.47)
                            } else {
                                LinearGradient(stops: Self.stops([(0x252B25, 0), (0x1B211D, 0.6), (0x121613, 1)]), startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
                            }
                            if let glow = shownGlow {
                                RadialGradient(colors: [glow.opacity(glowAlpha(0.40)), .clear], center: glowAt, startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(stops: [.init(color: Color(hex: 0x7896DC, alpha: 0.10), location: 0), .init(color: .clear, location: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                    case .canvasDark:
                        // Canvas Dark: Dark's same frosted-glass structure, with the navy page's cooler gold/slate warm glow.
                        ZStack {
                            Color.white.opacity(warm ? 0.08 : 0.065)
                            if warm {
                                RadialGradient(colors: [Color(hex: 0xE8D4B0).opacity(0.26), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: w * 0.75)
                                RadialGradient(colors: [Color(hex: 0x3A4A5C).opacity(0.30), .clear], center: UnitPoint(x: 0.18, y: 0.75), startRadius: 0, endRadius: w * 0.45)
                            }
                            if let glow = shownGlow {
                                RadialGradient(colors: [glow.opacity(glowAlpha(0.45)), .clear], center: glowAt, startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.8))
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay { rim(shape) }
            .background { depth(shape) }
    }

    /// The card's edge: on the rich looks a top-bright cool rim (warm ivory rim on Canvas Light), and the main card a
    /// metallic gold frame; Sea and Canvas Dark keep their soft gradient edges.
    @ViewBuilder private func rim(_ shape: RoundedRectangle) -> some View {
        if HS.isRich && warm {
            shape.strokeBorder(HS.goldFrame, lineWidth: 1.2)
        } else {
            shape.strokeBorder(LinearGradient(colors: edge, startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
    }

    /// Depth under the card on the rich looks: a soft shadow, and around the gold-framed card a warm glow. Drawn behind
    /// the card so it never touches the text. Sea and Canvas Dark have none, as before.
    @ViewBuilder private func depth(_ shape: RoundedRectangle) -> some View {
        switch HS.mode {
        case .dark:
            if warm {
                ZStack {
                    shape.fill(Color(hex: 0x141815)).shadow(color: Color(hex: 0xF0C878, alpha: 0.45), radius: 4)
                    shape.fill(Color(hex: 0x141815)).shadow(color: Color(hex: 0xE2B460, alpha: 0.22), radius: 11)
                }
            } else {
                shape.fill(Color(hex: 0x121613)).shadow(color: Color.black.opacity(0.35), radius: 13, x: 0, y: 10)
            }
        case .canvasLight:
            if warm {
                ZStack {
                    shape.fill(Color(hex: 0xEFE4D1)).shadow(color: Color(hex: 0xDCAA50, alpha: 0.35), radius: 9)
                    shape.fill(Color(hex: 0xEFE4D1)).shadow(color: Color(hex: 0x6E5528, alpha: 0.16), radius: 12, x: 0, y: 10)
                }
            } else {
                shape.fill(Color(hex: 0xEEE5D6)).shadow(color: Color(hex: 0x6E5528, alpha: 0.14), radius: 12, x: 0, y: 10)
            }
        case .sea, .canvasDark:
            EmptyView()
        }
    }

    private var edge: [Color] {
        switch HS.mode {
        case .canvasLight: [Color.white, Color(hex: 0xD9CBB2)]
        case .sea: [Color(hex: 0xD4BC9E).opacity(warm ? 0.8 : 0.6), Color(hex: 0xD4BC9E).opacity(0.32)]
        case .dark: [Color(hex: 0x96AFEB, alpha: 0.28), Color(hex: 0x5A6EA0, alpha: 0.10)]
        case .canvasDark: warm ? [Color(hex: 0xE8D4B0).opacity(0.55), Color(hex: 0xE8D4B0).opacity(0.22)] : [Color.white.opacity(0.22), Color.white.opacity(0.07)]
        }
    }
}

/// Android's HarmonyIconBadge: a dark glass circle with the icon in warm gold.
struct IconBadge: View {
    let symbol: String
    var size: CGFloat = 36
    /// The color the badge once stood for. Gold is the one accent now, so every look draws the badge in gold (Canvas
    /// Light: a deep gold circle with a white icon); the tint is kept so callers don't change.
    var tint: UInt32 = HS.goldEdgeHex
    var body: some View {
        ZStack {
            switch HS.mode {
            case .dark:
                // Dark: a rich navy bead with a faint gold rim and the icon in the new gold.
                Circle().fill(HS.circleFill)
                Circle().strokeBorder(HS.circleEdge, lineWidth: 1)
                Image(systemName: symbol).font(.scaled(size * 0.42, weight: .regular)).foregroundStyle(HS.gold)
            case .sea, .canvasDark:
                Circle().fill(RadialGradient(colors: [Color.white.opacity(0.10), Color.black.opacity(0.30)], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                Image(systemName: symbol).font(.scaled(size * 0.42, weight: .regular)).foregroundStyle(Color(hex: 0xE8C79E))
            case .canvasLight:
                let deep = HS.lightReadable(HS.goldEdgeHex)
                Circle().fill(RadialGradient(colors: [deep.opacity(0.85), deep], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1)
                Image(systemName: symbol).font(.scaled(size * 0.42, weight: .regular)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// An emoji that served as an icon, drawn as its SF Symbol in gold instead (no emoji in the app's chrome). User
/// content keeps its emoji; this is only for icons the app chose.
struct SymbolIcon: View {
    let emoji: String
    var size: CGFloat = 18
    var fallback = "circle"
    var body: some View {
        Image(systemName: Emoji.symbol(emoji.trimmingCharacters(in: .whitespaces)) ?? fallback)
            .font(.scaled(size)).foregroundStyle(HS.gold).accessibilityHidden(true)
    }
}

/// Android's GoldPlayBadge.
struct GoldPlayBadge: View {
    var symbol = "play.fill"
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            if HS.isSea {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xF1D7A8), HS.goldButton, Color(hex: 0xB98C52)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            } else {
                GoldSatin(shape: Circle())
            }
            Image(systemName: symbol).font(.scaled(size * 0.4, weight: .semibold)).foregroundStyle(HS.onGold)
        }
        .frame(width: size, height: size)
    }
}

/// Android's SectionHeader: a 16 semibold title, with an optional action on the right.
struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var onAction: () -> Void = {}
    var body: some View {
        HStack {
            T(title).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            Spacer()
            if let action { Button(action: onAction) { T(action).font(.hs(13)).foregroundStyle(HS.peach) } }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
    }
}

/// Android's ProgressBar in Harmony: 6 high, a gold fill on a faint track (gold is the one accent).
struct HSProgressBar: View {
    let progress: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.10))
                RoundedRectangle(cornerRadius: 4)
                    .fill(HS.goldRing)
                    .frame(width: g.size.width * min(1, max(0, progress)))
            }
        }
        .frame(height: 6)
        .accessibilityValue(D("\(Int(progress * 100))%"))
    }
}

/// Android's InsightBubble.
struct InsightBubble: View {
    let text: String
    var body: some View {
        T(text).font(.hs(13)).lineSpacing(7).foregroundStyle(HS.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(0.28), lineWidth: 1))
            .padding(.horizontal, 20)
    }
}

/// Android's SubTabs: up to four share the row evenly; more scroll sideways.
struct SubTabs: View {
    let tabs: [String]
    @Binding var selected: Int

    var body: some View {
        let scrolls = tabs.count > 4
        Group {
            if scrolls {
                ScrollView(.horizontal, showsIndicators: false) { row(scrolls: true) }
            } else {
                row(scrolls: false)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.isLight ? Color(hex: 0xEAE3D8) : HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.isLight ? .clear : HS.gold.opacity(0.24), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 20)
    }

    private func row(scrolls: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, label in
                let on = i == selected
                Button { selected = i } label: {
                    T(label).font(.hs(13, on ? .semibold : .medium)).lineLimit(1)
                        .foregroundStyle(on ? (HS.isLight ? HS.text : HS.peach) : HS.textMuted)
                        .padding(.horizontal, scrolls ? 12 : 4).padding(.vertical, 10)
                        .frame(minHeight: 40)
                        .frame(maxWidth: scrolls ? nil : .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? (HS.isLight ? Color(hex: 0xFBF8F3) : HS.goldButton.opacity(0.22)) : .clear))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on && !HS.isLight ? HS.gold.opacity(0.35) : .clear, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
    }
}

/// One feature in a section: icon, a short name, one line of status, and an optional small badge.
struct ToolItem: Identifiable {
    let symbol: String
    let color: Color
    let title: String
    let sub: String
    var badge: String? = nil
    var destination: AnyView? = nil
    var action: (() -> Void)? = nil
    /// The plan words ("🔒 Faith plan") when this is a paid feature the person can't use yet: grayed out, and a tap
    /// opens the plans for that feature ([lockedFeature]) instead of the screen.
    var locked: String? = nil
    var lockedFeature: Feature? = nil
    /// Keeps `color` for the tile's icon when it means something (red for a crisis or safety tool). Every other tile
    /// draws its icon and badge in gold, the app's one accent.
    var keepColor = false
    var id: String { title }
    /// The tile's accent: gold, or the item's own color when it is kept.
    var accent: Color { keepColor ? color : HS.gold }
}

extension View {
    /// Grayed out, can't be tapped, and read out as unavailable. Not for paid features: those open the plans on a tap
    /// (ToolTile, and the rows that show a lock label).
    func lockedLook(_ on: Bool = true) -> some View {
        self.opacity(on ? 0.45 : 1).allowsHitTesting(!on).accessibilityAddTraits(on ? .isStaticText : [])
    }
}

/// Android's ToolSection: a titled two-column grid of compact tiles; longer groups show the first few and "See all".
struct ToolSection: View {
    let title: String
    let items: [ToolItem]
    var subtitle: String? = nil
    var visible = 6
    @State private var all = false

    /// Teen Mode: tiles for screens it hides aren't listed at all (TeenProfile.hiddenTools).
    private var listed: [ToolItem] { items.filter { TeenProfile.showsTool($0.title) } }

    var body: some View {
        let items = listed
        if !items.isEmpty {
            let shown = all || items.count <= visible ? items : Array(items.prefix(visible - visible % 2))
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        T(title).font(.hs(18, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        if let subtitle { T(subtitle).font(.hs(12)).foregroundStyle(HS.textMuted) }
                    }
                    Spacer()
                    if items.count > visible {
                        Button { all.toggle() } label: {
                            T(all ? "Show less" : "See all \(items.count)").font(.hs(13, .semibold)).foregroundStyle(HS.gold).padding(6)
                        }
                    }
                }
                ForEach(0..<((shown.count + 1) / 2), id: \.self) { r in
                    HStack(alignment: .top, spacing: 10) {
                        ToolTile(item: shown[r * 2])
                        if r * 2 + 1 < shown.count { ToolTile(item: shown[r * 2 + 1]) } else { Color.clear.frame(maxWidth: .infinity) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

struct ToolTile: View {
    let item: ToolItem
    @State private var plans = false

    /// Locked: the icon and words are grayed, but the lock label stays at full strength so it can be read.
    private var face: some View {
        let dim = item.locked != nil ? 0.45 : 1.0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Image(systemName: item.symbol).font(.scaled(17)).foregroundStyle(item.accent)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11).fill(item.accent.opacity(0.13)))
                    .opacity(dim)
                Spacer()
                if let b = item.locked ?? item.badge {
                    D(b).font(.hs(10, .bold)).lineLimit(1).foregroundStyle(item.locked != nil ? HS.text : item.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(item.accent.opacity(0.12)))
                }
            }
            Spacer().frame(height: 10)
            Group {
                T(item.title).font(.hs(14, .semibold)).lineSpacing(2).lineLimit(2).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                Spacer().frame(height: 2)
                T(item.sub).font(.hs(12)).lineSpacing(2).lineLimit(2).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
            }
            .opacity(dim)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.cardRim, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    var body: some View {
        if let lock = item.locked {
            // A paid tile stays grayed, but a tap opens the plans for that feature (never a dead tile).
            Button { UsageEvents.lock(item.lockedFeature); plans = true } label: { face }.buttonStyle(.plain)
                .accessibilityLabel(tr(item.title) + ", " + lock)
                .accessibilityHint(tr("Shows the plans"))
                .sheet(isPresented: $plans) { PlansView(feature: item.lockedFeature) }
        } else if let d = item.destination {
            NavigationLink { d.onAppear { Learning.shared.recordOpen(item.title) } } label: { face }.buttonStyle(.plain)
                .accessibilityIdentifier("tool-" + item.id)
        } else {
            Button { item.action?() } label: { face }.buttonStyle(.plain)
                .accessibilityIdentifier("tool-" + item.id)
        }
    }
}

/// Android's ScreenPhoto: a photo across the top of a screen that fades into the page. It takes up 84 points less than
/// its height, so the title below sits in its faded bottom. A screen with several photos shows a different one each
/// day (dailyScreenPhoto: name, name_2, name_3 …).
struct ScreenPhoto: View {
    let name: String
    var height: CGFloat = 210
    var overlap: CGFloat = 84

    static func daily(_ name: String, epochDay: Int = Int(Date().timeIntervalSince1970 / 86_400)) -> String {
        var all = [name]
        for i in 2...9 { if UIImage(named: "\(name)_\(i)") != nil { all.append("\(name)_\(i)") } else { break } }
        return all[epochDay % all.count]
    }

    var body: some View {
        Color.clear.frame(height: height).frame(maxWidth: .infinity)
            .overlay { Image(Self.daily(name)).resizable().scaledToFill() }
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(height: height - overlap, alignment: .top)
            .accessibilityHidden(true)
    }
}

/// A back button for screens that hide the navigation bar (for their full-height header), which also hides the
/// system back button and the swipe back. Shown only when the screen was opened from another one, never on a tab's
/// own first screen.
struct HSBackButton: ViewModifier {
    @Environment(\.isPresented) private var presented
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        ZStack(alignment: .topLeading) {
            content
            if presented {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.scaled(17, weight: .semibold)).foregroundStyle(HS.text)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(HS.cardFill))
                        .overlay(Circle().strokeBorder(HS.gold.opacity(0.3), lineWidth: 1))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Back"))
                .padding(.leading, 12).padding(.top, 2)
            }
        }
    }
}

extension View {
    /// Adds HSBackButton; use with `.toolbar(.hidden, for: .navigationBar)`.
    func hsBackButton() -> some View { modifier(HSBackButton()) }
}
