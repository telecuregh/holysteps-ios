import SwiftUI
import CryptoKit

/// Android's "Support your partner's cycle" (ui/screens/SupportHerCycle.kt): she sends her partner a code; his phone
/// works out her phase from it, offline. No server and no account link. The code is sealed (AES-256-GCM) with a sharing
/// key she tells her partner herself, in person or on a call, never in the same message, so anyone who sees the text
/// sees only unreadable characters. Inside: her last period start, cycle and period length, her learned luteal length
/// and this cycle's ovulation day (so his screen agrees with hers), whether she's on hormonal birth control, whether she
/// shares fertile days, and an end date. Symptoms, notes and moods are never in it. Old readable "HS-" codes are refused.
/// The byte format is Android's exactly: "HSC-" + base64url(Vault.seal(HMAC(SHA256("holysteps-partner-cycle-v1|" + key),
/// "partner-cycle"), json, "holysteps-partner-cycle-v1")), JSON fields s, c, p, u, f, l, o, h.
enum HerCycleCode {
    struct Share: Equatable {
        let startEpoch: Int64; let cycleLen, periodLen: Int; let untilEpoch: Int64; let fertile: Bool
        var luteal = CycleModel.defaultLuteal; var ovDay = 0; var hormonal = false
    }

    static let prefix = "HSC-"
    private static let context = "holysteps-partner-cycle-v1"
    private static let alphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// A new sharing key: 16 characters (80 bits), the same alphabet as partner invites.
    static func newKey() -> String { PairCrypto.newSecret() }
    /// The key as she reads it out: ABCD-EFGH-JKLM-NPQR.
    static func showKey(_ key: String) -> String {
        stride(from: 0, to: key.count, by: 4).map { i -> String in
            let a = key.index(key.startIndex, offsetBy: i), b = key.index(a, offsetBy: min(4, key.count - i))
            return String(key[a..<b])
        }.joined(separator: "-")
    }
    /// The key from what her partner typed (spaces, dashes and lower case are fine), or nil.
    static func cleanKey(_ input: String) -> String? {
        let k = String(input.uppercased().filter { $0.isLetter || $0.isNumber })
        return k.count == PairCrypto.secretChars && k.allSatisfy { alphabet.contains($0) } ? k : nil
    }

