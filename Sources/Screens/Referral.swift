import SwiftUI

/// "Give days, get days": the server's referral program (growth.ts). GET /holysteps/api/growth/referral gives this
/// account's code, its share link (holysteps.org/get?r=…) and how many friends joined; POST …/referral/redeem lets a new
/// account type a friend's code. Both people get the server's number of days of Complete. Hidden when the console
/// turns referrals off.
@MainActor
final class ReferralModel: ObservableObject {
    struct Info { let code, link, shareText: String; let days, friendsJoined, rewardsThisMonth, rewardsPending, cap: Int }
    @Published private(set) var info: Info?
    @Published private(set) var enabled = false
    @Published private(set) var loading = false
    @Published var message: String?

    private static let base = "https://holysteps.org/holysteps/api/growth/referral"

    private func send(_ path: String, json: [String: Any]?) async -> (Int, [String: Any])? {
        for attempt in 0..<2 {
            guard let tok = await AccountStore.shared.token(force: attempt == 1), let url = URL(string: Self.base + path) else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            if let json {
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try? JSONSerialization.data(withJSONObject: json)
            }
            guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 && attempt == 0 { continue }
            return (code, ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:])
        }
        return nil
    }

    func load() async {
        loading = true; defer { loading = false }
        guard let (code, j) = await send("", json: nil), code == 200 else { return }
        func n(_ k: String) -> Int { (j[k] as? NSNumber)?.intValue ?? 0 }
        enabled = (j["enabled"] as? Bool) ?? false
        guard let c = j["code"] as? String, let link = j["link"] as? String else { return }
        info = Info(code: c, link: link, shareText: (j["shareText"] as? String) ?? link, days: n("days"),
                    friendsJoined: n("friendsJoined"), rewardsThisMonth: n("rewardsThisMonth"), rewardsPending: n("rewardsPending"), cap: n("cap"))
    }

    func redeem(_ raw: String) async {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { return }
        guard let (status, j) = await send("/redeem", json: ["code": code, "platform": "ios"]) else {
            message = tr("Couldn't reach HolySteps. Try again in a moment."); return
        }
        if status == 200 {
            let days = (j["days"] as? NSNumber)?.intValue ?? 0
            message = days > 0 ? tr("Done. {0} days of Complete were added.").replacingOccurrences(of: "{0}", with: "\(days)") : tr("Thanks. The code was saved.")
            await AccountStore.shared.refreshAccount()
        } else {
            message = (j["error"] as? String).map(tr) ?? tr("This code can't be used on this account.")
        }
    }
}

/// The referral card: share your link, and type a friend's code.
/// With My Faith Family on, the link shared is the family link https://holysteps.org/family#t=TOKEN&r=REF (a fresh token
/// per share): `r` is the same referral ref as before, so the reward works exactly as it did (TREE-CONTRACT 3.1, D5).
struct ReferralCard: View {
    @StateObject private var m = ReferralModel()
    @State private var friendCode = ""
    @State private var shareItems: FFShareItems?

    /// The `r` the server's link carries (its referral ref), or this phone's own ref.
    static func ref(inLink link: String) -> String? {
        URLComponents(string: link)?.queryItems?.first { $0.name == "r" }?.value ?? ShareLinks.refCode
    }

    /// The server's share text with its link swapped for [family] (or the family link added when the text has none).
    static func familyText(_ shareText: String, link: String, family: URL) -> String {
        shareText.contains(link) ? shareText.replacingOccurrences(of: link, with: family.absoluteString) : shareText + " " + family.absoluteString
    }

    var body: some View { TeenGuard(screen: "ReferralCard") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        Group {
            if m.enabled, let i = m.info {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        T("🎁 INVITE A FRIEND").font(.hs(11, .semibold)).tracking(1).foregroundStyle(HS.gold)
                        D(tr("Give {0} days, get {0} days").replacingOccurrences(of: "{0}", with: "\(i.days)")).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                        D(tr("When a friend joins with your link, you both get {0} days of Complete.").replacingOccurrences(of: "{0}", with: "\(i.days)"))
                            .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            D(i.code).font(.system(.callout, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                            Spacer()
                            if FaithFamilyLinks.allowed() {
                                // A fresh family token each time the share sheet opens.
                                Button {
                                    if let family = FaithFamilyLinks.familyLink(ref: Self.ref(inLink: i.link)) {
                                        shareItems = FFShareItems(items: [Self.familyText(i.shareText, link: i.link, family: family)])
                                    }
                                } label: {
                                    T("Share my link").font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                        .padding(.horizontal, 14).padding(.vertical, 8).background(GoldSatin(shape: Capsule()))
                                }
                            } else if let url = URL(string: i.link) {
                                ShareLink(item: url, message: Text(i.shareText)) {
                                    T("Share my link").font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                        .padding(.horizontal, 14).padding(.vertical, 8).background(GoldSatin(shape: Capsule()))
                                }
                            }
                        }
                        if FaithFamilyLinks.allowed() {
                            NavigationLink { FaithFamilyView() } label: {
                                D(FFCopy.tr("See your faith family")).font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 36)
                            }
                        }
                        if i.friendsJoined > 0 {
                            D(tr("Friends who joined: {0}").replacingOccurrences(of: "{0}", with: "\(i.friendsJoined)")).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Divider().opacity(0.3)
                        T("Have a friend's code?").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                        HStack {
                            TextField(tr("Code"), text: $friendCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .font(.hs(14)).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                            Button { let c = friendCode; Task { await m.redeem(c) } } label: {
                                T("Use it").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                            }
                            .disabled(friendCode.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        if let msg = m.message { D(msg).font(.hs(12)).foregroundStyle(HS.gold) }
                    }
                }
            }
        }
        .task { await m.load() }
        .sheet(item: $shareItems) { s in ActivitySheet(items: s.items).presentationDetents([.medium, .large]) }
    }
}

/// Profile → Invite a friend.
struct ReferralView: View {
    var body: some View { TeenGuard(screen: "ReferralView") { teenGuardedBody } }
    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ReferralCard()
                    T("Your link opens the App Store on iPhone and Google Play on Android.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
        .navigationTitle(tr("Invite a friend"))
    }
}
