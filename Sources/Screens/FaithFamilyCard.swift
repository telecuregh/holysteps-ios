import SwiftUI

/// The "My faith family" share card (TREE-CONTRACT.md 3.9): 1080 × 1350, made on this phone with ImageRenderer in the
/// Navy Glass look of the app's other share cards. Counts only: a simple tree (You, up to 12 people you brought, and a
/// small cluster for everyone further down), the line, and the HolySteps wordmark. No names, labels, group names,
/// photos, dates or QR code. The share text carries a fresh family link.
struct FaithFamilyCardArt: View {
    let counts: FaithFamily.Counts

    /// 540 × 675 points, rendered at 2×.
    static let size = CGSize(width: 540, height: 675)

    var body: some View {
        ZStack {
            NavyGlassBackground()
            VStack(spacing: 0) {
                Text(verbatim: FFCopy.tr("My faith family"))
                    .font(.custom("Fraunces-SemiBold", size: 40)).foregroundStyle(NavyGlass.ink)
                    .padding(.top, 54)
                FaithFamilyCardTree(direct: counts.direct, further: counts.further)
                    .frame(width: 440, height: 300)
                    .padding(.top, 26)
                Text(verbatim: FaithFamily.cardLine(counts))
                    .font(.custom("Fraunces-Medium", size: 25)).foregroundStyle(NavyGlass.ink)
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7)
                    .padding(.horizontal, 44).padding(.top, 22)
                Spacer(minLength: 0)
                Rectangle().fill(NavyGlass.gold.opacity(0.35)).frame(height: 1).padding(.horizontal, 44)
                HStack {
                    Text(verbatim: FFCopy.tr("Walking in faith together"))
                        .font(.custom("Inter-SemiBold", size: 14)).foregroundStyle(NavyGlass.gold)
                    Spacer(minLength: 8)
                    Text(verbatim: "HOLYSTEPS").font(.custom("Inter-SemiBold", size: 13)).tracking(3).foregroundStyle(NavyGlass.ink.opacity(0.7))
                }
                .padding(.horizontal, 44).padding(.vertical, 26)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// The card's tree, drawn once: You at the top, a line to each person brought (up to 12), and under them a small dot
/// cluster standing for everyone further down (its size grows with the count, capped).
struct FaithFamilyCardTree: View {
    let direct: Int
    let further: Int

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let you = CGPoint(x: w / 2, y: 40)
            let n = min(direct, 12)
            let perRow = min(n, 6)
            var kids: [CGPoint] = []
            for i in 0..<n {
                let row = i / 6, col = i % 6
                let inRow = row == 0 ? perRow : n - 6
                let x = inRow <= 1 ? w / 2 : 40 + (w - 80) * CGFloat(col) / CGFloat(inRow - 1)
                kids.append(CGPoint(x: x, y: 150 + CGFloat(row) * 62))
            }
            var lines = Path()
            for k in kids {
                let midY = (you.y + k.y) / 2
                lines.move(to: CGPoint(x: you.x, y: you.y + 26))
                lines.addCurve(to: CGPoint(x: k.x, y: k.y - 14), control1: CGPoint(x: you.x, y: midY), control2: CGPoint(x: k.x, y: midY))
            }
            ctx.stroke(lines, with: .color(NavyGlass.gold.opacity(0.45)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: you.x - 26, y: you.y - 26, width: 52, height: 52)), with: .color(NavyGlass.gold))
            for k in kids {
                ctx.fill(Path(ellipseIn: CGRect(x: k.x - 14, y: k.y - 14, width: 28, height: 28)), with: .color(NavyGlass.ink.opacity(0.9)))
            }
            // Everyone further down: a fixed pattern of small dots, more dots for more people (at most 24).
            if further > 0 {
                let dots = min(24, max(3, further))
                let base = CGPoint(x: w / 2, y: kids.last.map { $0.y + 48 } ?? 150)
                for i in 0..<dots {
                    let row = i / 12, col = i % 12
                    let inRow = min(12, dots - row * 12)
                    let x = base.x + (CGFloat(col) - CGFloat(inRow - 1) / 2) * 16
                    let y = base.y + CGFloat(row) * 16
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(NavyGlass.gold.opacity(0.75)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// "Share my faith family": a preview, then the system share sheet with the image and a fresh family link.
struct FaithFamilyCardSheet: View {
    let counts: FaithFamily.Counts
    @State private var image: Image?
    @State private var shareText = ""

    var body: some View {
        HSSheet(title: FFCopy.tr("Share my faith family")) {
            ScrollView {
                VStack(spacing: 16) {
                    let scale: CGFloat = 0.5
                    FaithFamilyCardArt(counts: counts)
                        .scaleEffect(scale)
                        .frame(width: FaithFamilyCardArt.size.width * scale, height: FaithFamilyCardArt.size.height * scale)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(FFCopy.tr("My faith family") + ". " + FaithFamily.cardLine(counts))
                    if let image {
                        ShareLink(item: image, message: Text(shareText), preview: SharePreview(FFCopy.tr("My faith family"), image: image)) {
                            D(FFCopy.tr("Share my faith family")).font(.hs(16, .semibold)).foregroundStyle(HS.onGold)
                                .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                        }
                        .padding(.horizontal, 24)
                    }
                }
                .padding(.vertical, 20)
            }
        }
        .task { render() }
    }

    @MainActor private func render() {
        // One fresh token for this share (3.1), made when the sheet opens.
        if shareText.isEmpty, let url = FaithFamilyLinks.familyLink(ref: ShareLinks.refCode) {
            shareText = FFCopy.fmt("Join my faith family on HolySteps: {0}", url.absoluteString)
        }
        let r = ImageRenderer(content: FaithFamilyCardArt(counts: counts))
        r.scale = 2
        if let ui = r.uiImage { image = Image(uiImage: ui) }
    }
}
