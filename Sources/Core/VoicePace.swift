import SwiftUI

/// How fast recorded voices speak (Grace's prayers, talks and stories, the sermons, coach cues). The Bible reader has
/// its own speed control and is not affected. The person's choice in Profile wins; until they choose, the pace set on
/// the server is used (app-versions.json "voicePace"), so a voice that sounds rushed can be slowed for everyone.
enum VoicePace: String, CaseIterable, Identifiable {
    case slower, normal, faster
    var id: String { rawValue }
    var label: String { switch self { case .slower: return "Slower"; case .normal: return "Normal"; case .faster: return "Faster" } }
    var rate: Float { switch self { case .slower: return 0.85; case .normal: return 1.0; case .faster: return 1.15 } }

    private static let choiceKey = "voicePaceChoice", serverKey = "voicePaceServer"

    static var choice: VoicePace? {
        get { UserDefaults.standard.string(forKey: choiceKey).flatMap(VoicePace.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: choiceKey) }
    }

    /// The rate every recorded voice plays at.
    static var current: Float {
        if let c = choice { return c.rate }
        let s = UserDefaults.standard.float(forKey: serverKey)
        return s >= 0.7 && s <= 1.3 ? s : 1.0
    }

    /// Reads the pace set on the server (kept for next time; nothing changes if it can't be reached).
    static func sync() async {
        guard let url = URL(string: "https://holysteps.org/holysteps/api/app-version"),
              let (d, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let p = j["voicePace"] as? Double, p >= 0.7, p <= 1.3 else { return }
        UserDefaults.standard.set(Float(p), forKey: serverKey)
    }
}

/// Profile › Voice pace: three choices in one rounded row.
struct VoicePaceToggle: View {
    @State private var choice = VoicePace.choice
    var body: some View {
        HStack(spacing: 4) {
            ForEach(VoicePace.allCases) { p in
                let on = choice == p || (choice == nil && abs(VoicePace.current - p.rate) < 0.01)
                Button { choice = p; VoicePace.choice = p } label: {
                    T(p.label).font(.hs(13, .semibold)).foregroundStyle(on ? HS.onGold : HS.text)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldFill : AnyShapeStyle(Color.clear)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(0.24)))
    }
}
