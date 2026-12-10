import SwiftUI

/// Shown before anything else until the current Terms of Service and Privacy Policy have been accepted, and again whenever
/// either is updated ([Legal.version] changes). Same version string and the same Firestore record (consents/{uid}) as the
/// Android app, so an account's acceptance is one fact on both phones.
enum Legal {
    /// Dec 8: 18+ everywhere, and health-data consent no longer bundled into "I agree" (everyone accepts again).
    static let version = "2026-12-08.1"
    static let lastUpdated = "December 8, 2026"
    /// The website is the full, binding text; the app shows a short summary and links to it.
    static let termsURL = URL(string: "https://holysteps.org/terms")!
    static let privacyURL = URL(string: "https://holysteps.org/privacy")!
    static let healthDataURL = URL(string: "https://holysteps.org/privacy#consumer-health-data")!
    /// The one line under "I agree": age and the two documents only. Health data has its own separate consent.
    static let agreeLine = "By tapping “I agree” you confirm you are at least 18 years old and accept the Terms of Service and Privacy Policy."
    /// Teen Mode (ages 13–17, legal drafts §3.1): the teen accepts in Teen Mode, and a parent who lets them use it agrees
    /// on the teen's behalf. No account is created.
    static let teenAgreeLine = "By tapping “I agree” you confirm you are 13 to 17, will use HolySteps in Teen Mode, and accept the Terms of Service and Privacy Policy. If a parent or guardian lets you use HolySteps, they agree to these Terms for you."
    static var agreeLineNow: String { TeenProfile.isTeen ? teenAgreeLine : agreeLine }
    /// Health data, kept apart from accepting the Terms (Washington's My Health My Data Act: agreeing to general terms
    /// isn't consent). Nothing health-related leaves the phone without its own yes, asked right when it's needed.
    static let healthDataNote = "Your health information (such as cycle, pregnancy, mood, sleep and activity) stays on this phone. Agreeing to the Terms doesn't give consent to share it: before any of it leaves your phone, for example a step total for a group, HolySteps asks you separately, and you can say no."
    private static let acceptedKey = "legalAcceptedVersion"
    private static let syncedKey = "legalSyncedVersion"

    static var accepted: Bool { UserDefaults.standard.string(forKey: acceptedKey) == version }
    static func accept() { UserDefaults.standard.set(version, forKey: acceptedKey) }

    /// Writes the acceptance to the account once it has a signed-in identity. Safe to call often.
    static func syncIfNeeded() async {
        guard accepted, UserDefaults.standard.string(forKey: syncedKey) != version,
              let uid = await AccountStore.shared.uid else { return }
        let app = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").prefix(24)
        do {
            try await Firestore.commit([.set("consents/\(uid)", [
                "uid": .string(uid), "version": .string(version),
                "acceptedAt": .int(Firestore.nowMs), "appVersion": .string(String(app))
            ], mustNotExist: false)])
            UserDefaults.standard.set(version, forKey: syncedKey)
        } catch { /* tried again next launch */ }
    }
}

enum ConsentText {
    /// REVIEW.md 1.2 rows 12 and 14: Google's sign-in service records when an account was created and last signed in, so
    /// "no log of when you open the app" was more than is true.
    static let activity = "HolySteps keeps no list of the screens you use or of where you connect from. It keeps your plan, your sign-in and anonymous usage counts; if you sign in with Google, Apple or email, Google's sign-in service also records that email and when the account was created and last signed in."
}

struct ConsentGateView: View {
    var onAccept: () -> Void
    @Environment(\.openURL) private var openURL
    /// The full privacy words, open once "Read more" is tapped.
    @State private var more = false

    /// The privacy lines behind "Read more": the whole promise as it stands now, then what stays on the phone and what
    /// the account keeps.
    static func privacyLines(_ promise: [String]) -> [String] {
        promise + ["Your health, cycle, journal and Freedom information stays on your phone unless you choose to share it.",
                   ConsentText.activity,
                   "Account activity never includes anything you write, log, pray or listen to. Nothing is sold or used for ads."]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("👣").font(.scaled(44)).padding(.top, 60)
                T("Before you begin").font(.hs(24, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                D(tr("Please read and accept the HolySteps Terms of Service and Privacy Policy. Updated \(Legal.lastUpdated)."))
                    .font(.hs(14)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 10) {
                    // The first privacy words a new person reads: a warm summary, and the full words one tap away.
                    HStack(alignment: .top, spacing: 10) {
                        Text("•").foregroundStyle(HS.textMuted)
                        VStack(alignment: .leading, spacing: 8) {
                            T(PrivacyPromise.summary).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            if more {
                                ForEach(Self.privacyLines(PrivacyPromise.lines), id: \.self) { (line: String) in
                                    T(line).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                }
                            }
                            Button { more.toggle() } label: {
                                T(more ? "Show less" : "Read more").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ForEach([TeenProfile.isTeen ? "Teen Mode has no community features, AI chat, location sharing or website purchases, and you don't need an account."
                                : "Community spaces have zero tolerance for objectionable content or abusive people. You can report or block anyone, and the HolySteps team reviews reports within 24 hours.",
                             "You can delete your account and its data from Profile at any time.",
                             "HolySteps is a wellness companion with optional faith content, not medical care or a crisis service."], id: \.self) { line in
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").foregroundStyle(HS.textMuted)
                            T(line).font(.hs(14)).foregroundStyle(HS.text)
                        }
                    }
                }.padding(.vertical, 8)
                Button { openURL(Legal.termsURL) } label: {
                    T("Read the Terms of Service").font(.hs(15, .semibold)).frame(maxWidth: .infinity).padding(12)
                }.buttonStyle(.bordered)
                Button { openURL(Legal.privacyURL) } label: {
                    T("Read the Privacy Policy").font(.hs(15, .semibold)).frame(maxWidth: .infinity).padding(12)
                }.buttonStyle(.bordered)
                // Health data on its own, apart from "I agree".
                VStack(alignment: .leading, spacing: 6) {
                    T("Your health information").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(Legal.healthDataNote).font(.hs(13)).foregroundStyle(HS.textMuted)
                    Button { openURL(Legal.healthDataURL) } label: {
                        T("Read the Consumer Health Data Policy").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                Button { Legal.accept(); onAccept(); Task { await Legal.syncIfNeeded() } } label: {
                    T("I agree").font(.hs(16, .bold)).frame(maxWidth: .infinity).padding(14)
                }.buttonStyle(.borderedProminent).padding(.top, 8)
                T(Legal.agreeLineNow)
                    .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24).padding(.bottom, 40)
        }
        .background(HSBackground())
    }
}
