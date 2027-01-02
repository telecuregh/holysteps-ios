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
require(Inspection.privacyReview("We do not sell personal information.",notice:true).contains("do not sell"),"Keep negation")
require(Advisor.answer("I already paid",report:Inspection("I already paid")).contains("recall"),"Recovery")
if FileManager.default.fileExists(atPath:"ios/Vigil/fcc-voice.bin") {
    let raw = try Data(contentsOf:URL(fileURLWithPath:"ios/Vigil/fcc-voice.bin"))
    guard let lookup = ComplaintIndex(raw) else { fatalError("Invalid FCC asset") }
    require(lookup.count > 1000,"FCC coverage")
    let labels = try String(contentsOfFile:"ios/Extensions/reported.txt",encoding:.utf8).split(separator:"\n").dropFirst().map(String.init)
    require(labels.count > 10 && labels == Set(labels).sorted(),"Call directory entries")
    require(labels.contains(where:{ lookup.lookup("+"+$0,today:lookup.day) != nil }),"No real complaint matches")
    require(lookup.lookup("+"+labels[0],today:lookup.day + 121) == nil,"Expired reports")
}
print("Dashboard checks passed")
