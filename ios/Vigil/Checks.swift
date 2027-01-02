import Foundation
import CryptoKit

/// Never classify on urgency, a link, or an unsolicited text alone.
extension Inspection {
    var shouldFilter: Bool {
        let titles = Set(signals.map(\.title))
        let sensitive = !titles.isDisjoint(with: ["Payment request", "Private information", "Remote access", "QR sign-in request"])
        let deception = !titles.isDisjoint(with: ["Change of contact", "Payment tied to work", "Secrecy", "Hidden formatting", "Unusual host", "Misleading address", "Prize fee"])
        let pressure = titles.contains("Pressure to act") && titles.contains("Possible phishing request") && titles.contains("Shortened link")
        return sensitive && (deception || pressure)
    }
}

struct ByteSample: Equatable {
    let received: UInt64
    let sent: UInt64
}
struct LinkReading: Equatable {
    let incoming: Double, outgoing: Double
    init?(_ prior: [String:ByteSample], _ next: [String:ByteSample], seconds: Double) {
        guard seconds.isFinite, seconds > 0, seconds <= 5, !prior.isEmpty, prior.keys == next.keys else { return nil }
        var down = 0.0, up = 0.0
        for (key, now) in next {
            guard let before = prior[key], now.received >= before.received, now.sent >= before.sent else { return nil }
            down += Double(now.received - before.received)
            up += Double(now.sent - before.sent)
        }
        incoming = down / seconds
        outgoing = up / seconds
    }
    func unusualUpload(after history: [LinkReading]) -> Bool {
        guard history.count >= 12 else { return false }
        let window = history.suffix(30).map(\.outgoing).sorted()
        return outgoing > max(2_000_000, 8 * window[window.count / 2])
    }
}

struct ComplaintIndex {
    let data: Data, day: Int, count: Int
    init?(_ bytes: Data) {
        guard bytes.count >= 12, Array(bytes.prefix(4)) == [83,76,86,49] else { return nil }
        func integer(_ start: Int) -> Int { bytes[start..<(start+4)].reduce(0) { $0 * 256 + Int($1) } }
        let size = integer(8)
        guard (1...220000).contains(size), bytes.count == 12 + 22 * size else { return nil }
        count = size
        day = integer(4)
        data = bytes
    }
    static func normalize(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.range(of: #"^\+?[0-9 ().-]+$"#, options: .regularExpression) != nil else { return nil }
        let digits = input.filter(\.isNumber)
        let local = digits.count == 11 && digits.first == "1" ? String(digits.dropFirst()) : digits
        guard (!input.hasPrefix("+") || digits.count == 11),
              local.range(of: #"^[2-9][0-9]{2}[2-9][0-9]{6}$"#, options: .regularExpression) != nil else { return nil }
        return "+1" + local
    }
    struct Report {
        let count: Int, last: Int, label: String
    }
    func lookup(_ normalized: String, today: Int) -> Report? {
        guard (0...120).contains(today - day) else { return nil }
        let key = Array(SHA256.hash(data: Data(normalized.utf8)).prefix(12))
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2, p = 12 + mid * 22
            let found = data[p..<(p+12)]
            if found.lexicographicallyPrecedes(key) { low = mid + 1 }
            else if found.elementsEqual(key) {
                func word(_ i: Int) -> Int { Int(data[p + 12 + i*2]) * 256 + Int(data[p + 13 + i*2]) }
                let robo = word(0) + word(1), hangup = word(2), last = word(4)
                let total = robo + hangup + word(3)
                guard total > 0, last < day, last >= today - 365 else { return nil }
                let label = robo * 2 >= total ? "Robocall reported" : hangup * 2 >= total ? "Hang-up call reported" : "Unwanted call reported"
                return Report(count: total, last: last, label: label)
            } else { high = mid }
        }
        return nil
    }
    static func summary(_ raw: String, index: ComplaintIndex?) -> (String, String, Bool) {
        guard let phone = normalize(raw) else { return ("Enter a US number", "Use ten digits or include +1.", false) }
        let now = Int(Date().timeIntervalSince1970 / 86400)
        guard let index, (0...120).contains(now - index.day) else { return ("Reports unavailable", "The offline list needs an update.", false) }
        guard let match = index.lookup(phone, today: now) else {
            return ("No matching report", "This number may still be spoofed. Verify the caller independently.", false)
        }
        let date = String(Date(timeIntervalSince1970: Double(match.last * 86400)).ISO8601Format().prefix(10))
        return (match.label, "\(match.count) FCC complaint\(match.count == 1 ? "" : "s") · Last reported \(date). A displayed number can be spoofed.", true)
    }
}

enum Advisor {
    static func answer(_ text: String, report: Inspection) -> String {
        let s = text.lowercased()
        if s.contains("already paid") || s.contains("sent money") || s.contains("already sent") {
            return "Contact the bank or payment service through its app now. Ask it to stop or recall the transfer. Keep your receipt and the conversation."
        }
        if s.contains("clicked") || s.contains("entered my password") {
            return "Close the page. If you entered credentials, open the official app yourself, reset the password and review signed-in devices."
        }
        if !report.signals.isEmpty {
            return report.signals.prefix(3).map { $0.title + " · " + $0.advice }.joined(separator: "\n\n")
        }
        if s.contains("traffic") || s.contains("upload") {
            return "Open Home → Network traffic. A large upload can be a backup or video call. Check App Privacy Report for domains contacted by each app."
        }
        if s.contains("caller") || s.contains("phone number") || s.contains("voice") {
            return "Use Calls & voice to check US complaints or review what was said. Don’t rely on a familiar voice. Call back on a saved number."
        }
        if s.contains("privacy") || s.contains("tracking") || s.contains("ads") {
            return "Open Settings → Privacy & Security → Tracking on your iPhone. Review existing permissions and turn off requests to track."
        }
        if s.contains("family") || s.contains("parent") || s.contains("child") {
            return "Agree on a family verification phrase in person. Call the known number before acting on a request from a new one."
        }
        if !report.hosts.isEmpty { return "Destination: " + report.hosts.joined(separator: ", ") + ". " + report.summary }
        return "I can check a request, explain a link or help after a payment. Include what the sender asked you to do. Leave out passwords and codes."
    }
}
