import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// Profile › Appearance: Android's ThemeMode. Gold, Navy and Bronze were retired there; Sea was added on both.
/// Light and Pearl have since been retired too, replaced by two Canvas looks — Canvas Dark (navy + frosted glass
/// + gold) and Canvas Light (soft cool ivory + white frosted glass) — matching Android's current picker.
enum ThemeMode: String, CaseIterable, Identifiable {
    case dark, sea, canvasDark, canvasLight
    var id: String { rawValue }
    var label: String { switch self { case .dark: "Dark"; case .sea: "Sea"; case .canvasDark: "Canvas Dark"; case .canvasLight: "Canvas Light" } }
    var emoji: String { switch self { case .dark: "🌙"; case .sea: "🌊"; case .canvasDark: "🖤"; case .canvasLight: "🤍" } }
    /// The SF Symbol for the look (Home's theme button), in place of the emoji.
    var symbol: String { switch self { case .dark: "moon"; case .sea: "water.waves"; case .canvasDark: "circle.lefthalf.filled"; case .canvasLight: "sun.max" } }
    /// Canvas Light is the only light look now; Dark, Sea and Canvas Dark are dark.
    var isLight: Bool { self == .canvasLight }
}

/// The chosen look, kept in UserDefaults. Changing it redraws every screen (RootTabView keys its id on it).
final class Appearance: ObservableObject {
    static let shared = Appearance()
    static let key = "themeMode"
    @Published var mode: ThemeMode {
        didSet { HS.mode = mode; UserDefaults.standard.set(mode.rawValue, forKey: Self.key) }
    }
    private init() {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-themeMode"), i + 1 < args.count, let m = ThemeMode(rawValue: args[i + 1]) {
            UserDefaults.standard.set(m.rawValue, forKey: Self.key)
        }
        // "light" and "pearl" are retired raw values from before this install's update; Android's own migration
        // folds both into Canvas Light, so a returning user keeps a light look instead of waking up to Dark.
        let stored = UserDefaults.standard.string(forKey: Self.key) ?? ""
        let resolved = ThemeMode(rawValue: stored) ?? (stored == "light" || stored == "pearl" ? .canvasLight : .dark)
        mode = resolved
        UserDefaults.standard.set(resolved.rawValue, forKey: Self.key)
        HS.mode = mode
    }
}

enum HS {
    static var mode: ThemeMode = .dark
    static var isLight: Bool { mode.isLight }
    static var isCanvas: Bool { mode == .canvasDark || mode == .canvasLight }
    /// Sea: the slate page with interlaced rings, slate glass cards and champagne metal in place of gold.
    static var isSea: Bool { mode == .sea }
    private static func pick(_ dark: UInt32, _ light: UInt32) -> Color { Color(hex: isLight ? light : dark) }

