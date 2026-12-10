import SwiftUI

/// One finished Scripture Duel, as the player who shares it saw it. The other player's name is never on the card.
struct DuelShareInfo: Identifiable, Equatable {
    let myScore: Int
    let theirScore: Int
    let tied: Bool
    let rating: Int
    let delta: Int
    let name: String
    /// A challenge result (DuelChallenge): the card then shows the score and the place, never a rating.
    var challenge: Challenge?
    struct Challenge: Equatable {
        let rank: Int?
        let players: Int
        /// The share sentence with the link (the link is never drawn in the picture).
        let shareText: String
    }
    var id: String { "\(myScore)-\(theirScore)-\(tied)-\(rating)-\(delta)-\(name)-\(challenge?.rank ?? 0)-\(challenge?.players ?? 0)" }
}

/// The duel card, in the Navy Glass look of the shared verse images (navy with a blue and a gold glow, a frosted card
/// with a thin gold edge): a gold trophy, "I won a Scripture Duel", the score, a badge with the player's name (if they
/// want it) and rating, 2 Timothy 2:15, and an invitation to duel them. 540 points wide, rendered at 2×: tall
/// (1080 × 1920) for Stories and Status, or square (1080 × 1080) for posts. Same design as Android's DuelWinCard.
struct DuelCardArt: View {
    let info: DuelShareInfo
    let tall: Bool
    let showName: Bool

    // 2 Timothy 2:15, its first clause, word for word from the app's KJV and Reina-Valera 1909.
    private static let verseEN = "Study to shew thyself approved unto God"
    private static let refEN = "2 Timothy 2:15  ·  KJV"
    private static let verseES = "Procura con diligencia presentarte á Dios aprobado"
    private static let refES = "2 Timoteo 2:15  ·  RV 1909"

    private var t: CGFloat { tall ? 1 : 0.72 }   // type size; the square card is smaller
    private var g: CGFloat { tall ? 1 : 0.55 }   // gaps

    /// On the tall card the headline breaks over two lines; its last two words stay together ("Scripture Duel").
    private var headline: String {
        let h = info.challenge != nil ? tr("I played a Scripture Duel challenge") : tr(info.tied ? "We tied a Scripture Duel" : "I won a Scripture Duel")
        guard tall, let space = h.lastIndex(of: " ") else { return h }
        return h.replacingCharacters(in: space...space, with: "\u{00A0}")
    }

    /// "final score", or for a challenge "#2 of 7" / "n.º 2 de 7".
    private var placeLine: String {
        guard let c = info.challenge else { return tr("final score") }
        guard let r = c.rank else { return tr("score") }
        return I18n.shared.spanish ? "n.º \(r) de \(c.players)" : "#\(r) of \(c.players)"
    }

    private var rating: String {
        let change = info.delta > 0 ? "   ▲ \(info.delta)" : info.delta < 0 ? "   ▼ \(-info.delta)" : ""
        return tr("Duel rating \(info.rating)") + change
    }