    private static func keyBytes(_ key: String) -> SymmetricKey {
        let digest = Data(SHA256.hash(data: Data("\(context)|\(key)".utf8)))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("partner-cycle".utf8), using: SymmetricKey(data: digest))
        return SymmetricKey(data: Data(mac))
    }

    private static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func unb64url(_ s: String) -> Data? {
        var t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }

    static func encode(_ s: Share, key: String) -> String? {
        let o: [String: Any] = ["s": s.startEpoch, "c": s.cycleLen, "p": s.periodLen, "u": s.untilEpoch, "f": s.fertile,
                                "l": s.luteal, "o": s.ovDay, "h": s.hormonal]
        guard let json = try? JSONSerialization.data(withJSONObject: o),
              let sealed = Backup.seal(keyBytes(key), json, context: context) else { return nil }
        return prefix + b64url(sealed)
    }

    /// The code inside a pasted message, or nil.
    static func find(_ input: String) -> String? {
        input.range(of: #"HSC-[A-Za-z0-9_-]{40,}"#, options: .regularExpression).map { String(input[$0]) }
    }
    /// An old readable code ("HS-…"): refused, she needs to send a new one.
    static func isOldCode(_ input: String) -> Bool { find(input) == nil && input.uppercased().range(of: #"HS-[A-Z0-9.]+-[A-Z0-9]{2}"#, options: .regularExpression) != nil }

    /// The share in [raw] opened with [key], or nil (a wrong key, an old readable code, or a damaged one).
    static func decode(_ raw: String, key: String) -> Share? {
        guard let code = find(raw), let bytes = unb64url(String(code.dropFirst(prefix.count))),
              let plain = Backup.open(keyBytes(key), bytes, context: context),
              let o = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any],
              let s = (o["s"] as? NSNumber)?.int64Value, let c = (o["c"] as? NSNumber)?.intValue,
              let p = (o["p"] as? NSNumber)?.intValue, let u = (o["u"] as? NSNumber)?.int64Value else { return nil }
        return Share(startEpoch: s, cycleLen: min(90, max(15, c)), periodLen: min(12, max(1, p)), untilEpoch: u,
                     fertile: (o["f"] as? Bool) ?? false, luteal: min(17, max(9, (o["l"] as? NSNumber)?.intValue ?? CycleModel.defaultLuteal)),
                     ovDay: (o["o"] as? NSNumber)?.intValue ?? 0, hormonal: (o["h"] as? Bool) ?? false)
    }

    /// Local calendar day as Android's LocalDate.toEpochDay().
    static func epochDay(_ d: Date = Date()) -> Int64 {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let midnight = utc.date(from: c) ?? d
        return Int64((midnight.timeIntervalSince1970 / 86400).rounded(.down))
    }
    static func date(_ epoch: Int64) -> Date {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let c = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(epoch) * 86400))
        return Calendar.current.date(from: c) ?? Date()
    }

    static func cycleDay(_ s: Share, _ today: Int64) -> Int {
        let n = Int64(s.cycleLen)
        return Int((((today - s.startEpoch) % n) + n) % n) + 1
    }
    static func daysToNext(_ s: Share, _ today: Int64) -> Int { s.cycleLen - cycleDay(s, today) + 1 }

    /// The ovulation day on his screen: her forecast's day in the cycle she sent, her luteal length after that.
    private static func ovDay(_ s: Share, _ today: Int64) -> Int {
        let firstCycle = (0..<Int64(s.cycleLen)).contains(today - s.startEpoch)
        return firstCycle && s.ovDay > 0 ? s.ovDay : CycleModel.ovulationDay(cycleLength: s.cycleLen, periodLength: s.periodLen, luteal: s.luteal)
    }
    /// The phase on his screen, the same as hers; no ovulation phases on a hormonal method.
    static func phase(_ s: Share, _ today: Int64) -> CyclePhase {
        let ov = ovDay(s, today)
        return CyclePhase.forDay(cycleDay(s, today), periodLength: s.periodLen, cycleLength: s.cycleLen, luteal: s.cycleLen - ov, hormonal: s.hormonal)
    }
    /// Her likely fertile days (the 5 days before ovulation and the day after), only when she chose to share them.
    static func fertileToday(_ s: Share, _ today: Int64) -> Bool {
        guard s.fertile, !s.hormonal else { return false }
        let ov = ovDay(s, today)
        return (ov - 5...ov + 1).contains(cycleDay(s, today))
    }

    /// On his phone: her code and the key, sealed at rest (SecureStore) like the rest of cycle data.
    static var savedKey: String? { SecureStore.load(String.self, forKey: "herCycleKey") }
    static var saved: Share? {
        guard let code = SecureStore.load(String.self, forKey: "herCycleCode"), let k = savedKey else { return nil }
        return decode(code, key: k)
    }
    static func save(_ code: String?, key: String? = nil) {
        SecureStore.set(code, forKey: "herCycleCode")
        SecureStore.set(code == nil ? nil : key, forKey: "herCycleKey")
    }
    /// On her phone: her sharing key, made once and kept sealed; she can make a new one.
    static var myKey: String {
        if let k = SecureStore.load(String.self, forKey: "herCycleMyKey"), cleanKey(k) != nil { return k }
        return newMyKey()
    }
    @discardableResult static func newMyKey() -> String {
        let k = newKey(); SecureStore.set(k, forKey: "herCycleMyKey"); return k
    }

    static func tips(_ p: CyclePhase) -> [String] {
        switch p {
        case .menstrual: ["Energy is often lowest now and cramps are common. Take something off her list without being asked.",
                          "A heating pad, her favorite snack, or handling dinner says a lot.",
                          "Ask \"What would help today?\", then do that, not what you'd want.",
                          "Pray for her by name today, rest, comfort and strength."]
        case .follicular: ["Energy and mood usually rise this week. A good time for plans, projects and date nights.",
                           "Try something new together, a walk, a class, a new place.",
                           "Read a psalm of thanks together this week."]
        case .ovulation: ["Many women feel most social and confident around now. Compliment her, specifically.",
                          "Plan quality time; she may enjoy being out with friends too.",
                          "Thank God out loud for one thing you love about her."]
        case .luteal: ["In the days before her period, many women feel more tired, bloated or irritable. It's hormones, not you, stay patient.",
                       "Keep plans light, offer comfort food and a quiet night, and pick up extra chores.",
                       "Listen more than you fix.",
                       "Pray for peace and patience for both of you this week."]
        }
    }
}

