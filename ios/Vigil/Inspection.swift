import Foundation

struct Inspection: Sendable {
    struct Signal: Equatable, Sendable {
        let title: String
        let advice: String
    }
    let signals: [Signal]
    let hosts: [String]
    let hasActiveRequest: Bool
    private var reviewHeading: String?
    private var reviewSummary: String?
    private(set) var excerpt: String?
    var heading: String {
        if let reviewHeading { return reviewHeading }
        if signals.count >= 2 { return "Pause before acting" }
        return signals.isEmpty ? "No common signs found" : "Check before responding"
    }
    var summary: String {
        reviewSummary ?? signals.first?.advice ?? "This check can miss scams. Verify the sender independently before sharing information or paying."
    }

    init(_ input: String, receipt: Bool = false) {
        let text = String(input.prefix(12000))
        let lower = text.lowercased()
        let activeRequest = MessageRequest.present(in: lower)
        hasActiveRequest = activeRequest
        var flags = [Signal]()
        func flag(_ title: String, _ advice: String) {
            if !flags.contains(where: { $0.title == title }) {
                flags.append(Signal(title: title, advice: advice))
            }
        }
        func has(_ terms: [String]) -> Bool { terms.contains { lower.contains($0) } }
        if MobilePayment.needsReview(lower) {
            flag("Verify the payment in your own account", MobilePayment.advice)
        }
        if has(["one-time code", "one-time pass", "one time code", "verification code", "your password", "login code", "your pin", "security code", "recovery phrase", "pairing code", "read me the six digits", "send me your otp"]) {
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
        if activeRequest && has(["don't tell", "don’t tell", "do not tell", "keep this secret", "keep this between us"]) {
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
        if receipt {
            reviewHeading = flags.isEmpty ? "Payment unconfirmed" : "Review this payment"
            reviewSummary = MobilePayment.advice
        }
    }
}

/// A review cue only. A sender label, amount or transaction ID cannot authenticate a credit.
enum MobilePayment {
    static let advice = "Open your wallet or banking app yourself. Check the transaction, amount and recipient before handing over goods or sending money back. Use the provider’s support for a disputed transfer."
    static let paymentContext = #"\b(?:mo[\s-]?mo|mobile money|m[\s-]?pesa|airtel money|orange money|wave money|telecel cash|upi|pix|gcash|paytm|bkash|easypaisa|jazzcash|nequi|yape|mercado pago|wallet|billetera|carteira|payment|transfer|transaction|refund|money|pago|pago recibido|pagamento|paiement|transfert)\b"#
    static let paymentCredit = #"\b(?:received|credited|paid you|sent you|transferred to you|sent by mistake|wrong number|payment (?:successful|complete|confirmed|sent)|amount paid|has recibido|te envié|umepokea|depósito recibido|recebeu|pagamento enviado|vous avez reçu|transfert effectué)\b"#
    static let paymentReturn = #"\b(?:send back (?:the money|the funds|the difference|the payment)|send (?:it|the money|the funds|the difference|the excess|the payment) back|return (?:it|the money|the funds|the difference|the balance)|refund (?:me|the difference|the excess|to)|reverse (?:it|the payment|the transfer|to)|devuélveme|devuelve el dinero|envíame el dinero de vuelta|nirudishie|rudisha pesa|devolva|reenvie para|renvoyez|remboursez|ship (?:it|the goods|the order) now|release (?:the goods|the parcel|the order))\b"#
    static let paymentApproval = #"\b(?:approve|authorize|accept|enter (?:your |the )?(?:upi |wallet |momo )?pin|scan (?:the |this )?qr|aprueba|acepta|autoriza|aprove|aceite|approuvez|validez)\b[^.!?\n]{0,72}\b(?:to (?:receive|collect|claim|unlock|cancel|reverse)|para (?:recibir|cobrar|receber|cancelar)|pour (?:recevoir|annuler))\b[^.!?\n]{0,42}\b(?:money|funds|cash|refund|payment|credit|debit|transfer|dinero|pago|reembolso|pagamento|dinheiro|argent|paiement|transfert)\b"#
    static let paymentNegation = #"\b(?:never|don['’]t|do not|must not|no|nunca|não|ne|usijaribu|avoid|declined|rejected|cancelled|canceled)\s+(?:ever\s+)?(?:send|return|reverse|refund|approve|accept|authorize|scan|enter|ship|release|devuelvas|devuelva|envíes|rudisha|nirudishie|apruebes|aceptes|devolva|aceite|approuvez|renvoyez)\b"#
    static func needsReview(_ lower: String) -> Bool {
        let text = lower.replacingOccurrences(of: paymentNegation, with: " ", options: .regularExpression)
        func has(_ expression: String) -> Bool { text.range(of: expression, options: .regularExpression) != nil }
        return has(paymentContext) && (has(paymentApproval) || (has(paymentCredit) && has(paymentReturn)))
    }
}

/// Exclude a protective instruction without suppressing a separate request later
/// in the message. Ordinary sign-in notices often say both "enter" and "do not tell".
enum MessageRequest {
    static let caution = #"\b(?:beware of|watch out for|avoid|report)\s+(?:any\s+)?(?:scammers?|people|anyone|messages?)\b[^.!?\n]{0,160}"#
    static let negated = #"\b(?:never|do not|don['’]?t|will not|won['’]?t|avoid)\s+(?:ever\s+)?(?:send|share|read|give|tell|pay|transfer|buy|wire|forward|enter|provide|install|allow|scan|reveal|disclose|claim|purchase|reply|text)\b"#
    static let direct = #"\b(?:send|share|give|read|forward|provide|reveal|disclose|reply with|tell me|text me)\b[^.!?\n]{0,56}\b(?:code|digits|otp|password|pin|phrase|money|funds|cash|bitcoin|card|screen|it to me)\b|\b(?:pay|transfer|buy|wire|claim|purchase|install|allow|scan)\b[^.!?\n]{0,56}\b(?:fee|money|prize|card|voucher|vouchers|bitcoin|funds|account|access|screen|anydesk|teamviewer|qr)\b|\b(?:enter|submit)\b[^.!?\n]{0,80}(?:https?://|bit\.ly/|tinyurl\.com/)"#

    static func present(in lower: String) -> Bool {
        let request = lower.replacingOccurrences(of: caution, with:"", options:.regularExpression)
            .replacingOccurrences(of: negated, with:"", options:.regularExpression)
        return request.range(of:direct, options:.regularExpression) != nil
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


/// Reviews only supplied policy text. This cannot observe consent or change another app.
enum NoticeLanguage {
    enum Kind: Int {
        case none, terms, choice, sale, defaultSale
        var heading: String {
            switch self {
            case .none: return "No explicit sale or advertising terms found"
            case .terms: return "Review the privacy terms"
            case .choice: return "Notice offers a data sale opt-out"
            case .sale: return "Notice mentions selling data"
            case .defaultSale: return "Notice describes sale on by default"
            }
        }
    }
    static let noticeChoice = #"^(?:(?:do not sell my (?:data|personal (?:information|data))|no vender (?:mis datos personales|mi información personal))$|(?:to |you (?:may|can|have the right to) )?opt[ -]out of (?:having your (?:personal )?(?:data|information) sold|(?:the )?sale of (?:(?:your|my) )?personal (?:data|information))\b|puedes? (?:oponerte a|oponerse a|rechazar) la venta de (?:tus|sus) datos personales\b)"#
    static let noticeInstructions = #",? (?:but you (?:may|can) opt[ -]out|unless you opt[ -]out)\b.*$"#
    static let noticePrefix = #"^(?:by default|por defecto|de forma predeterminada),? "#
    static let noticeSuffix = #" (?:by default|por defecto|de forma predeterminada)$"#
    static let noticePractice = #"^(?:(?:we sell (?:your (?:data|information|e-?mail address|phone number)|(?:your )?personal (?:information|data))|your (?:personal )?(?:data|information) is sold)(?: to (?:third parties|(?:our )?(?:advertisers|advertising partners)))?|(?:vendemos|se venden) (?:tus|sus|los) datos personales(?: a (?:terceros|anunciantes))?)$"#
    static let noticeControl = #"^(?:(?:(?:personal )?data sales?|(?:the )?sale of (?:your |my )?personal (?:information|data)) (?:is |are )?(?:turned on|on|enabled|permitted|allowed)|(?:la )?venta de (?:tus|sus|mis) datos personales está (?:activada|habilitada|permitida))$"#
    static let noticeTerms = #"\b(?:targeted advertising|personali[sz]ed ads|publicidad (?:personalizada|dirigida)|(?:personal )?data sales?|(?:sell|selling|sold|sale of|share|sharing|vender|vendemos|venden|venta de|compartimos) (?:or share |of )?(?:(?:your|my|tu|su|tus|sus|mis|los) )?(?:personal (?:information|data)|data(?! (?:plans?|bundles?)\b)|information|e-?mail address|phone number|datos personales|información personal)|(?:your (?:data|information)|personal (?:data|information)|datos personales) (?:is |are |may be |se )?(?:not |never )?(?:sold|shared|venden))\b"#

    static func classify(_ phrase: String) -> Kind {
        let line = phrase.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .replacingOccurrences(of: #"[“”"]"#, with: "", options: .regularExpression)
        if line.range(of: noticeChoice, options: .regularExpression) != nil { return .choice }
        let statement = line.replacingOccurrences(of: noticeInstructions, with: "", options: .regularExpression)
        let practice = statement.replacingOccurrences(of: noticePrefix, with: "", options: .regularExpression)
            .replacingOccurrences(of: noticeSuffix, with: "", options: .regularExpression)
        let sells = practice.range(of: noticePractice, options: .regularExpression) != nil
        if statement != practice && (sells || practice.range(of: noticeControl, options: .regularExpression) != nil) {
            return .defaultSale
        }
        if sells { return .sale }
        return line.range(of: noticeTerms, options: .regularExpression) == nil ? .none : .terms
    }
}

extension Inspection {
    private init(heading: String, summary: String, warning: Bool, excerpt: String? = nil) {
        reviewHeading = heading
        reviewSummary = summary
        self.excerpt = excerpt
        hasActiveRequest = false
        signals = warning ? [Signal(title: heading, advice: summary)] : []
        hosts = []
    }

    // Only the visible panel receives policy excerpts. Speech and Cases use the
    // same heading and summary, with no raw text, addresses, codes or numbers.
    static func privacy(_ input: String, notice: Bool) -> Inspection {
        let value = String(input.prefix(12000))
        if notice {
            var relevant = [(kind: NoticeLanguage.Kind, text: String)]()
            for raw in value.components(separatedBy: CharacterSet(charactersIn: ".!\n")) {
                let phrase = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !phrase.isEmpty else { continue }
                let kind = NoticeLanguage.classify(phrase)
                if kind != .none { relevant.append((kind, phrase)) }
            }
            relevant.sort { $0.kind.rawValue > $1.kind.rawValue }
            guard let first = relevant.first else {
                return Inspection(heading: NoticeLanguage.Kind.none.heading,
                                  summary: "This check covers only the excerpt. Other sections may apply.", warning: false)
            }
            return Inspection(heading: first.kind.heading,
                              summary: "This check covers only the excerpt. Your account choices are unknown. Check the app’s privacy settings for your current choice.",
                              warning: true, excerpt: relevant.prefix(4).map { String($0.text.prefix(420)) }.joined(separator:"\n\n"))
        }
        let lower = value.lowercased()
        var items = [String]()
        if lower.range(of: #"[^\s@]+@[^\s@]+"#, options: .regularExpression) != nil { items.append("email address") }
        if lower.range(of: #"(?:[0-9][ ().-]?){9,19}"#,options:.regularExpression) != nil { items.append("long number") }
        if lower.range(of: #"\b(?:password|passcode|otp|pin(?:\s*[:=]\s*|\s+)[0-9]+|secret key|recovery phrase|(?:one[- ]time|verification|login|security|recovery|access) code)\b|(?:^|\n)code\s*[:=]\s*[0-9]"#, options:.regularExpression) != nil {
            items.append("account credential")
        }
        if items.isEmpty {
            return Inspection(heading: "No common personal details detected",
                              summary: "Review manually before sharing.", warning: false)
        }
        return Inspection(heading: "Check personal details before sharing",
                          summary: "Review or remove the following details. " + items.joined(separator:", ") + ".", warning: true)
    }
}