    var body: some View {
        let es = I18n.shared.spanish
        ZStack {
            NavyGlassBackground()
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Text(tr("Scripture Duel").uppercased()).font(.custom("Inter-SemiBold", size: 12 * t)).tracking(4.5 * t)
                        .foregroundStyle(NavyGlass.gold)
                    DuelTrophy().frame(height: tall ? 115 : 75).padding(.top, 35 * g).padding(.bottom, 26 * g)
                    Text(headline).font(.custom("Fraunces-SemiBold", size: 38 * t)).foregroundStyle(NavyGlass.ink)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                        .frame(maxWidth: tall ? 344 : .infinity)
                    Text(info.challenge != nil ? "\(info.myScore)" : "\(info.myScore) – \(info.theirScore)").font(.custom("Fraunces-SemiBold", size: 70 * t))
                        .foregroundStyle(NavyGlass.gold).padding(.top, 13 * g)
                    Text(placeLine).font(.custom("Inter-Medium", size: 14 * t)).foregroundStyle(NavyGlass.ink.opacity(0.63))
                        .padding(.top, 3 * g)
                    if info.challenge == nil || (showName && !info.name.isEmpty) { badge.padding(.top, 18 * g) }
                    rule.padding(.top, 31 * g)
                    Text("“\(es ? Self.verseES : Self.verseEN)”").font(.custom("Fraunces-Medium", size: 22 * t))
                        .foregroundStyle(NavyGlass.ink.opacity(0.9)).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                        .padding(.top, 20 * g)
                    Text(es ? Self.refES : Self.refEN).font(.custom("Inter-SemiBold", size: 13 * t)).foregroundStyle(NavyGlass.gold)
                        .padding(.top, 8 * g)
                    rule.padding(.top, 24 * g)
                    Text(tr("Think you know the Bible better?")).font(.custom("Inter-Medium", size: 18 * t)).foregroundStyle(NavyGlass.ink)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(.top, 21 * g)
                    Text(tr("Challenge me on HolySteps")).font(.custom("Inter-Bold", size: 20 * t)).foregroundStyle(NavyGlass.gold)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(.top, 7 * g)
                }
                Spacer(minLength: 0)
                rule
                HStack {
                    Text(info.challenge != nil ? tr("Join with the link") : tr("Free on the App Store")).font(.custom("Inter-SemiBold", size: tall ? 13.5 : 12)).foregroundStyle(NavyGlass.gold)
                    Spacer(minLength: 8)
                    Text("HOLYSTEPS").font(.custom("Inter-SemiBold", size: tall ? 12 : 11)).tracking(3).foregroundStyle(NavyGlass.ink.opacity(0.7))
                }
                .padding(.top, tall ? 22 : 16)
            }
            .padding(.top, tall ? 45 : 28).padding(.bottom, tall ? 38 : 24).padding(.horizontal, tall ? 30 : 24)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(NavyGlass.gold.opacity(0.6), lineWidth: 1))
            .padding(.horizontal, tall ? 40 : 28).padding(.vertical, tall ? 75 : 28)
        }
        .frame(width: 540, height: tall ? 960 : 540)
        .environment(\.colorScheme, .dark)
    }

    private var rule: some View { Rectangle().fill(NavyGlass.gold.opacity(0.35)).frame(height: 1) }

    /// "Name · Duel rating 1212 ▲ 12"; the name is left out when hidden or blank.
    private var badge: some View {
        HStack(spacing: 0) {
            if showName && !info.name.isEmpty {
                Text(info.name).font(.custom("Inter-Bold", size: 15.5 * t)).foregroundStyle(NavyGlass.ink).lineLimit(1).truncationMode(.tail)
                if info.challenge == nil { Text("   ·   ").font(.custom("Inter-SemiBold", size: 14.5 * t)).foregroundStyle(NavyGlass.gold) }
            }
            // A challenge card never prints a rating (challenges don't change it): only the name.
            if info.challenge == nil { Text(rating).font(.custom("Inter-SemiBold", size: 14.5 * t)).foregroundStyle(NavyGlass.gold).lineLimit(1).fixedSize() }
        }
        .padding(.horizontal, 19 * t).frame(height: 34 * t)
        .background(Capsule().fill(NavyGlass.gold.opacity(0.11)))
        .overlay(Capsule().strokeBorder(NavyGlass.gold.opacity(0.43), lineWidth: 1))
    }
}