    // Dark is the Flagship look: a deep navy page (no plum), rich navy glass and satin gold. Canvas Light is its light
    // twin: warm alabaster, warm ivory cards and deeper gold. Sea and Canvas Dark keep Android's own palettes.
    static var bgTop: Color {
        switch mode { case .dark: Color(hex: 0x11151F); case .sea: Color(hex: 0x25313D); case .canvasDark: Color(hex: 0x1A2230); case .canvasLight: Color(hex: 0xF1ECE3) }
    }
    static var bgMid: Color {
        switch mode { case .dark: Color(hex: 0x0F131E); case .sea: Color(hex: 0x1D2732); case .canvasDark: Color(hex: 0x151C28); case .canvasLight: Color(hex: 0xEDE7DC) }
    }
    static var bgBottom: Color {
        switch mode { case .dark: Color(hex: 0x0D111B); case .sea: Color(hex: 0x18212B); case .canvasDark: Color(hex: 0x0F1520); case .canvasLight: Color(hex: 0xE8E1D4) }
    }
    static var card: Color {
        switch mode { case .dark: Color(hex: 0x161E33); case .sea: Color(hex: 0x1F2A35); case .canvasDark: Color(hex: 0x1A2233); case .canvasLight: Color(hex: 0xFBF7F0) }
    }
    /// Edge and gold text: the new gold on Dark, Android's CanvasDark/LightPalette.goldText on Canvas. Canvas Light's gold
    /// text is #7A572A, at least 5:1 on its pages and cards (design audit DC-09), and so is its italic accent.
    static var gold: Color {
        switch mode { case .dark: Color(hex: 0xE8CC93); case .sea: Color(hex: 0xD4BC9E); case .canvasDark: Color(hex: 0xE8D4B0); case .canvasLight: Color(hex: 0x7A572A) }
    }
    /// Gold as one flat color (tints, toggles, icons, thin lines). Where gold fills a shape, use goldFill or GoldSatin.
    static var goldButton: Color {
        switch mode { case .sea: Color(hex: 0xD4BC9E); case .canvasLight: Color(hex: 0xD4A95A); default: Color(hex: 0xE2BE76) }
    }
    /// Text and icons on gold.
    static let onGold = Color(hex: 0x2B2110)
    /// HarmonyAccent, now the new gold on Dark and Canvas Dark and a deep gold on Canvas Light (Sea keeps champagne).
    static var peach: Color { mode == .canvasLight ? Color(hex: 0x7E5A2A) : (isSea ? Color(hex: 0xECDDC4) : Color(hex: 0xE8CC93)) }
    /// The Playfair italic accent line (HarmonyItalicAccent); ItalicAccent draws it as metallic gold.
    static var italic: Color { mode == .canvasLight ? Color(hex: 0x7A572A) : (isSea ? Color(hex: 0xECDDC4) : Color(hex: 0xE8CC93)) }
    static var text: Color {
        switch mode { case .dark: Color(hex: 0xFAF6F2); case .sea: Color(hex: 0xF3EDE4); case .canvasDark: Color(hex: 0xF5F0E8); case .canvasLight: Color(hex: 0x17140F) }
    }
    static var textSecondary: Color {
        switch mode { case .dark: Color(hex: 0xE6DDD5); case .sea: Color(hex: 0xE2DACE); case .canvasDark: Color(hex: 0xD9D0C4); case .canvasLight: Color(hex: 0x3A332A) }
    }
    static var textMuted: Color {
        switch mode { case .dark: Color(hex: 0xAEB6C6); case .sea: Color(hex: 0xD2C9BC); case .canvasDark: Color(hex: 0xA89F93); case .canvasLight: Color(hex: 0x5A5348) }
    }
    /// Canvas Dark's subtle text is #918A7E, 4.6 to 5.4:1 on its cards and page (#7A736A was 3.4:1, under WCAG AA).
    static var textSubtle: Color {
        switch mode { case .dark: Color(hex: 0x8F98AA); case .sea: Color(hex: 0xB4BAC0); case .canvasDark: Color(hex: 0x918A7E); case .canvasLight: Color(hex: 0x6E665A) }
    }
    /// Card fill for flat cards, rows, pills and chips: rich navy on Dark, warm sand on Canvas Light, Android's
    /// CanvasDark palette and Sea's slate glass elsewhere.
    static var cardFill: Color {
        switch mode {
        case .dark: Color(hex: 0x1F2740, alpha: 0.96)
        case .sea: Color(hex: 0x1E2A36, alpha: 0.66)
        case .canvasDark: Color(hex: 0x1A2233, alpha: Double(0xA6) / 255)
        case .canvasLight: Color(hex: 0xF1EADF)
        }
    }
    /// The faint rim around cardFill surfaces (rows, pills, tiles) on the rich looks; others keep their neutral overlay.
    static var cardRim: Color {
        switch mode { case .dark: Color.white.opacity(0.08); case .canvasLight: Color(hex: 0xDDD0BA); default: overlay(0.07) }
    }
    static let cardSheen = Color(hex: 0xF7E3D4, alpha: Double(0x18) / 255)
    /// Android's SolidSurface for dialogs and sheets (PremiumGlass's canvas-specific override on Canvas).
    static var solidSurface: Color {
        switch mode { case .dark: Color(hex: 0x161D2E); case .sea: Color(hex: 0x1A242E); case .canvasDark: Color(hex: 0x131B2B); case .canvasLight: Color(hex: 0xFBF7F0) }
    }
    /// The radial accent glow and haze behind the page (Android's SkyGlass glow/haze, canvas-specific).
    static var glow: Color {
        switch mode {
        case .canvasLight: Color.white.opacity(Double(0x50) / 255)
        case .canvasDark: Color(hex: 0x3A4A5C, alpha: Double(0x2A) / 255)
        default: isLight ? Color.white.opacity(Double(0x40) / 255) : Color(hex: 0x9B7785, alpha: Double(0x2E) / 255)
        }
    }
    static var haze: Color {
        switch mode {
        case .canvasLight: Color(hex: 0xA8B4C4, alpha: Double(0x28) / 255)
        case .canvasDark: Color(hex: 0x2A3548, alpha: Double(0x40) / 255)
        default: isLight ? Color(hex: 0xD9A6B6, alpha: Double(0x40) / 255) : Color(hex: 0x7E5A52, alpha: Double(0x47) / 255)
        }
    }
    /// Faith, Body and Mind were once a violet, a green and a blue. Gold over the navy is the app's one accent now, so
    /// all three draw in gold (readable on every look). Cycle keeps its rose, which means period days.
    static var faith: Color { gold }
    static var body: Color { gold }
    static var mind: Color { gold }
    static var cycle: Color { readable(0xE57A9E) }
    /// NeutralOverlay: white on Dark; deep ink (alpha × 1.3) on Light.
    static func overlay(_ a: Double) -> Color { isLight ? Color(hex: 0x1F1B16, alpha: min(1, a * 1.3)) : Color.white.opacity(a) }

