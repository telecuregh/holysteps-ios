import SwiftUI

// Ported from Android's ui/components/Components.kt, SubTabs.kt and ToolGrid.kt (Harmony dark).

/// Android's GlassCard in Harmony: see-through frosted glass — a faint white veil over the page, a sheen from the
/// top-left, an optional colored corner glow, and a hairline edge that is brighter at the top. Radius 20, padding 16.
struct GlassCard<Content: View>: View {
    var glow: Color? = nil
    /// The warm, brighter glass used for the main card on a screen.
    var warm = false
    var padding: CGFloat = 16
    let content: Content

    init(glow: Color? = nil, warm: Bool = false, padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.glow = glow; self.warm = warm; self.padding = padding; self.content = content()
    }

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
                        // Canvas Light: plain white frosted glass over the cool ivory page — no colored corner
                        // accents, just light and (when given) the card's own glow.
                        ZStack {
                            Color.white.opacity(warm ? 0.52 : 0.44)
                            if let glow {
                                RadialGradient(colors: [glow.opacity(0.70), .clear], center: UnitPoint(x: 0.12, y: 0.10), startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.30), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.5, y: 0.7))
                        }
                    case .sea:
                        // Sea: slate glass over the ring pattern, the same on every card.
                        ZStack {
                            Color(hex: 0x1E2A36).opacity(warm ? 0.70 : 0.64)
                            if let glow {
                                RadialGradient(colors: [glow.opacity(0.28), .clear], center: UnitPoint(x: 0.12, y: 0.08), startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.8))
                        }
                    case .dark:
                        ZStack {
                            Color.white.opacity(warm ? 0.08 : 0.065)
                            if warm {
                                RadialGradient(colors: [Color(hex: 0xC89A6E).opacity(0.30), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: w * 0.75)
                                RadialGradient(colors: [Color(hex: 0xB98A7A).opacity(0.22), .clear], center: UnitPoint(x: 0.18, y: 0.75), startRadius: 0, endRadius: w * 0.45)
                            }
                            if let glow {
                                RadialGradient(colors: [glow.opacity(0.45), .clear], center: UnitPoint(x: 0.12, y: 0.08), startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.8))
                        }
                    case .canvasDark:
                        // Canvas Dark: Dark's same frosted-glass structure, with the navy page's cooler gold/slate warm glow.
                        ZStack {
                            Color.white.opacity(warm ? 0.08 : 0.065)
                            if warm {
                                RadialGradient(colors: [Color(hex: 0xE8D4B0).opacity(0.26), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: w * 0.75)
                                RadialGradient(colors: [Color(hex: 0x3A4A5C).opacity(0.30), .clear], center: UnitPoint(x: 0.18, y: 0.75), startRadius: 0, endRadius: w * 0.45)
                            }
                            if let glow {
                                RadialGradient(colors: [glow.opacity(0.45), .clear], center: UnitPoint(x: 0.12, y: 0.08), startRadius: 0, endRadius: w * 0.85)
                            }
                            LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.8))
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: edge, startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    private var edge: [Color] {
        switch HS.mode {
        case .canvasLight: warm ? [Color(hex: 0xD9C7A8), Color(hex: 0x8A6330).opacity(0.5)] : [Color.white.opacity(0.95), Color(hex: 0xE0E4E8)]
        case .sea: [Color(hex: 0xD4BC9E).opacity(warm ? 0.8 : 0.6), Color(hex: 0xD4BC9E).opacity(0.32)]
        case .dark: warm ? [Color(hex: 0xD9B49F).opacity(0.55), Color(hex: 0xD9B49F).opacity(0.22)] : [Color.white.opacity(0.22), Color.white.opacity(0.07)]
        case .canvasDark: warm ? [Color(hex: 0xE8D4B0).opacity(0.55), Color(hex: 0xE8D4B0).opacity(0.22)] : [Color.white.opacity(0.22), Color.white.opacity(0.07)]
        }
    }
}

/// Android's HarmonyIconBadge: a dark glass circle with the icon in warm gold.
struct IconBadge: View {
    let symbol: String
    var size: CGFloat = 36
    /// The color the badge stands for. Harmony Dark (and Canvas Dark) draws every badge in gold and leaves the color
    /// to the card's glow; Canvas Light fills a deep circle of it with a white icon.
    var tint: UInt32 = 0xD8B27A
    var body: some View {
        ZStack {
            switch HS.mode {
            case .dark, .sea, .canvasDark:
                Circle().fill(RadialGradient(colors: [Color.white.opacity(0.10), Color.black.opacity(0.30)], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .regular)).foregroundStyle(Color(hex: 0xE8C79E))
            case .canvasLight:
                let deep = HS.lightReadable(tint)
                Circle().fill(RadialGradient(colors: [deep.opacity(0.85), deep], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1)
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .regular)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Android's GoldPlayBadge.
struct GoldPlayBadge: View {
    var symbol = "play.fill"
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xF1D7A8), HS.goldButton, Color(hex: 0xB98C52)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(HS.onGold)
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

/// Android's ProgressBar in Harmony: 6 high, a violet → peach → green fill on a faint track.
struct HSProgressBar: View {
    let progress: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.10))
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [HS.faith, HS.peach, HS.body], startPoint: .leading, endPoint: .trailing))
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
    /// The plan words ("🔒 Faith plan") when this is a paid feature the person can't use yet: grayed out, not tappable.
    var locked: String? = nil
    var id: String { title }
}

extension View {
    /// A paid feature the person can't use yet: grayed out, can't be tapped, and read out as unavailable.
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

    var body: some View {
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
                            T(all ? "Show less" : "See all \(items.count)").font(.hs(13, .semibold)).foregroundStyle(HS.faith).padding(6)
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

    private var face: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Image(systemName: item.symbol).font(.system(size: 17)).foregroundStyle(item.color)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11).fill(item.color.opacity(0.15)))
                Spacer()
                if let b = item.locked ?? item.badge {
                    D(b).font(.hs(10, .bold)).lineLimit(1).foregroundStyle(item.color)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(item.color.opacity(0.12)))
                }
            }
            Spacer().frame(height: 10)
            T(item.title).font(.hs(14, .semibold)).lineSpacing(2).lineLimit(2).foregroundStyle(HS.text).multilineTextAlignment(.leading)
            Spacer().frame(height: 2)
            T(item.sub).font(.hs(12)).lineSpacing(2).lineLimit(2).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.overlay(0.07), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    var body: some View {
        if item.locked != nil {
            face.lockedLook()
        } else if let d = item.destination {
            NavigationLink { d.onAppear { Learning.shared.recordOpen(item.title) } } label: { face }.buttonStyle(.plain)
        } else {
            Button { item.action?() } label: { face }.buttonStyle(.plain)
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
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(HS.text)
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
