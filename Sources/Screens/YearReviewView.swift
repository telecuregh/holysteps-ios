import SwiftUI

/// Android's YearReviewScreen: "Your Year with God" (Wellness: "Your Year in HolySteps"), the year's moments from this
/// phone's own data (YearReview.swift), and a tall picture to share. Opened from the Home card below.
struct YearReviewView: View {
    @EnvironmentObject private var store: AppStore
    @State private var shareImage: Image?
    /// Apple Health's daily steps since January 1 of the review year (HolySteps itself keeps only 120 days).
    @State private var healthSteps: [String: Int] = [:]

    private static let plum = Color(hex: 0x2A1630), rose = Color(hex: 0x7A3B5E), cream = Color(hex: 0xF4D7A8)

    var body: some View {
        let faith = ContentMode.isFaith
        let today = AppStore.dayKey()
        let year = YearReview.reviewYear(today) ?? Int(today.prefix(4)) ?? Calendar.current.component(.year, from: Date())
        let s = YearReview.current(store: store, year: year, health: healthSteps)
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        T(faith ? "Your Year with God" : "Your Year in HolySteps").font(.hs(30, .bold)).foregroundStyle(HS.text)
                        D("\(year)").font(.hs(18, .semibold)).foregroundStyle(HS.gold)
                        T(faith ? "\"Hitherto hath the LORD helped us.\" 1 Samuel 7:12" : "A look back at what you showed up for.")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    .padding(.bottom, 6)
                    if !s.worthShowing {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("Your story is just beginning").font(.hs(17, .bold)).foregroundStyle(HS.text)
                                T("Pray, walk and read through the year and this page fills with your moments. Come back next December.")
                                    .font(.hs(13)).foregroundStyle(HS.textMuted)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        moments(s, faith: faith)
                        if let shareImage {
                            ShareLink(item: shareImage, message: Text(tr(faith ? "My year with God on HolySteps." : "My year on HolySteps.") + " " + ShareLinks.text(.recap)),
                                      preview: SharePreview(tr(faith ? "My Year with God" : "My Year in HolySteps"), image: shareImage)) {
                                Label(tr("Share my year"), systemImage: "square.and.arrow.up").font(.hs(15, .bold)).foregroundStyle(HS.onGold)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(RoundedRectangle(cornerRadius: 16).fill(HS.goldButton))
                            }
                            .padding(.top, 6)
                        }
                        T(faith ? "Thank You, Lord, for every step of this year. Walk with me into the next one." : "Here's to the next year.")
                            .font(.hs(13)).italic().foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).padding(.horizontal, 10)
                    }
                }
                .padding(20)
                .padding(.bottom, 40)
            }
        }
        .task(id: "\(s.year)|\(s.prayerDays)|\(s.steps)|\(s.prayersAnswered)|\(s.quizCorrect)|\(faith)|\(I18n.shared.spanish)") {
            if s.worthShowing { render(s, faith: faith) }
        }
        // The whole year's steps, read once from Apple Health (on the phone; nothing is sent).
        .task(id: year) {
            let read: [String: Int] = await StepsModel.shared.dailySteps(from: YearReview.firstDay(of: year))
            healthSteps = read
        }
    }

    @ViewBuilder private func moments(_ s: YearStats, faith: Bool) -> some View {
        if s.prayerDays > 0 {
            moment("🙏", "\(s.prayerDays)", tr(faith ? "days you met with God in prayer" : "days you did your daily practice"))
        }
        if s.steps > 0 {
            moment("👣", distance(s.km), tr("walked: \(Int(s.steps).formatted()) steps"),
                   extra: s.bestDay.map { tr("Your biggest day: \(s.bestDaySteps.formatted()) steps on \(Self.longDay($0))") })
        }
        if s.prayersAnswered > 0 || s.prayersPlanted > 0 {
            moment("🌸", "\(s.prayersAnswered)", tr(faith ? "prayers answered" : "intentions reached"),
                   extra: s.answeredExample.map { p in "\"\(p.text)\"" + (p.testimony.isEmpty ? "" : ": \(p.testimony)") }
                       ?? tr("\(s.prayersPlanted) planted this year, still growing."))
        }
        if let v = s.verseToKeep {
            moment("📜", v.ref, tr("a verse you held onto"),
                   extra: "\"\(String(v.text.prefix(220)))\"" + (v.note.isEmpty ? "" : "\n" + tr("Your note: \(v.note)")))
        }
        if faith && s.bibleDays > 0 { moment("📖", "\(s.bibleDays)", tr("days on your Bible reading plan")) }
        if faith && s.quizDays > 0 {
            moment("🧠", "\(s.quizCorrect)", tr("quiz answers right, over \(s.quizDays) \(s.quizDays == 1 ? "day" : "days")"))
        }
        if faith && s.adventDays > 0 { moment("⭐", "\(s.adventDays)", tr("Advent days you prayed")) }
    }

    private func moment(_ emoji: String, _ big: String, _ label: String, extra: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            D(emoji).font(.scaled(28))
            D(big).font(.hs(34, .heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.6)
            D(label).font(.hs(15)).foregroundStyle(.white.opacity(0.85))
            if let extra {
                D(extra).font(.hs(13)).italic().foregroundStyle(Self.cream).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [Self.plum, Self.rose.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .accessibilityElement(children: .combine)
    }

    private func distance(_ km: Double) -> String {
        String(format: "%.1f", DistanceUnit.current.fromKm(km)) + " " + distanceUnitShort
    }

    /// "Tuesday, May 5" in the app's language.
    static func longDay(_ ymd: String) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: ymd) else { return ymd }
        f.locale = I18n.shared.locale
        f.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        return f.string(from: d)
    }

    /// The share picture (Android shareYear): 1080 × 1920, the year's totals only, drawn on the phone.
    @MainActor private func render(_ s: YearStats, faith: Bool) {
        let gold = Color(hex: 0xF4C46A)
        var rows: [(String, String)] = []
        if s.prayerDays > 0 { rows.append(("\(s.prayerDays)", tr(faith ? "days in prayer" : "days of practice"))) }
        if s.steps > 0 { rows.append((distance(s.km), tr("walked"))) }
        if s.prayersAnswered > 0 { rows.append(("\(s.prayersAnswered)", tr(faith ? "prayers answered" : "intentions reached"))) }
        if faith && s.quizCorrect > 0 && rows.count < 4 { rows.append(("\(s.quizCorrect)", tr("Bible quiz answers right"))) }
        let card = VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: tr(faith ? "My Year with God" : "My Year in HolySteps")).font(.system(size: 84, weight: .bold, design: .serif))
                .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.5)
            Text(verbatim: "\(s.year)").font(.system(size: 56, weight: .bold)).foregroundStyle(gold).padding(.top, 16)
            VStack(alignment: .leading, spacing: 60) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: r.0).font(.system(size: 120, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
                        Text(verbatim: r.1).font(.system(size: 46)).foregroundStyle(.white.opacity(0.86))
                    }
                }
            }
            .padding(.top, 120)
            Spacer(minLength: 0)
            Text(verbatim: tr(faith ? "Hitherto hath the LORD helped us. 1 Samuel 7:12" : "Here's to the next year.")).font(.system(size: 46))
                .foregroundStyle(.white.opacity(0.86)).lineLimit(2).minimumScaleFactor(0.6)
            Text(verbatim: "HolySteps").font(.system(size: 56, weight: .bold)).foregroundStyle(gold).padding(.top, 24)
        }
        .padding(.horizontal, 90).padding(.top, 180).padding(.bottom, 80)
        .frame(width: 1080, height: 1920, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(red: 42 / 255, green: 22 / 255, blue: 48 / 255), Color(red: 122 / 255, green: 59 / 255, blue: 94 / 255)], startPoint: .top, endPoint: .bottom))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
    }
}

/// On Home from December 15 through January (Android YearReviewHomeCard): the year in review is ready.
struct YearReviewHomeCard: View {
    let onOpen: () -> Void

    /// Hidden outside the window, and under UI tests (its place on Home would depend on the date the tests run).
    static func shows(_ today: String = AppStore.dayKey(), uiTest: Bool = ProcessInfo.processInfo.arguments.contains("-uiTestReset")) -> Bool {
        !uiTest && YearReview.reviewYear(today) != nil
    }

    var body: some View {
        if let year = YearReview.reviewYear(AppStore.dayKey()) {
            let faith = ContentMode.isFaith
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    D(faith ? "🙏" : "👣").font(.scaled(28))
                    VStack(alignment: .leading, spacing: 2) {
                        T(faith ? "Your Year with God is ready" : "Your year in review is ready").font(.hs(16, .bold)).foregroundStyle(.white)
                        D(tr("Look back on \(String(year)): every prayer, step and answer.")).font(.hs(12)).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                    D("→").font(.hs(20)).foregroundStyle(Color(hex: 0xF4D7A8))
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [Color(hex: 0x2A1630), Color(hex: 0x7A3B5E)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("yearReviewCard")
        }
    }
}
