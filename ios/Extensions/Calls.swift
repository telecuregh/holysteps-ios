import CallKit
import Foundation

final class CallDirectory: CXCallDirectoryProvider {
    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        if context.isIncremental { context.removeAllIdentificationEntries() }
        guard let labels = CallerLabels.bundled else {
            context.cancelRequest(withError:NSError(domain:"ShieldLark.Calls",code:1))
            return
        }
        if labels.current() {
            for phone in labels.numbers {
                context.addIdentificationEntry(withNextSequentialPhoneNumber:phone,label:"ShieldLark · FCC complaints")
            }
        }
        context.completeRequest()
    }
}