private struct SmallChip: View {
    let label: String
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            D(tr(label)).font(.hs(12, .semibold)).foregroundStyle(on ? HS.text : HS.textMuted)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.gold.opacity(on ? 1 : 0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// On her Cycle screen: make and send a sealed code; the sharing key goes to her partner separately.
struct SharePartnerCycleCard: View {
    @EnvironmentObject var store: AppStore
    @State private var fertile = false
    @State private var days = 30
    @State private var key = HerCycleCode.myKey

    var body: some View { TeenGuard(screen: "SharePartnerCycleCard") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("💞 Let your partner support you").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T("Send your partner a private code. Their HolySteps shows your phase, when your period is due, and how to support you that week. Your symptoms, notes and moods are never shared.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
                T("You choose how long the code works. A code can't be pulled back once it's sent, so pick the shortest time you're comfortable with. When it ends, your partner sees nothing until you send a new one.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
                if let start = store.periodStarts.max() {
                    HStack(spacing: 6) {
                        ForEach([7, 30, 60], id: \.self) { d in SmallChip(label: "\(d) days", on: days == d) { days = d } }
                    }
                    HStack(spacing: 6) {
                        // Fertile days are offered only while she's trying to conceive with no method (CycleModel).
                        if CycleModel.showsFertilityChances {
                            SmallChip(label: fertile ? "✓ Include fertile days" : "Include fertile days", on: fertile) { fertile.toggle() }
                        }
                        if let code = HerCycleCode.encode(share(start), key: key) {
                            ShareLink(item: tr("Here's my HolySteps cycle code. Open HolySteps → Men's Wellness → Support your partner's cycle and paste it. I'll tell you the sharing key myself:") + "\n" + code) {
                                D(tr("Send code")).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.gold.opacity(0.22), lineWidth: 1))
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        T("Your sharing key").font(.hs(12, .semibold)).foregroundStyle(HS.text)
                        D(HerCycleCode.showKey(key)).font(.system(.callout, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                        T("Tell your partner this key yourself, in person or on a call, never in the same message as the code. Without it the code can't be read.")
                            .font(.hs(10)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                        Button { key = HerCycleCode.newMyKey() } label: { T("Make a new key").font(.hs(11)).foregroundStyle(HS.gold).frame(minHeight: 32) }
                            .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                } else {
                    T("Log your last period first.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                }
            }
        }
    }

    /// What goes in the code: her start, lengths, learned luteal length, this cycle's ovulation day and her method.
    private func share(_ start: Date) -> HerCycleCode.Share {
        let luteal = CycleModel.luteal
        let pred = CycleLogic.predict(lastStart: start, length: store.cycleLength, periodLength: store.periodLength, luteal: luteal)
        let ov = FertilitySigns.shared.ovulation(predicted: pred.ovulation).0
        let ovDay = CycleLogic.days(start, ov) + 1
        return HerCycleCode.Share(startEpoch: HerCycleCode.epochDay(start), cycleLen: store.cycleLength, periodLen: store.periodLength,
                                  untilEpoch: HerCycleCode.epochDay() + Int64(days), fertile: fertile && CycleModel.showsFertilityChances,
                                  luteal: luteal, ovDay: (1...store.cycleLength).contains(ovDay) ? ovDay : 0, hormonal: CycleModel.hormonal)
    }
}

/// On the partner's side: paste the code and type the key, then a daily view of her phase with tips.
struct SupportHerCycleView: View {
    @State private var share = HerCycleCode.saved
    @State private var input = ""
    @State private var keyInput = ""
    @State private var problem: String?

    var body: some View { TeenGuard(screen: "SupportHerCycleView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let today = HerCycleCode.epochDay()
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("💞 PARTNERS").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xF472B6))
                    T("Support your partner's cycle").font(.hs(24)).foregroundStyle(HS.text)
                    T("When your partner shares her code and key, you'll see where she is in her cycle and simple ways to love her well. It stays on your phone.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if let s = share, s.untilEpoch >= today {
                        let day = HerCycleCode.cycleDay(s, today)
                        let phase = HerCycleCode.phase(s, today)
                        let toNext = HerCycleCode.daysToNext(s, today)
                        GlassCard {
                            VStack(alignment: .leading, spacing: 4) {
                                D((s.hormonal ? (phase == .menstrual ? "🌹 " + tr("Bleeding days") : "💊 " + tr("On birth control")) : phase.emoji + " " + tr(phase.label)) + " · " + tr("day \(day)"))
                                    .font(.hs(18, .bold)).foregroundStyle(HS.text)
                                D(tr(phase == .menstrual ? "Her period is likely now." : toNext == 1 ? "Her next period is in about 1 day." : "Her next period is in about \(toNext) days."))
                                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                if HerCycleCode.fertileToday(s, today) {
                                    T("✨ Likely fertile window").font(.hs(12)).foregroundStyle(HS.ink(0xF59E0B))
                                }
                                T("These are predictions from her last period, every cycle varies.").font(.hs(10)).foregroundStyle(HS.textMuted)
                            }
                        }
                        SectionHeader(title: "How to love her this week").padding(.horizontal, -20)
                        ForEach(HerCycleCode.tips(phase), id: \.self) { T("• " + $0).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                        Button { HerCycleCode.save(nil); share = nil; input = ""; keyInput = "" } label: {
                            D(tr("Shared until") + " " + HerCycleCode.date(s.untilEpoch).formatted(date: .numeric, time: .omitted) + " · " + tr("Remove")).font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                    } else {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                if share != nil { T("Her code ended. Ask her for a new one.").font(.hs(12)).foregroundStyle(HS.ink(0xF59E0B)) }
                                T("Paste the code she sent you").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                TextField("HSC-…", text: $input).textInputAutocapitalization(.never).autocorrectionDisabled()
                                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.overlay(0.05)))
                                    .onChange(of: input) { _, _ in problem = nil }
                                T("The sharing key she told you").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                TextField("ABCD-EFGH-JKLM-NPQR", text: $keyInput).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.overlay(0.05)))
                                    .onChange(of: keyInput) { _, _ in problem = nil }
                                if let problem { D(problem).font(.hs(11)).foregroundStyle(HS.ink(0xF43F5E)) }
                                SmallChip(label: "Connect") { connect(today) }
                                T("She makes the code in her HolySteps: Cycle → Let your partner support you.").font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func connect(_ today: Int64) {
        if HerCycleCode.isOldCode(input) { problem = tr("That's an older code. Ask her to send a new one from her Cycle screen, with her sharing key."); return }
        guard let code = HerCycleCode.find(input) else { problem = tr("That code doesn't look right, copy it again from her message."); return }
        guard let k = HerCycleCode.cleanKey(keyInput) else { problem = tr("Type the 16-letter sharing key she told you."); return }
        guard let d = HerCycleCode.decode(code, key: k) else { problem = tr("The code and key don't match. Check the key with her."); return }
        guard d.untilEpoch >= today else { problem = tr("Her code ended. Ask her for a new one."); return }
        HerCycleCode.save(code, key: k); share = d
    }
}
