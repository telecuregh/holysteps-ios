import Foundation

struct Inspection: Sendable {
    struct Signal: Equatable, Sendable {
        let title: String
        let advice: String
    }
    let signals: [Signal]
    let hosts: [String]
    var heading: String {
        if signals.count >= 2 { return "Pause before acting" }
        return signals.isEmpty ? "No common signs found" : "Check before responding"
    }
    var summary: String {
        signals.first?.advice ?? "This check can miss scams. Verify the sender independently before sharing information or paying."
    }

    init(_ input: String) {
        let text = String(input.prefix(12000))
        let lower = text.lowercased()
        var flags = [Signal]()
        func flag(_ title: String, _ advice: String) {
            if !flags.contains(where: { $0.title == title }) {
                flags.append(Signal(title: title, advice: advice))
            }
        }
        func has(_ terms: [String]) -> Bool { terms.contains { lower.contains($0) } }
        if has(["one-time", "one time code", "verification code", "your password", "login code", "your pin", "security code", "recovery phrase", "pairing code", "read me the six digits", "send me your otp"]) {
            flag("Private information", "Keep codes and passwords private. Open the official app yourself to check the request.")
        }
        if has(["gift card", "wire transfer", "bitcoin", "crypto wallet", "send money", "processing fee", "new bank details", "release fee", "replacement account", "clearance fee", "pay with vouchers"]) {
            flag("Payment request", "Confirm the request by calling a number you already trust before paying.")
        }
        if has(["urgent", "immediately", "final notice", "act now", "account suspended", "will be closed", "within 24 hours", "last chance"]) {
            flag("Pressure to act", "Take your time. Check the claim through a separate, trusted channel.")
        }
        if has(["scan this qr", "scan the qr"]) && has(["restore access", "restore account access", "avoid suspension", "keep your mailbox active"]) {
            flag("QR sign-in request", "Open the service directly to check your account before scanning any code.")
        }
        if has(["screen sharing", "remote access", "anydesk", "teamviewer", "share your screen"]) {
            flag("Remote access", "Do not let an unexpected caller take control of your device.")
        }
        if has(["don't tell", "do not tell", "keep this secret", "keep this between us"]) {
            flag("Secrecy", "Talk to someone you trust before making a decision.")
        }
        if text.unicodeScalars.contains(where: { (0x202A...0x202E).contains(Int($0.value)) || (0x2066...0x2069).contains(Int($0.value)) || $0.value == 0x200B }) {
            flag("Hidden formatting", "Invisible characters can disguise an address. Type the known website yourself.")
        }
        if VigilSMS.review(lower) {
            flag("Possible phishing request", "Verify this request in the official app or through a number you already know.")
        }
        if has(["new number", "phone broke", "lost my phone", "replacement phone"]) && has(["transfer", "send money", "pay", "buy gift"]) {
            flag("Change of contact", "Call the person using a previously saved number before sending money.")
        }
        if has(["processing fee", "registration fee", "activation fee", "top up"]) && has(["job", "task", "salary", "commission", "earnings"]) {
            flag("Payment tied to work", "Verify the employer separately before paying any fee.")
        }
        if has(["jackpot", "lottery", "scratch card", "scratch-off", "prize", "winnings"]) && has(["pay a fee", "release fee", "clearance fee", "processing fee", "gift card", "wire transfer"]) {
            flag("Prize fee", "Verify the organizer independently. Do not pay to release a prize.")
        }
        var found = [String]()
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = match.url, let host = url.host?.lowercased(), ["http","https"].contains(url.scheme?.lowercased() ?? "") else { continue }
                if !found.contains(host) { found.append(host) }
                if url.user != nil || url.password != nil {
                    flag("Misleading address", "The name before the @ sign is not the destination. Check the host shown below.")
                }
                if host.contains("xn--") || host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) {
                    flag("Unusual host", "This address uses an encoded name or a numeric host. Check the intended address independently.")
                }
                if ["bit.ly","tinyurl.com","t.co","is.gd","shorturl.at","ow.ly"].contains(host) {
                    flag("Shortened link", "The final destination is hidden. Ask the sender for the full address.")
                }
                let original = (text as NSString).substring(with: match.range)
                if original.lowercased().hasPrefix("http://") {
                    flag("Unencrypted link", "Avoid entering personal or payment information on this connection.")
                }
            }
        }
        signals = flags
        hosts = found
    }
}

