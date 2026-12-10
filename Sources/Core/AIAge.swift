import SwiftUI

/// AI chat is for adults (the AI providers' terms require 18+), and the server refuses /ai/chat without
/// `ageConfirmed: true` (Android's AiAgeGate, server AI_REQUIRE_AGE). The birth year is asked once, before the first AI
/// reply (inside the consent sheet, or AIAgeSheet when smart features were already on), and kept only on this phone.
/// It can be changed or cleared in Profile, under Faith and content.
enum AIAge {
    static let yearKey = "aiBirthYear"
    static let okKey = "aiAgeConfirmed"
    static let minimum = 18

    static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }
    static var birthYear: Int? { let y = UserDefaults.standard.integer(forKey: yearKey); return y > 1900 ? y : nil }
    /// Asked already (adult or not), so the question isn't repeated.
    static var answered: Bool { birthYear != nil }
    /// Never in Teen Mode: AI is off for under-18s whatever was answered here (TEEN-CONTRACT §3.1).
    static var confirmed: Bool { UserDefaults.standard.bool(forKey: okKey) && birthYear != nil && !TeenProfile.isTeen }

    /// Saves the answer and returns true when the person is 18 or older. For someone who turns 18 this year, it counts
    /// only after their birthday ([hadBirthday]).
    @discardableResult
    static func record(birthYear y: Int, hadBirthday: Bool) -> Bool {
        let age = currentYear - y - (hadBirthday ? 0 : 1)
        let adult = age >= minimum
        UserDefaults.standard.set(y, forKey: yearKey)
        UserDefaults.standard.set(adult, forKey: okKey)
        return adult
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: yearKey)
        UserDefaults.standard.removeObject(forKey: okKey)
    }

    static let underAge = "Faith Chat and the other AI features are for adults 18 and older. Everything else in HolySteps is still here for you."
}

/// The birth-year question: a year menu, and for someone who turns 18 this year, whether the birthday has passed.
/// [onAnswer] gets true for an adult. Used in the AI consent sheet, AIAgeSheet and Profile.
struct AIAgeQuestion: View {
    var onAnswer: (Bool) -> Void
    @State private var year: Int?
    @State private var hadBirthday = false

    private var years: [Int] { Array((AIAge.currentYear - 100)...(AIAge.currentYear - 5)).reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            T("What year were you born?").font(.hs(15, .semibold)).foregroundStyle(HS.text)
            T("AI chat is for adults 18 and older. Your answer stays on this phone; only \"18 or older\" and the year are sent with AI requests.")
                .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            Menu {
                ForEach(years, id: \.self) { y in Button(String(y)) { year = y } }
            } label: {
                HStack {
                    D(year.map { String($0) } ?? tr("Choose a year")).font(.hs(15)).foregroundStyle(HS.text)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(HS.textMuted)
                }
                .padding(12).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
            }
            if let y = year, AIAge.currentYear - y == AIAge.minimum {
                Toggle(isOn: $hadBirthday) { T("I've had my birthday this year").font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    .tint(HS.goldButton)
            }
            GoldButton(title: "Continue") { if let y = year { onAnswer(AIAge.record(birthYear: y, hadBirthday: hadBirthday)) } }
                .disabled(year == nil)
                .opacity(year == nil ? 0.5 : 1)
        }
    }
}

/// Asked before the first AI reply when smart features were turned on before the age question existed.
struct AIAgeSheet: View {
    var onAdult: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var under = false