    /// Android's Color.readable(): on Light, saturated colors are darkened until they reach 5.6:1 against white; on Dark
    /// and Sea, a color too dim for the cards is lifted until it reads (darkReadable).
    static func readable(_ hex: UInt32) -> Color { isLight ? lightReadable(hex) : darkReadable(hex) }

    /// A text color that reads on every look (WCAG AA, 4.5:1): on Canvas Light it is deepened against the page; on
    /// Dark, Sea and Canvas Dark a mid-tone accent is lifted against the cards. White and near-black are left alone,
    /// because they sit on colored buttons, chips and pictures.
    static func ink(_ hex: UInt32) -> Color {
        let (r, g, b) = (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
        let l = lum(r, g, b)
        if isLight {
            if l >= 0.88 { return Color(hex: hex) }
            return adjust(r, g, b, target: 4.5, against: 0.84, lighten: false)
        }
        return l < 0.10 ? Color(hex: hex) : darkReadable(hex)
    }

    /// On Dark and Sea: lifts a color until it reaches 4.5:1 against the card (Sea's slate glass is lighter than Dark's).
    static func darkReadable(_ hex: UInt32) -> Color {
        let (r, g, b) = (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
        return adjust(r, g, b, target: 4.5, against: isSea ? 0.024 : 0.010, lighten: true)
    }

    private static func lum(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func f(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }

    /// Moves a color's lightness (hue and saturation kept) until its contrast with a background of luminance [against]
    /// reaches [target].
    private static func adjust(_ r: Double, _ g: Double, _ b: Double, target: Double, against bg: Double, lighten: Bool) -> Color {
        func contrast(_ x: (Double, Double, Double)) -> Double {
            let l = lum(x.0, x.1, x.2); return (max(l, bg) + 0.05) / (min(l, bg) + 0.05)
        }
        if contrast((r, g, b)) >= target { return Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var l = (mx + mn) / 2
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        var h = 0.0
        if d > 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) } else { h = 60 * ((r - g) / d + 4) }
            if h < 0 { h += 360 }
        }
        func rgb(_ l: Double) -> (Double, Double, Double) {
            let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
            let (a, bb, cc): (Double, Double, Double)
            switch h { case ..<60: (a, bb, cc) = (c, x, 0); case ..<120: (a, bb, cc) = (x, c, 0); case ..<180: (a, bb, cc) = (0, c, x)
            case ..<240: (a, bb, cc) = (0, x, c); case ..<300: (a, bb, cc) = (x, 0, c); default: (a, bb, cc) = (c, 0, x) }
            return (a + m, bb + m, cc + m)
        }
        var out = (r, g, b)
        while contrast(out) < target && (lighten ? l < 0.97 : l > 0.06) { l += lighten ? 0.02 : -0.02; out = rgb(l) }
        return Color(.sRGB, red: out.0, green: out.1, blue: out.2, opacity: 1)
    }
    static func readable(_ light: UInt32, dark: UInt32) -> Color { Color(hex: isLight ? light : dark) }

    static func lightReadable(_ hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let mx = max(r, g, b), mn = min(r, g, b)
        let l0 = (mx + mn) / 2
        let s = mx == mn ? 0 : (mx - mn) / (1 - abs(2 * l0 - 1))
        func lum(_ r: Double, _ g: Double, _ b: Double) -> Double {
            func f(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
        }
        func contrast(_ r: Double, _ g: Double, _ b: Double) -> Double { 1.05 / (lum(r, g, b) + 0.05) }
        if s < 0.3 || contrast(r, g, b) >= 5.6 { return Color(hex: hex) }
        var h: Double
        let d = mx - mn
        if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { h = 60 * ((b - r) / d + 2) }
        else { h = 60 * ((r - g) / d + 4) }
        if h < 0 { h += 360 }
        func hsl(_ l: Double) -> (Double, Double, Double) {
            let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
            let (a, bb, cc): (Double, Double, Double)
            switch h { case ..<60: (a, bb, cc) = (c, x, 0); case ..<120: (a, bb, cc) = (x, c, 0); case ..<180: (a, bb, cc) = (0, c, x)
            case ..<240: (a, bb, cc) = (0, x, c); case ..<300: (a, bb, cc) = (x, 0, c); default: (a, bb, cc) = (c, 0, x) }
            return (a + m, bb + m, cc + m)
        }
        var l = l0
        var out = (r, g, b)
        while contrast(out.0, out.1, out.2) < 5.6 && l > 0.12 { l -= 0.02; out = hsl(l) }
        return Color(.sRGB, red: out.0, green: out.1, blue: out.2, opacity: 1)
    }
}

// MARK: The rich Flagship look (Dark and Canvas Light)

/// Dark and Canvas Light wear the Flagship look: a deep navy (or warm alabaster) page, rich navy (or warm ivory) glass,
/// satin metal gold, bronze gold for done. Sea and Canvas Dark keep their own looks, so every token here falls back to
/// what those looks drew before. Nothing here moves or blinks.
extension HS {
    static var isRich: Bool { mode == .dark || mode == .canvasLight }

    private static func stops(_ s: [(UInt32, Double)], alpha: Double = 1) -> [Gradient.Stop] {
        s.map { Gradient.Stop(color: Color(hex: $0.0, alpha: alpha), location: $0.1) }
    }

    /// Gold as a fill (buttons, chips, badges, dots): satin metal, bright where the light falls at the upper left and
    /// bronze toward the lower right. Canvas Light: a polished bar, brightest down the middle. Sea keeps its champagne.
    static var goldFill: AnyShapeStyle {
        switch mode {
        case .sea:
            return AnyShapeStyle(Color(hex: 0xD4BC9E))
        case .canvasLight:
            return AnyShapeStyle(LinearGradient(stops: stops([(0xBF9443, 0), (0xDCB765, 0.18), (0xF7E5A8, 0.48), (0xE4C172, 0.76), (0xBE9248, 1)]),
                                                startPoint: .leading, endPoint: .trailing))
        default:
            return AnyShapeStyle(LinearGradient(stops: stops([(0xF7E3B0, 0), (0xEBC984, 0.38), (0xD4A960, 0.72), (0xBD914C, 1)]),
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    /// Gold as an edge or frame: pale gold that turns near white at the middle of each edge and bronze toward the
    /// corners, like the web's conic gold frame. Canvas Light uses a deeper gold so the rim reads on ivory.
    static var goldFrame: AngularGradient {
        let (hi, pale, mid, bronze): (UInt32, UInt32, UInt32, UInt32) = isLight
            ? (0xFFF4D2, 0xE2BB6E, 0xBF9046, 0x93702F)
            : (0xFFF4D2, 0xE9C67E, 0xC89A4F, 0xA9803F)
        var s: [(UInt32, Double)] = []
        for k in 0..<4 {
            let b = Double(k) * 0.25
            s += [(hi, b), (pale, b + 0.05), (mid, b + 0.105), (bronze, b + 0.125), (mid, b + 0.145), (pale, b + 0.2)]
        }
        s.append((hi, 1))
        // 0° is the middle of the right edge; 90° the bottom, 180° the left, 270° the top.
        return AngularGradient(gradient: Gradient(stops: stops(s)), center: .center, startAngle: .degrees(0), endAngle: .degrees(360))
    }

    /// Gold for progress rings and lines: light at the upper left, deepening to bronze.
    static var goldRing: LinearGradient {
        isLight
            ? LinearGradient(stops: stops([(0xE6C072, 0), (0xC8973E, 0.5), (0x94692A, 1)]), startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(stops: stops([(0xF7E3B0, 0), (0xE7C27A, 0.45), (0xB98D48, 1)]), startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// The faint track under a progress ring.
    static var ringTrack: Color { isLight ? Color(hex: 0x1A1E28, alpha: 0.10) : Color.white.opacity(0.10) }

    /// Gold for thin edges and selected outlines (the old HarmonyGoldEdge #D9B49F on Sea and Canvas Dark).
    static var goldEdge: Color {
        switch mode { case .dark: Color(hex: 0xE2BE76); case .canvasLight: Color(hex: 0xC8973E); default: Color(hex: 0xD9B49F) }
    }
    static var goldEdgeHex: UInt32 {
        switch mode { case .dark: 0xE2BE76; case .canvasLight: 0xC8973E; default: 0xD9B49F }
    }
    /// Gold for small text (section labels, plan names): readable on every look.
    static var goldText: Color { isRich ? gold : darkReadable(0xD9B49F) }
    /// The soft peach accent (#F3D5C0) of older screens, now gold on the rich looks.
    static var peachHex: UInt32 {
        switch mode { case .dark: 0xE6C083; case .canvasLight: 0xC8973E; default: 0xF3D5C0 }
    }
    static var peachTone: Color { Color(hex: peachHex) }
    /// Content colors stored as hex (lists made once at launch): the old peach and gold become the new gold on the
    /// rich looks; every other color passes through.
    static func legacy(_ hex: UInt32) -> UInt32 {
        switch hex {
        case 0xF3D5C0: return peachHex
        case 0xD8B27A, 0xD9B49F: return goldEdgeHex
        default: return hex
        }
    }

    /// The always-dark backdrop of night and story screens: deep navy on the rich looks, plum on the others.
    static var deepPage: [Color] {
        isRich ? [Color(hex: 0x11151F), Color(hex: 0x0F131E), Color(hex: 0x0D111B)]
               : [Color(hex: 0x1A1226), Color(hex: 0x120D1A), Color(hex: 0x0B0810)]
    }
    /// The darkest of that backdrop, for scrims and dark panels over pictures.
    static var deepInk: Color { Color(hex: isRich ? 0x0D111B : 0x140C18) }

    /// Round glass buttons over a photo (Home's hero, the walk map): navy glass on Dark, white glass on Canvas Light.
    static var chipFill: Color {
        switch mode { case .dark: Color(hex: 0x1C2230, alpha: 0.86); case .canvasLight: Color.white.opacity(0.82); default: Color(hex: 0x140C18, alpha: 0.55) }
    }
    static var chipEdge: Color {
        switch mode { case .dark: Color(hex: 0x2E3543); case .canvasLight: Color(hex: 0x3A3135, alpha: 0.18); default: Color.white.opacity(0.35) }
    }

    // Pills and secondary buttons
    static var pillFill: Color { Color(hex: isLight ? 0xF1EADF : 0x1F2740) }
    static var pillEdge: Color { isLight ? Color(hex: 0xDDD0BA) : Color.white.opacity(0.08) }
    static var pillText: Color { Color(hex: isLight ? 0x2A2217 : 0xE9ECF3) }

    // Rows in a list of steps (Home's plan): rich navy rows; done rows in deep bronze gold (gold is the one accent).
    static var rowFill: LinearGradient {
        isLight ? LinearGradient(colors: [Color(hex: 0xF1E9DC), Color(hex: 0xEAE1D1)], startPoint: .leading, endPoint: .trailing)
                : LinearGradient(colors: [Color(hex: 0x1F2944), Color(hex: 0x19213A)], startPoint: .leading, endPoint: .trailing)
    }
    static var rowEdge: Color { isLight ? Color(hex: 0xDCCFB8) : Color(hex: 0x7891D2, alpha: 0.16) }
    static var doneFill: LinearGradient {
        isLight ? LinearGradient(colors: [Color(hex: 0xF4E7C9), Color(hex: 0xECDCB8)], startPoint: .leading, endPoint: .trailing)
                : LinearGradient(stops: stops([(0x3A3121, 0), (0x2C271C, 0.7), (0x252119, 1)]), startPoint: .leading, endPoint: .trailing)
    }
    static var doneEdge: Color { isLight ? Color(hex: 0xC8973E, alpha: 0.55) : Color(hex: 0xE2BE76, alpha: 0.45) }
    /// The secondary line on a done row, kept at 4.5:1 or better on the bronze.
    static var doneSub: Color { isLight ? Color(hex: 0x3A332A) : Color(hex: 0xE6DDD5) }
    /// The round check on a done row: a satin gold bead.
    static var doneCheck: RadialGradient {
        let s: [(UInt32, Double)] = isLight ? [(0xF0D08A, 0), (0xC8973E, 0.6), (0x9A7030, 1)] : [(0xF7E3B0, 0), (0xE2BE76, 0.6), (0xBD914C, 1)]
        return RadialGradient(stops: stops(s), center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 16)
    }
    static var doneCheckInk: Color { onGold }
    /// The round mark on a step that isn't done yet.
    static var stepFill: Color { Color(hex: isLight ? 0xEAE0CF : 0x26304A) }
    static var stepEdge: Color { Color(hex: isLight ? 0xD2C3A8 : 0x3A4766) }

    /// Round icon buttons (Home's shortcuts, icon badges): navy (warm sand) with a faint gold rim.
    static var circleFill: LinearGradient {
        isLight ? LinearGradient(colors: [Color(hex: 0xF6EEDF), Color(hex: 0xE9DDC8)], startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
                : LinearGradient(colors: [Color(hex: 0x26304A), Color(hex: 0x19213A)], startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
    }
    static var circleEdge: Color { isLight ? Color(hex: 0xB98C3C, alpha: 0.45) : Color(hex: 0xE2BE76, alpha: 0.30) }

    /// The tab bar: deep navy (warm alabaster) on the rich looks.
    static var tabBarTop: Color { Color(hex: isLight ? 0xF6F1E8 : 0x121828, alpha: 0.97) }
    static var tabBarBottom: Color { Color(hex: isLight ? 0xEFE8DC : 0x0E1322, alpha: 0.99) }

    /// The italic accent line's metallic gold (Sea keeps its flat champagne).
    static var italicStyle: AnyShapeStyle {
        switch mode {
        case .sea: return AnyShapeStyle(italic)
        case .canvasLight: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xA47A38), Color(hex: 0x7C5A25)], startPoint: .top, endPoint: .bottom))
        default: return AnyShapeStyle(LinearGradient(stops: stops([(0xF6E2B4, 0), (0xE3C083, 0.55), (0xC9A262, 1)]), startPoint: .top, endPoint: .bottom))
        }
    }
}

/// Gold as a fill, drawn as satin metal: the light lands on the upper left and the metal deepens to bronze at the lower
/// right, with a fine light line along the top edge and a darker one along the bottom. On Canvas Light it is a polished
/// bar, brightest down the middle, with a soft light from above. Sea keeps its flat champagne. Never animated.
struct GoldSatin<S: InsettableShape>: View {
    let shape: S
    var body: some View {
        if HS.isSea {
            shape.fill(HS.goldButton)
        } else if HS.isLight {
            ZStack {
                shape.fill(HS.goldFill)
                shape.fill(LinearGradient(stops: [.init(color: Color.white.opacity(0.38), location: 0), .init(color: .clear, location: 0.42),
                                                  .init(color: Color(hex: 0x785014, alpha: 0.14), location: 1)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(stops: [.init(color: Color(hex: 0xFFFAE6, alpha: 0.85), location: 0), .init(color: .clear, location: 0.35),
                                                          .init(color: .clear, location: 0.75), .init(color: Color(hex: 0x825A1E, alpha: 0.30), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: Color(hex: 0xAA7D2D, alpha: 0.28), radius: 5, x: 0, y: 3)
        } else {
            ZStack {
                shape.fill(HS.goldFill)
                shape.fill(RadialGradient(colors: [Color(hex: 0xFFF3D2, alpha: 0.32), .clear], center: UnitPoint(x: 0.28, y: 0.15), startRadius: 0, endRadius: 70))
                shape.strokeBorder(LinearGradient(stops: [.init(color: Color(hex: 0xFFF8E4, alpha: 0.6), location: 0), .init(color: .clear, location: 0.3),
                                                          .init(color: .clear, location: 0.7), .init(color: Color(hex: 0x6E4C1E, alpha: 0.4), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.35), radius: 1.5, x: 0, y: 1)
        }
    }
}

extension View {
    /// A pill or secondary button's face. On the rich looks: rich navy (warm sand) with a fine rim; other looks keep
    /// `fallback` (and `edge`, when given).
    func hsPill<S: InsettableShape>(_ shape: S, fallback: Color, edge: Color = .clear) -> some View {
        background {
            if HS.isRich {
                shape.fill(HS.pillFill).overlay(shape.strokeBorder(HS.pillEdge, lineWidth: 1))
            } else {
                shape.fill(fallback).overlay(shape.strokeBorder(edge, lineWidth: 1))
            }
        }
    }
}

/// Android's Harmony backdrop (SkyGlass): the plum/navy/ivory gradient per theme, a soft glow near the top and a
/// warm haze toward the middle, with Canvas's sky/haze/glow pulled from HS so each Canvas look gets its own tint.
struct HSBackground: View {
    var body: some View {
        GeometryReader { g in
            if HS.isRich {
                // The Flagship page: a flat deep navy (warm alabaster on Canvas Light), no plum and no warm horizon glow;
                // on Dark only a very faint cool vignette at the edges.
                ZStack {
                    LinearGradient(stops: [.init(color: HS.bgTop, location: 0), .init(color: HS.bgMid, location: 0.42), .init(color: HS.bgBottom, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                    if !HS.isLight {
                        RadialGradient(colors: [.clear, Color(hex: 0x05070D, alpha: 0.22)], center: .center, startRadius: g.size.width * 0.6, endRadius: g.size.height * 0.8)
                    }
                }
            } else if HS.isSea {
                // Sea: the ring-pattern picture fills the page, a touch darker so text and cards read.
                ZStack {
                    Color(hex: 0x16202A)
                    Image("theme_sea").resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                    // Deep water: the rings stay, the page sinks deeper toward the bottom, with champagne light from above
                    // and a teal glow below (Android: SkyGlass).
                    LinearGradient(colors: [Color(hex: 0x16202A).opacity(0.38), Color(hex: 0x0B1219).opacity(0.70)], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Color(hex: 0xD4BC9E).opacity(0.14), .clear], center: UnitPoint(x: 0.5, y: 0.05), startRadius: 0, endRadius: g.size.width * 0.9)
                    RadialGradient(colors: [Color(hex: 0x3E7C86).opacity(0.16), .clear], center: UnitPoint(x: 0.08, y: 0.8), startRadius: 0, endRadius: g.size.width * 0.8)
                }
            } else {
                ZStack {
                    LinearGradient(colors: [HS.bgTop, HS.bgMid, HS.bgBottom], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [HS.glow, .clear], center: UnitPoint(x: 0.5, y: 0.16), startRadius: 0, endRadius: g.size.width * 0.85)
                    RadialGradient(colors: [HS.haze, .clear], center: UnitPoint(x: 0.5, y: 0.44), startRadius: 0, endRadius: g.size.width * 0.95)
                    if HS.isLight {
                        // Light looks: a lavender glow at the top and a peach one at the bottom, like light through glass.
                        RadialGradient(colors: [Color(hex: 0xD8C3E6).opacity(0.45), .clear], center: UnitPoint(x: 0.05, y: 0.04), startRadius: 0, endRadius: g.size.width * 0.8)
                        RadialGradient(colors: [Color(hex: 0xF2C9A8).opacity(0.35), .clear], center: UnitPoint(x: 0.95, y: 0.92), startRadius: 0, endRadius: g.size.width * 0.9)
                    } else {
                        // Dark looks: a violet aurora at the top right and a soft vignette, for depth.
                        RadialGradient(colors: [Color(hex: 0x6E4FB8).opacity(0.16), .clear], center: UnitPoint(x: 0.9, y: 0.03), startRadius: 0, endRadius: g.size.width * 0.8)
                        RadialGradient(colors: [.clear, Color.black.opacity(0.32)], center: .center, startRadius: g.size.width * 0.55, endRadius: g.size.height * 0.75)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

extension Font {
    /// Android's Harmony type: Inter for all text (Text.kt harmonyAndLinenType). Inter ships Regular, Medium, SemiBold
    /// and Bold, so lighter weights read as Regular and heavier ones as Bold, as they do on Android.
    static func hs(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .medium: name = "Inter-Medium"
        case .semibold: name = "Inter-SemiBold"
        case .bold, .heavy, .black: name = "Inter-Bold"
        default: name = "Inter-Regular"
        }
        // .custom(_:size:) grows and shrinks with Dynamic Type (relative to body); never below the smallest readable size.
        return .custom(name, size: max(size, DynamicType.minimumReadable))
    }

    /// Italic text on Android is Playfair Display italic (HarmonySerif).
    static func accent(_ size: CGFloat) -> Font { .custom("PlayfairDisplay-Italic", size: max(size, DynamicType.minimumReadable)) }

    /// The system font at a size given in points, scaled with the person's Dynamic Type setting (use this instead of
    /// .system(size:), which never scales). Text never goes below the smallest readable size.
    static func scaled(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: DynamicType.points(size), weight: weight, design: design)
    }
}

/// Dynamic Type for fonts given in points (Font.scaled). UIFontMetrics scales like body text does; big display sizes
/// and icons grow less, so large accessibility sizes still fit on screen.
enum DynamicType {
    /// The smallest text the app draws, in points (Apple's smallest text style, Caption 2, is 11 pt).
    static let minimumReadable: CGFloat = 11

    static func points(_ size: CGFloat) -> CGFloat {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        let cap = size >= 28 ? size * 1.35 : size * 2.0
        return max(minimumReadable, min(scaled, cap))
    }
}

/// On the app's root view: redraws everything when the text size changes (Font.scaled reads it when drawn), keeps the
/// largest accessibility sizes to a size the layouts can hold, and turns animations off with Reduce Motion.
struct AccessibilityRoot: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .id(typeSize)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .transaction { t in
                if reduceMotion { t.animation = nil; t.disablesAnimations = true }
            }
    }
}

/// Android's HarmonyItalicAccent: the Playfair Display italic accent line, in metallic gold (champagne on Sea).
struct ItalicAccent: View {
    let text: String
    var size: CGFloat = 18
    var body: some View {
        D(tr(text)).font(.accent(size)).foregroundStyle(HS.italicStyle)
    }
}

/// The HolySteps mark where "working together as one" used to be written: three linked rings (faith, body and the
/// day's rhythm, held together) between two fine lines that fade out. Drawn, so it is sharp at any size; no animation.
/// Same drawing as Android's HarmonyMark.
struct HarmonyMark: View {
    var color: Color? = nil
    var width: CGFloat = 210
    var body: some View {
        let ink = color ?? (HS.isLight ? Color(hex: 0x8A6A2E) : Color(hex: 0xE8C77A))
        Canvas { ctx, size in
            let cy = size.height / 2, cx = size.width / 2
            let r: CGFloat = 7, d = r * 1.22, stroke: CGFloat = 1.4, gap: CGFloat = 7
            let leftEnd = cx - d - r - gap, rightStart = cx + d + r + gap
            var left = Path(); left.move(to: CGPoint(x: 0, y: cy)); left.addLine(to: CGPoint(x: leftEnd, y: cy))
            ctx.stroke(left, with: .linearGradient(Gradient(colors: [ink.opacity(0), ink.opacity(0.85)]),
                                                   startPoint: CGPoint(x: 0, y: cy), endPoint: CGPoint(x: leftEnd, y: cy)), lineWidth: stroke * 0.8)
            var right = Path(); right.move(to: CGPoint(x: rightStart, y: cy)); right.addLine(to: CGPoint(x: size.width, y: cy))
            ctx.stroke(right, with: .linearGradient(Gradient(colors: [ink.opacity(0.85), ink.opacity(0)]),
                                                    startPoint: CGPoint(x: rightStart, y: cy), endPoint: CGPoint(x: size.width, y: cy)), lineWidth: stroke * 0.8)
            let dm: CGFloat = 2.2
            for x in [leftEnd, rightStart] {
                var p = Path()
                p.move(to: CGPoint(x: x, y: cy - dm)); p.addLine(to: CGPoint(x: x + dm, y: cy))
                p.addLine(to: CGPoint(x: x, y: cy + dm)); p.addLine(to: CGPoint(x: x - dm, y: cy)); p.closeSubpath()
                ctx.fill(p, with: .color(ink))
            }
            for (i, x) in [cx - d, cx, cx + d].enumerated() {
                let ring = Path(ellipseIn: CGRect(x: x - r, y: cy - r, width: r * 2, height: r * 2))
                ctx.stroke(ring, with: .color(i == 1 ? ink : ink.opacity(0.8)), lineWidth: i == 1 ? stroke * 1.15 : stroke)
            }
        }
        .frame(width: width, height: 26)
        .accessibilityHidden(true)
    }
}

struct GoldButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            D(tr(title))
                .font(.hs(16, .semibold))
                .foregroundStyle(HS.onGold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(GoldSatin(shape: Capsule()))
        }
    }
}

struct ScreenTitle: View {
    let text: String
    var body: some View {
        D(tr(text))
            .font(.hs(30, .regular))
            .foregroundStyle(HS.text)
    }
}
