import XCTest
@testable import HolySteps

/// Invite secrets go after "#" (FIXPLAN S7): a browser never sends that part to holysteps.org, so the code (for a
/// shared baby log or partner coaching, the key itself) stays out of server logs and link previews.
final class InviteLinksTests: XCTestCase {
    func testNewLinksKeepTheCodeOutOfThePathAndQuery() throws {
        for (code, kind) in [("LINK-ABCDEFGHJK-QRSTUVWXYZ234567", nil), ("ABCD2345EFGH6789JKLM2345NPQR", "baby"), ("FAITH-ABC2345678", "baby")] {
            let url = InviteLinks.url(code: code, kind: kind)
            let comps = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(comps.host, "holysteps.org")
            XCTAssertEqual(comps.path, "/join")
            XCTAssertNil(comps.query, "nothing secret in the query: \(url)")
            XCTAssertFalse(url.path.contains(code))
            XCTAssertTrue(comps.fragment?.contains("c=" + code) == true, url.absoluteString)
            // And it reads back.
            let back = InviteLinks.parts(url)
            XCTAssertEqual(back.code, code)
            XCTAssertEqual(back.kind, code.contains("-") ? nil : kind, "a kind only for codes without a prefix")
        }
        XCTAssertEqual(InviteLinks.url(code: "  ABCD2345EFGH6789  ", kind: "safety").absoluteString,
                       "https://holysteps.org/join#c=ABCD2345EFGH6789&t=safety")
    }

    func testOldLinksStillWork() {
        let old = URL(string: "https://holysteps.org/join?c=ABCD2345EFGH6789&t=baby")!
        XCTAssertEqual(InviteLinks.parts(old).code, "ABCD2345EFGH6789")
        XCTAssertEqual(InviteLinks.parts(old).kind, "baby")
        let scheme = URL(string: "holysteps://join?c=FAITH-ABC2345678")!
        XCTAssertEqual(InviteLinks.parts(scheme).code, "FAITH-ABC2345678")
        let newScheme = URL(string: "holysteps://join#c=FAITH-ABC2345678")!
        XCTAssertEqual(InviteLinks.parts(newScheme).code, "FAITH-ABC2345678")
        // The fragment wins over a query when both are there.
        XCTAssertEqual(InviteLinks.parts(URL(string: "https://holysteps.org/join?c=OLD#c=NEW")!).code, "NEW")
        // Not a link, or a link with no code.
        XCTAssertNil(InviteLinks.code(inLink: "FAITH-ABC2345678"))
        XCTAssertNil(InviteLinks.code(inLink: "https://holysteps.org/join"))
        XCTAssertEqual(InviteLinks.code(inLink: " https://holysteps.org/join#c=PAIR-ABCDEFGHJK "), "PAIR-ABCDEFGHJK")
    }
}