// Same fixed SMS indicators and learned weights as Android SmsWeights.kt.
enum VigilSMS {
    static let credits = """
T. Almeida and J. Hidalgo, SMS Spam Collection, UCI, 2011.
https://doi.org/10.24432/C5CC84
CC BY 4.0 https://creativecommons.org/licenses/by/4.0/
Only ordinary messages were used from UCI.

NCSU SMS Phishing Dataset https://github.com/wspr-ncsu/sms-phishing
Only message text was used. ShieldLark grouped similar templates, excluded
short records, and fitted logistic regression to 16 binary indicators.
Neither source endorses ShieldLark.
MIT License

Copyright (c) 2023 wspr-ncsu

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""
    private static let weights = [105, -73, -15, -73, 140, 79, 286, 163, 354, 543, 278, 199, 1, 173, 13, -45, -252]
    private static let indicators = [
        #"\b(?:click|visit|follow|tap|open|log in|sign in|go to)\b"#,
        #"\b(?:reply|text|call|contact|phone|dial|sms|ring)\b"#,
        #"\b(?:verify|confirm|update|validate|activate|enter|provide|submit|send|pay|transfer)\b"#,
        #"\b(?:urgent|immediately|today|now|expires?|within|asap|last chance|final)\b"#,
        #"\b(?:bank|account|card|debit|credit|payment|wallet|transaction|funds|balance)\b"#,
        #"\b(?:win|won|winner|prize|reward|claim|selected|congratulations|cash|award|awarded|guaranteed)\b"#,
        #"\b(?:blocked|locked|suspended|suspension|unusual|unauthori[sz]ed|fraud|restricted|security|prevent)\b"#,
        #"\b(?:password|passcode|pin|otp|details|identity|credentials|login|verification)\b"#,
        #"\b(?:delivery|parcel|shipment|package|postage|customs|shipping)\b"#,
        #"\b(?:https?://|www\.|[a-z0-9-]+\.(?:com|net|org|co|info|ly|me|uk)\b)"#,
        #"(?:[0-9][ .()-]?){8,}"#,
        #"(?:[$£€]|[0-9]+ (?:pounds|dollars|usd|gbp))"#,
        #"\b(?:free|offer|bonus|discount|unlimited|voucher|offers)\b"#,
        #"\b(?:unsubscribe|stop|terms|conditions|opt out)\b"#,
        #"\b(?:dear|customer|member|notice|alert|important|attention)\b"#,
        #"\b(?:thanks|thank you|received|processed|successful|completed|confirmed|delivered|paid)\b"#,
    ].map { try? NSRegularExpression(pattern: $0) }

    static func review(_ text: String) -> Bool {
        guard (12...1200).contains(text.count),
              text.range(of: #"\b(?:never|do not|don't|dont|beware|scammers?|will not|avoid|for example|example of|no need to|unsubscribe|opt out)\b"#, options: .regularExpression) == nil else { return false }
        let range = NSRange(text.startIndex..., in: text)
        let hits = indicators.map { $0?.firstMatch(in: text, range: range) != nil }
        let points = hits.indices.reduce(weights[16]) { $0 + (hits[$1] ? weights[$1] : 0) }
        guard points >= 220, !hits[15] else { return false }
        if hits[9] && hits[7] && (hits[4] || hits[6] || hits[0] || hits[2]) { return true }
        return (hits[0] || hits[1] || hits[2]) && (hits[9] || hits[10]) &&
            (hits[5] || hits[6] || hits[4] || hits[8])
    }
}


extension Inspection {
    static func privacyReview(_ value: String, notice: Bool) -> String {
        let lower = value.lowercased()
        if notice {
            let sentences = value.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
            let relevant = sentences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { phrase in
                ["sell", "sale of", "targeted advertising", "share personal", "by default", "opt out", "opt-out"].contains { phrase.lowercased().contains($0) }
            }
            if relevant.isEmpty { return "No explicit sale or advertising terms found in this excerpt. Other sections may apply." }
            return "Review the exact wording. Your current account choice is unknown.\n\n" + relevant.prefix(4).map { String($0.prefix(420)) }.joined(separator:"\n\n")
        }
        var items = [String]()
        if lower.contains("@") { items.append("email address") }
        if lower.range(of: #"(?:[0-9][ ().-]?){9,19}"#,options:.regularExpression) != nil { items.append("long number") }
        if ["code","password","pin:","secret","recovery phrase"].contains(where:lower.contains) { items.append("account credential") }
        return items.isEmpty ? "No common personal details detected. Review manually before sharing." : "Review or remove: " + items.joined(separator:", ") + "."
    }
}
