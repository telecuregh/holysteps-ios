import SwiftUI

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
        let resolved = ThemeMode(rawValue: stored) ?? (stored == "light" || stored == "pearl" ? .canvasLight : .canvasDark)
        mode = resolved
        UserDefaults.standard.set(resolved.rawValue, forKey: Self.key)
        HS.mode = mode
    }
}

enum HS {
    static var mode: ThemeMode = .canvasDark
    static var isLight: Bool { mode.isLight }
    static var isCanvas: Bool { mode == .canvasDark || mode == .canvasLight }
    /// Sea: the slate page with interlaced rings, slate glass cards and champagne metal in place of gold.
    static var isSea: Bool { mode == .sea }
    private static func pick(_ dark: UInt32, _ light: UInt32) -> Color { Color(hex: isLight ? light : dark) }

    // Dark matches the Android "Harmony" dark theme; Canvas Dark/Light use Android's CanvasDark/LightPalette.
    static var bgTop: Color {
        switch mode { case .dark: Color(hex: 0x1A1226); case .sea: Color(hex: 0x25313D); case .canvasDark: Color(hex: 0x1A2230); case .canvasLight: Color(hex: 0xF8F9FB) }
    }
    static var bgMid: Color {
        switch mode { case .dark: Color(hex: 0x120D1A); case .sea: Color(hex: 0x1D2732); case .canvasDark: Color(hex: 0x151C28); case .canvasLight: Color(hex: 0xF2F4F7) }
    }
    static var bgBottom: Color {
        switch mode { case .dark: Color(hex: 0x0B0810); case .sea: Color(hex: 0x18212B); case .canvasDark: Color(hex: 0x0F1520); case .canvasLight: Color(hex: 0xE6E9EE) }
    }
    static var card: Color {
        switch mode { case .dark: Color(hex: 0x1C1524); case .sea: Color(hex: 0x1F2A35); case .canvasDark: Color(hex: 0x1A2233); case .canvasLight: Color.white.opacity(Double(0xE8) / 255) }
    }
    /// Edge and gold text: HarmonyGoldEdge on Dark, Android's CanvasDark/LightPalette.goldText on Canvas.
    static var gold: Color {
        switch mode { case .dark: Color(hex: 0xD9B49F); case .sea: Color(hex: 0xD4BC9E); case .canvasDark: Color(hex: 0xE8D4B0); case .canvasLight: Color(hex: 0x8A6330) }
    }
    static var goldButton: Color { Color(hex: isSea ? 0xD4BC9E : 0xD8B27A) }
    static let onGold = Color(hex: 0x1A1208)
    /// HarmonyAccent: soft peach on Dark and Canvas Dark, warm ink on Canvas Light.
    static var peach: Color { mode == .canvasLight ? Color(hex: 0x3A2F33) : (isSea ? Color(hex: 0xECDDC4) : Color(hex: 0xF3D5C0)) }
    /// The Playfair italic accent line (HarmonyItalicAccent).
    static var italic: Color { mode == .canvasLight ? Color(hex: 0x2E2328) : (isSea ? Color(hex: 0xECDDC4) : Color(hex: 0xF3D5C0)) }
    static var text: Color {
        switch mode { case .dark: Color(hex: 0xFAF6F2); case .sea: Color(hex: 0xF3EDE4); case .canvasDark: Color(hex: 0xF5F0E8); case .canvasLight: Color(hex: 0x1A1E28) }
    }
    static var textSecondary: Color {
        switch mode { case .dark: Color(hex: 0xE6DDD5); case .sea: Color(hex: 0xE2DACE); case .canvasDark: Color(hex: 0xD9D0C4); case .canvasLight: Color(hex: 0x3A4050) }
    }
    static var textMuted: Color {
        switch mode { case .dark: Color(hex: 0xC4B9B0); case .sea: Color(hex: 0xD2C9BC); case .canvasDark: Color(hex: 0xA89F93); case .canvasLight: Color(hex: 0x5A6270) }
    }
    static var textSubtle: Color {
        switch mode { case .dark: Color(hex: 0x9F948B); case .sea: Color(hex: 0xB4BAC0); case .canvasDark: Color(hex: 0x7A736A); case .canvasLight: Color(hex: 0x7A8290) }
    }
    /// Card fill: HarmonyCardFill (0xA61C1524) on Dark, Android's CanvasDark/LightPalette bgCard on Canvas.
    static var cardFill: Color {
        switch mode {
        case .dark: Color(hex: 0x1C1524, alpha: Double(0xA6) / 255)
        case .sea: Color(hex: 0x1E2A36, alpha: 0.66)
        case .canvasDark: Color(hex: 0x1A2233, alpha: Double(0xA6) / 255)
        case .canvasLight: Color.white.opacity(Double(0xE8) / 255)
        }
    }
    static let cardSheen = Color(hex: 0xF7E3D4, alpha: Double(0x18) / 255)
    /// Android's SolidSurface for dialogs and sheets (PremiumGlass's canvas-specific override on Canvas).
    static var solidSurface: Color {
        switch mode { case .dark: Color(hex: 0x191322); case .sea: Color(hex: 0x1A242E); case .canvasDark: Color(hex: 0x131B2B); case .canvasLight: Color(hex: 0xF8F9FB) }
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
    static var faith: Color { readable(0x9D7FEA) }
    static var body: Color { readable(0x56B892) }
    static var mind: Color { readable(0x64A5E8) }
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

/// Android's Harmony backdrop (SkyGlass): the plum/navy/ivory gradient per theme, a soft glow near the top and a
/// warm haze toward the middle, with Canvas's sky/haze/glow pulled from HS so each Canvas look gets its own tint.
struct HSBackground: View {
    var body: some View {
        GeometryReader { g in
            if HS.isSea {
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
        return .custom(name, size: size)
    }

    /// Italic text on Android is Playfair Display italic (HarmonySerif).
    static func accent(_ size: CGFloat) -> Font { .custom("PlayfairDisplay-Italic", size: size) }
}

/// Android's HarmonyItalicAccent: the Playfair Display italic accent line in soft peach.
struct ItalicAccent: View {
    let text: String
    var size: CGFloat = 18
    var body: some View {
        D(tr(text)).font(.accent(size)).foregroundStyle(HS.italic)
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
                .background(Capsule().fill(HS.goldButton))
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
