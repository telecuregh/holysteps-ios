import CallKit
import Foundation

final class CallDirectory: CXCallDirectoryProvider {
    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        if context.isIncremental { context.removeAllIdentificationEntries() }
        guard let source = Bundle.main.url(forResource:"reported",withExtension:"txt"),
              let data = try? String(contentsOf:source,encoding:.utf8) else {
            context.cancelRequest(withError:NSError(domain:"ShieldLark.Calls",code:1))
            return
        }
        let lines = data.split(separator:"\n")
        if let stamp = lines.first, let date = ISO8601DateFormatter().date(from:String(stamp) + "T00:00:00Z"),
           (0...120 * 86400).contains(Int(Date().timeIntervalSince(date))) {
            let numbers = Set(lines.dropFirst().compactMap { Int64($0) }).sorted()
            for phone in numbers where phone > 11999999999 && phone < 20000000000 {
                context.addIdentificationEntry(withNextSequentialPhoneNumber:phone,label:"ShieldLark · FCC complaints")
            }
        }
        context.completeRequest()
    }
}
