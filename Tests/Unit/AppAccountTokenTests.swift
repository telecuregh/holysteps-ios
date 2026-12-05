import XCTest
@testable import HolySteps

/// The appAccountToken every App Store purchase carries must be the server's UUIDv5 of the Firebase uid
/// (appleCore.ts appAccountTokenFor, namespace 6f1c2b7e-1d0a-4b55-9b8e-2f6a3c9d4e10), or the server can't bind it.
final class AppAccountTokenTests: XCTestCase {
    @MainActor func testMatchesServerUUIDv5() {
        // Same value as Node's appAccountTokenFor("abc123") and Python's uuid.uuid5(namespace, "abc123").
        XCTAssertEqual(StoreKitManager.appAccountToken(forUid: "abc123").uuidString.lowercased(), "259d8ee1-c94c-54c4-ba9c-f59ee2219732")
    }

    @MainActor func testRFCVectorForDNSNamespace() {
        // RFC 9562 / Python: uuid5(NAMESPACE_DNS, "python.org") = 886313e1-3b8a-5372-9b90-0c9aee199e5d.
        let dns = UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8")!
        XCTAssertEqual(StoreKitManager.uuidV5(namespace: dns, name: "python.org").uuidString.lowercased(), "886313e1-3b8a-5372-9b90-0c9aee199e5d")
    }
}