    var body: some View {
        HSSheet(title: "Smart features") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if under {
                        T(AIAge.underAge).font(.hs(15)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                        GoldButton(title: "OK") { dismiss() }
                    } else {
                        AIAgeQuestion { adult in
                            if adult { dismiss(); onAdult() } else { under = true }
                        }
                    }
                }
                .padding(20)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// One privacy-preserving age gate for public community posting and live voice. The server receives only the
/// resulting adultConfirmed boolean on the private account document; the birth year remains on this iPhone.
enum AdultCommunityAccess {
    enum Status: Equatable { case adult, minor, unknown }

    static var status: Status {
        if TeenProfile.isTeen { return .minor }
        if AIAge.confirmed { return .adult }
        // A recorded answer with no confirmation is a minor answer (including someone turning 18 later this year).
        if AIAge.birthYear != nil { return .minor }
        let y = UserDefaults.standard.integer(forKey: "checkupBirthYear")
        guard y >= 1900 else { return .unknown }
        // The profile asks only for a year, so someone who may still be 17 this calendar year verifies in the sheet.
        if AIAge.currentYear - y > AIAge.minimum { return .adult }
        if AIAge.currentYear - y < AIAge.minimum { return .minor }
        return .unknown
    }

    static var confirmed: Bool { status == .adult }
    static let message = "Public posting and live voice rooms are for adults 18 and older. Bible, prayer, private on-device wellness tools, and crisis help remain available."
}

struct AdultCommunityAgeSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var under = AdultCommunityAccess.status == .minor

    var body: some View {
        HSSheet(title: "Community safety") {
            VStack(alignment: .leading, spacing: 14) {
                if under {
                    T(AdultCommunityAccess.message).font(.hs(15)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                    GoldButton(title: "OK") { dismiss() }
                } else {
                    T("To protect younger people, public posts, comments, reactions and live voice are adult-only. We sync only an adult-confirmed flag, not your birth year.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                    AIAgeQuestion { adult in
                        if adult {
                            Task { await ProfileSync.run(store: store, force: true); dismiss() }
                        } else { under = true }
                    }
                }
            }.padding(20)
        }
        .presentationDetents([.medium, .large])
    }
}

/// Takes obvious identifiers out of text before it leaves the phone for the AI (the server does the same again,
/// ai.ts redactIdentifiers): email addresses, links, US SSN-shaped numbers, IP addresses, card numbers (Luhn-checked),
/// phone numbers, and a full name in a "Their name is First Last." line (first name kept). Bible references
/// ("John 3:16"), step counts ("10,000") and dates are left alone.
enum AIRedact {
    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static let email = re(#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, .caseInsensitive)
    private static let link = re(#"\bhttps?://\S+"#, .caseInsensitive)
    private static let ssn = re(#"\b\d{3}-\d{2}-\d{4}\b"#)
    private static let ip = re(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#)
    private static let card = re(#"\b(?:\d{13,19}|\d{4}([ -])\d{4}\1\d{4}\1\d{1,7})\b"#)
    private static let intlPhone = re(#"\+\d{1,3}(?:[ .-]?\(?\d{1,4}\)?){2,5}\b"#)
    private static let usPhone = re(#"(?:\(\d{3}\)\s?|\b\d{3}[ .-]?)\d{3}[.-]\d{4}\b"#)
    private static let fullName = re(#"(Their name is )([^\s.]+)[^.\n]*\."#)

    private static func luhn(_ digits: String) -> Bool {
        let d = digits.compactMap { $0.wholeNumberValue }
        guard (13...19).contains(d.count) else { return false }
        var sum = 0
        for (i, n) in d.reversed().enumerated() {
            var x = n
            if i % 2 == 1 { x *= 2; if x > 9 { x -= 9 } }
            sum += x
        }
        return sum % 10 == 0
    }

    private static func sub(_ r: NSRegularExpression, _ s: String, _ with: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }

    static func strip(_ text: String) -> String {
        var s = sub(email, text, "[email]")
        s = sub(link, s, "[link]")
        s = sub(ssn, s, "[id number]")
        s = sub(ip, s, "[address]")
        // Card-like numbers: replaced only when the digits pass the Luhn check (from the end, so ranges stay valid).
        let ns = s as NSString
        var out = s
        for m in card.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let found = ns.substring(with: m.range)
            if luhn(found.filter(\.isNumber)), let r = Range(m.range, in: out) { out.replaceSubrange(r, with: "[number]") }
        }
        s = sub(intlPhone, out, "[phone]")
        s = sub(usPhone, s, "[phone]")
        return sub(fullName, s, "$1$2.")
    }
}