/// A gold line-art trophy with a small cross on the cup and a soft glow behind it. Drawn on a 440 × 302 grid.
struct DuelTrophy: View {
    var body: some View {
        GeometryReader { geo in
            let u = geo.size.height / 302
            let cx = geo.size.width / 2
            let pt = { (x: CGFloat, y: CGFloat) in CGPoint(x: cx + x * u, y: y * u) }
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [NavyGlass.gold.opacity(0.22), NavyGlass.gold.opacity(0)], center: .center, startRadius: 0, endRadius: 170 * u))
                    .frame(width: 340 * u, height: 340 * u)
                    .position(x: cx, y: 115 * u)
                Path { p in
                    p.move(to: pt(-150, 0)); p.addLine(to: pt(150, 0)); p.addLine(to: pt(117, 150)); p.addLine(to: pt(52, 205))
                    p.addLine(to: pt(-52, 205)); p.addLine(to: pt(-117, 150)); p.closeSubpath()
                    // handles: half-ellipses out from the rim
                    p.move(to: pt(-150, 15)); p.addCurve(to: pt(-150, 135), control1: pt(-243.3, 15), control2: pt(-243.3, 135))
                    p.move(to: pt(150, 15)); p.addCurve(to: pt(150, 135), control1: pt(243.3, 15), control2: pt(243.3, 135))
                    p.move(to: pt(0, 205)); p.addLine(to: pt(0, 262))
                    p.addRoundedRect(in: CGRect(x: cx - 95 * u, y: 262 * u, width: 190 * u, height: 40 * u), cornerSize: CGSize(width: 10 * u, height: 10 * u))
                }
                .stroke(NavyGlass.gold, style: StrokeStyle(lineWidth: 8 * u, lineCap: .round, lineJoin: .round))
                Path { p in
                    p.move(to: pt(0, 42)); p.addLine(to: pt(0, 140))
                    p.move(to: pt(-34, 74)); p.addLine(to: pt(34, 74))
                }
                .stroke(NavyGlass.gold, style: StrokeStyle(lineWidth: 6 * u, lineCap: .round))
            }
        }
        .aspectRatio(440 / 302, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// After a duel: see the card, pick its shape and whether your name shows, then share it.
struct DuelShareView: View {
    let info: DuelShareInfo
    @State private var tall = true
    @State private var showName = true
    @State private var image: Image?

    /// A challenge card starts with the name hidden (the person turns it on); a duel win keeps showing it, as before.
    init(info: DuelShareInfo) {
        self.info = info
        _showName = State(initialValue: info.challenge == nil)
    }

    private var shareLine: String {
        if let c = info.challenge { return c.shareText }
        return tr(info.tied ? "We tied a Scripture Duel" : "I won a Scripture Duel") + (info.tied ? " 🤝 " : " 🏆 ")
            + tr("Think you know the Bible better?") + " " + tr("Challenge me on HolySteps") + ": " + ShareLinks.text(.duel)
    }

    var body: some View {
        HSSheet(title: tr(info.challenge != nil ? "Share my result" : info.tied ? "Share the tie" : "Share my win")) {
            ScrollView {
                VStack(spacing: 16) {
                    let scale: CGFloat = tall ? 0.4 : 0.6
                    DuelCardArt(info: info, tall: tall, showName: showName)
                        .scaleEffect(scale)
                        .frame(width: 540 * scale, height: (tall ? 960 : 540) * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(tr("Preview of your duel card"))
                    Picker("", selection: $tall) {
                        Text(tr("Tall · stories and Status")).tag(true)
                        Text(tr("Square · posts")).tag(false)
                    }
                    .pickerStyle(.segmented).padding(.horizontal, 24)
                    if !info.name.isEmpty {
                        Toggle(isOn: $showName) { T("Show my name").font(.hs(15)).foregroundStyle(HS.text) }
                            .tint(HS.goldButton).padding(.horizontal, 24)
                    }
                    if let image {
                        ShareLink(item: image, message: Text(shareLine),
                                  preview: SharePreview(tr(info.challenge != nil ? "I played a Scripture Duel challenge" : info.tied ? "We tied a Scripture Duel" : "I won a Scripture Duel"), image: image)) {
                            T("Share image").font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                                .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                        }
                        .padding(.horizontal, 24)
                    }
                }
                .padding(.vertical, 20)
            }
        }
        .task(id: "\(tall)-\(showName)") { render() }
    }

    @MainActor private func render() {
        let r = ImageRenderer(content: DuelCardArt(info: info, tall: tall, showName: showName))
        r.scale = 2
        if let ui = r.uiImage { image = Image(uiImage: ui) }
    }
}
