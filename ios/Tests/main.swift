import Foundation
func require(_ ok: Bool, _ message: String) {
    if !ok { fatalError(message) }
}
let test = Inspection("Urgent! Buy a gift card and share your verification code. https://bit.ly/example")
require(test.hosts.contains("bit.ly"), "Host extraction failed")
require(Set(test.signals.map { $0.title }) == ["Private information", "Payment request", "Pressure to act", "Shortened link", "Possible phishing request"], "Combined SMS and rule checks")
require(Inspection("Lunch tomorrow at noon?").signals.isEmpty, "Unexpected warning")
require(Inspection("URGENT! Urgent!").signals.count == 1, "Duplicate warnings")
require(Inspection("h\u{200B}ello").signals.count == 1, "Hidden formatting")
require(Inspection("http://example.org/path").signals.contains { $0.title == "Unencrypted link" }, "HTTP")
require(Inspection("https://example.org/").signals.isEmpty, "Unexpected HTTPS warning")
require(Inspection("Please send me your OTP.").signals.contains { $0.title == "Private information" }, "OTP")
require(Inspection("Scan this QR code to restore account access.").signals.contains { $0.title == "QR sign-in request" }, "QR")
require(Inspection("Scan the QR code for today's menu.").signals.isEmpty, "Menu")
require(Inspection("Wire the balance to the replacement account.").signals.contains { $0.title == "Payment request" }, "Redirect")
print("Eleven checks passed")
let sample = ByteSample(received: 100, sent: 200)
let base = ["wifi":sample]
let more = ["wifi":ByteSample(received: 2100, sent: 8200)]
let interval = LinkReading(base,more,seconds:2)!
require(interval.incoming == 1000 && interval.outgoing == 4000,"Traffic direction")
require(LinkReading(more,base,seconds:1) == nil,"Counter wrap")
require(LinkReading(base,["cell":sample],seconds:1) == nil,"Changed interface")
require(LinkReading(base,more,seconds:0) == nil,"Invalid clock")
require(LinkReading(base,more,seconds:60) == nil,"Suspended session")
require(LinkReading([:],[:],seconds:1) == nil,"No interfaces")
let jump = LinkReading(base,["wifi":ByteSample(received:100,sent:5000200)],seconds:1)!
require(jump.unusualUpload(after:Array(repeating:interval,count:15)),"Upload anomaly")
require(!jump.unusualUpload(after:Array(repeating:interval,count:4)),"Warmup")
require(!jump.unusualUpload(after:Array(repeating:jump,count:20)),"High baseline")
require(ComplaintIndex.normalize("(212) 555-0199") == "+12125550199","US normalization")
require(ComplaintIndex.normalize("+44 20 7123 4567") == nil,"Wrong country")
require(ComplaintIndex(Data()) == nil,"Empty list")
require(Inspection("I lost my phone. This is my new number. Send money and keep this secret.").shouldFilter,"Multiple indicators")
require(!Inspection("Your one-time code is private. Do not share it with anyone.").shouldFilter,"Routine notification")
require(!Inspection("Payment received. Thanks.").shouldFilter,"Receipt")
require(!Inspection("Reminder: urgent meeting").shouldFilter,"Urgency alone")
require(Inspection("Claim your lottery prize with a gift card processing fee").shouldFilter,"Prize fee")
let notice = Inspection.privacy("We do not sell personal information.",notice:true)
require(notice.excerpt?.contains("do not sell") == true, "Keep negation")
require(!notice.summary.contains("do not sell") && !notice.signals.isEmpty, "Keep excerpts out of the journal and speech")
let address = Inspection.privacy("test@example.org",notice:false)
require(address.summary.contains("email address") && !address.summary.contains("example.org"), "Only categories in advice")
require(Inspection.privacy("Postal code 12345",notice:false).signals.isEmpty, "Postal code is not a sign-in code")
require(!Inspection.privacy("PIN: 0123",notice:false).signals.isEmpty, "Detect a PIN")
require(!Inspection.privacy("Your login code is 123456",notice:false).signals.isEmpty, "Security codes")
require(Inspection.privacy("Lunch tomorrow?",notice:false).signals.isEmpty, "Ordinary sharing")
struct MessageFixture: Decodable {
    let text: String
    let request: Bool
    let junk: Bool
}
let testRoot = FileManager.default.fileExists(atPath:"ios/Tests/messages.json") ? "ios/" : ""
struct NoticeFixture: Decodable {
    let text: String
    let kind: String
}
let notices = try JSONDecoder().decode([NoticeFixture].self, from: Data(contentsOf: URL(fileURLWithPath: testRoot + "Tests/notices.json")))
require(!notices.isEmpty, "Missing privacy notice fixtures")
let noticeKinds: [String: NoticeLanguage.Kind] = [
    "none": .none, "terms": .terms, "choice": .choice, "sale": .sale, "defaultSale": .defaultSale
]
for (index, sample) in notices.enumerated() {
    let result = Inspection.privacy(sample.text, notice:true)
    require(result.heading == noticeKinds[sample.kind]?.heading, "Privacy notice mismatch at fixture \(index)")
    require((result.excerpt == nil) == (sample.kind == "none"), "Privacy evidence mismatch at fixture \(index)")
    require(!result.shouldFilter, "A privacy notice cannot cause a Junk verdict")
}
let combined = Inspection.privacy("Personalized ads. We sell your data by default. You may opt out.", notice:true)
require(combined.excerpt?.hasPrefix("We sell your data by default") == true, "Surface sale before advertising")
require(combined.summary.contains("unknown"), "A policy cannot establish account consent")
struct PaymentFixture: Decodable {
    let text: String
    let review: Bool
}
let payments = try JSONDecoder().decode([PaymentFixture].self, from: Data(contentsOf: URL(fileURLWithPath: testRoot + "Tests/payments.json")))
require(!payments.isEmpty, "Missing payment fixtures")
for (index, sample) in payments.enumerated() {
    let report = Inspection(sample.text)
    let hasCue = report.signals.contains { $0.advice == MobilePayment.advice }
    require(hasCue == sample.review, "Payment cue mismatch at fixture \(index)")
    require(!report.shouldFilter, "Payment cue alone must not trigger Junk at fixture \(index)")
    let receipt = Inspection(sample.text, receipt: true)
    require(receipt.summary == MobilePayment.advice, "Missing independent payment check")
}
let fixtures = try JSONDecoder().decode([MessageFixture].self, from:Data(contentsOf:URL(fileURLWithPath:testRoot + "Tests/messages.json")))
require(!fixtures.isEmpty, "Missing message fixtures")
for (index, sample) in fixtures.enumerated() {
    let report = Inspection(sample.text)
    require(report.hasActiveRequest == sample.request, "Request mismatch at fixture \(index)")
    require(report.shouldFilter == sample.junk, "Junk mismatch at fixture \(index)")
}
require(!PaymentDigits.valid("12341111") && !PaymentDigits.valid("12342222"), "Reject long pastes")
require(!PaymentDigits.valid("") && !PaymentDigits.valid(" 1234") && !PaymentDigits.valid("12x4"), "Invalid digit input")
require(PaymentDigits.valid("0001"), "Leading zeros")
let snap = CallerLabels("2027-01-02\n12125551234\n")!
let firstDay = Date(timeIntervalSince1970: Double(snap.day * 86400))
require(!snap.current(at:firstDay.addingTimeInterval(-1)), "Future labels")
require(snap.current(at:firstDay.addingTimeInterval(121*86400-1)), "Full last UTC day")
require(!snap.current(at:firstDay.addingTimeInterval(121*86400)), "Expired labels")
require(CallerLabels("2027-01-02\n") == nil, "Cannot load an empty directory")
require(Advisor.recovery("I already sent my password").map(\.title) == ["Password or PIN shared"], "Credential incident")
require(Advisor.recovery("I already shared my code").map(\.title) == ["Code shared"], "Code incident")
require(Advisor.recovery("I sent money and my password").count == 2, "Combined incident")
require(Advisor.recovery("I sent my password but no money").count == 1, "Ignore unrelated denial")
require(Advisor.recovery("I sent my postal code").isEmpty, "Postal code is not an account code")
require(Advisor.answer("I already sent it",report:Inspection("I already sent it")).contains("What did you send"), "Clarify ambiguity")
require(Advisor.answer("I already paid",report:Inspection("I already paid")).contains("recall"),"Recovery")
let root = FileManager.default.fileExists(atPath:"ios/Vigil/fcc-voice.bin") ? "ios/" : ""
do {
    let raw = try Data(contentsOf:URL(fileURLWithPath:root + "Vigil/fcc-voice.bin"))
    guard let lookup = ComplaintIndex(raw) else { fatalError("Invalid FCC asset") }
    require(lookup.count > 1000,"FCC coverage")
    let labels = try String(contentsOfFile:root + "Extensions/reported.txt",encoding:.utf8).split(separator:"\n").dropFirst().map(String.init)
    require(labels.count > 10 && labels == Set(labels).sorted(),"Call directory entries")
    require(labels.contains(where:{ lookup.lookup("+"+$0,today:lookup.day) != nil }),"No real complaint matches")
    require(lookup.lookup("+"+labels[0],today:lookup.day + 121) == nil,"Expired reports")
}
print("Dashboard checks passed")
