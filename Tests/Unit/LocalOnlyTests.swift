import XCTest
import CryptoKit
@testable import HolySteps

/// The relay's wire rules must match the server (server-fix src/localOnly/relayCore.ts) and Android (RELAY-API.md).
final class RelayCryptoTests: XCTestCase {
    func testCapsMatchTheServersFormats() {
        let c = RelayCrypto.caps(secret: "ABCDEFGHJKLMNPQRSTUVWXYZ23")
        XCTAssertNotNil(c.mb.range(of: "^[0-9a-f]{32}$", options: .regularExpression))
        for cap in [c.w, c.r, c.readerTag(seed: Data(repeating: 7, count: 32))] {
            XCTAssertNotNil(cap.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression), cap)
        }
        XCTAssertNotEqual(c.w, c.r)
        XCTAssertEqual(c, RelayCrypto.caps(secret: "ABCDEFGHJKLMNPQRSTUVWXYZ23"), "deterministic")
        XCTAssertNotEqual(c.mb, RelayCrypto.caps(secret: "ABCDEFGHJKLMNPQRSTUVWXYZ24").mb)
    }

    func testBoxesAreExactlyABucketAndOpenOnlyInTheirScope() throws {
        let c = RelayCrypto.caps(secret: "invite:HABIT-ABCDEFGHJK")
        for size in [10, 900, 3000, 60_000] {
            let json = Data(repeating: 0x61, count: size)
            let box = try XCTUnwrap(RelayCrypto.seal(json, caps: c))
            let raw = try XCTUnwrap(Data(base64Encoded: box))
            XCTAssertTrue(RelayCrypto.buckets.contains(raw.count), "\(raw.count)")
            XCTAssertEqual(RelayCrypto.open(box, caps: c), json)
            XCTAssertNil(RelayCrypto.open(box, caps: RelayCrypto.caps(secret: "other")))
        }
        XCTAssertNil(RelayCrypto.seal(Data(count: 70_000), caps: c), "too big for one item")
    }

    func testProofOfWorkMeetsTheServersRule() {
        let mb = "00112233445566778899aabbccddeeff", day = "2026-12-15"
        let n = RelayCrypto.solvePow(mb: mb, day: day, bits: 12)
        let h = Data(SHA256.hash(data: Data("hs-relay-pow-v1|\(mb)|\(day)|\(n)".utf8)))
        XCTAssertGreaterThanOrEqual(RelayCrypto.leadingZeroBits(h), 12)
        // The server's own vector (audit/local-only/vectors/relay_v1.json).
        let v = Data(SHA256.hash(data: Data("hs-relay-pow-v1|\(mb)|\(day)|cj".utf8)))
        XCTAssertEqual(RelayCrypto.leadingZeroBits(v), 13)
    }
}

/// Every replica applies the same operations the same way (RELAY-API.md "Item plaintext").
final class RelayOpsTests: XCTestCase {
    private func enc(_ w: [FSWrite]) -> [[String: Any]] { w.map(RelayOps.encode) }

    func testBatchesAreAtomicAndPreconditionsHold() {
        var docs: [String: [String: FSValue]] = [:]
        XCTAssertTrue(RelayOps.apply(enc([.set("sg/a", ["memberUids": .array([.string("m1")]), "n": .int(1)], mustNotExist: true)]), to: &docs, at: 1))
        // A second create of the same document fails, and nothing in its batch lands.
        XCTAssertFalse(RelayOps.apply(enc([.set("sg/b", ["x": .int(1)]), .set("sg/a", [:], mustNotExist: true)]), to: &docs, at: 2))
        XCTAssertNil(docs["sg/b"])
        XCTAssertTrue(RelayOps.apply(enc([.update("sg/a", ["at": .int(5)], increments: ["n": 2], unions: ["memberUids": [.string("m2"), .string("m1")]])]), to: &docs, at: 3))
        XCTAssertEqual(docs["sg/a"]?["n"], .int(3))
        XCTAssertEqual(docs["sg/a"]?["memberUids"]?.array, [.string("m1"), .string("m2")])
        XCTAssertTrue(RelayOps.apply(enc([.update("sg/a", [:], removals: ["memberUids": [.string("m1")]])]), to: &docs, at: 4))
        XCTAssertEqual(docs["sg/a"]?["memberUids"]?.array, [.string("m2")])
        XCTAssertFalse(RelayOps.apply(enc([.update("sg/missing", ["x": .int(1)])]), to: &docs, at: 5), "update needs the document")
        XCTAssertTrue(RelayOps.apply(enc([.createStamped("sg/a/items/1", ["t": .string("hi")], serverTime: ["at"])]), to: &docs, at: 99))
        XCTAssertEqual(docs["sg/a/items/1"]?["at"], .int(99))
        XCTAssertTrue(RelayOps.apply(enc([.delete("sg/a/items/1")]), to: &docs, at: 6))
        XCTAssertNil(docs["sg/a/items/1"])
    }

    func testQueriesFilterAndSortLikeFirestore() {
        let docs = (1...5).map { FSDoc(path: "testimonies/\($0)", fields: ["at": .int(Int64($0)), "type": .string($0 % 2 == 0 ? "praise" : "request")]) }
        let even = docs.filter { RelayQuery.matches($0.fields, .init(field: "type", op: "EQUAL", value: .string("praise"))) }
        XCTAssertEqual(even.map(\.id), ["2", "4"])
        let newest = RelayQuery.sort(docs, orderBy: "at", descending: true, thenBy: nil, thenDescending: false, limit: 2)
        XCTAssertEqual(newest.map(\.id), ["5", "4"])
        XCTAssertTrue(RelayOps.expired(["exp": .int(10)], now: 11))
        XCTAssertFalse(RelayOps.expired(["exp": .int(10)], now: 9))
    }

    func testAccountRecordsNeverLeaveThePhone() {
        for path in ["users/abc", "publicProfiles/abc", "consents/abc", "safetyDevices/abc", "trust/abc", "usage/abc"] {
            XCTAssertEqual(RelayDocs.kind(ofScope: RelayDocs.scope(of: path)!), .local, path)
        }
        XCTAssertEqual(RelayDocs.scope(of: "sg/g1/items/x"), "sg/g1")
        XCTAssertEqual(RelayDocs.kind(ofScope: "sg/g1"), .group)
        XCTAssertEqual(RelayDocs.scope(of: "testimonies/p1/comments/c"), "pub:testimonies")
        XCTAssertEqual(RelayDocs.kind(ofScope: "report:contentReports"), .report)
        XCTAssertNil(RelayDocs.derivedSecret("sg/g1"), "a group's secret only comes from its invite")
        XCTAssertEqual(RelayDocs.derivedSecret("inviteCodes/HABIT-ABCDEFGHJK"), "invite:HABIT-ABCDEFGHJK")
    }
}

/// Owner decisions 6 and the usage-counts addition: no request carries an id of any kind.
final class NoIdentifierInRequestsTests: XCTestCase {
    private let idKeys: Set<String> = ["uid", "userId", "accountId", "deviceId", "device", "idfv", "idfa", "installId", "install",
                                       "session", "sessionId", "email", "appAccountToken", "memberId"]

    private func keys(_ any: Any) -> Set<String> {
        var out: Set<String> = []
        if let d = any as? [String: Any] { for (k, v) in d { out.insert(k); out.formUnion(keys(v)) } }
        if let a = any as? [Any] { for v in a { out.formUnion(keys(v)) } }
        return out
    }

    func testUsageCountsBatchHasOnlyTheAgreedFields() {
        let p = UsageCounts.payload(day: "2026-12-14", counts: ["sermon_played": 2000, "walk_started": 1], version: "1.4.411", osMajor: 18, country: "US", paid: false)
        XCTAssertEqual(Set(p.keys), ["day", "app", "ver", "os", "cc", "plan", "counts"])
        XCTAssertEqual((p["counts"] as? [String: Int])?["sermon_played"], 999, "counts are capped")
        XCTAssertEqual(p["os"] as? String, "18")
        XCTAssertTrue(keys(p).isDisjoint(with: idKeys))
    }

    func testCycleAndJournalAreCountedOnlyCoarsely() {
        XCTAssertEqual(UsageCounts.countedName("Period days"), "cycle_opened")
        XCTAssertEqual(UsageCounts.countedName("Pregnancy week 12"), "cycle_opened")
        XCTAssertEqual(UsageCounts.countedName("Faith journal"), "journal_opened")
        XCTAssertEqual(UsageCounts.countedName("Bible Quiz"), "bible_quiz")
        // Sensitive areas: one "opened" flag each, never a sub-feature.
        XCTAssertEqual(UsageCounts.countedName("Baby feeding log"), "baby_opened")
        XCTAssertEqual(UsageCounts.countedName("Freedom urge check"), "freedom_opened")
        XCTAssertEqual(UsageCounts.countedName("Sleep tracker"), "wellness_opened")
        XCTAssertEqual(UsageCounts.areaFlags, ["cycle_opened", "baby_opened", "freedom_opened", "wellness_opened"])
    }

    /// An area flag is 0/1 a day however often the area is opened; other features count.
    func testAreaFlagsAreOncePerDay() throws {
        guard !UsageCounts.excluded else { return }
        let name = "usage-test-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        let u = UsageCounts(defaults: d)
        for _ in 0..<5 { u.count("Period days", day: "2026-12-15"); u.count("Baby feeding", day: "2026-12-15"); u.count("Bible Quiz", day: "2026-12-15") }
        let today = (d.dictionary(forKey: UsageCounts.countsKey) as? [String: [String: Int]])?["2026-12-15"] ?? [:]
        XCTAssertEqual(today["cycle_opened"], 1); XCTAssertEqual(today["baby_opened"], 1); XCTAssertEqual(today["bible_quiz"], 5)
    }

    func testPassAndMigrationBodiesCarryNoId() {
        XCTAssertEqual(Set(EntPass.body(jws: "a.b.c").keys), ["jws"])
        XCTAssertTrue(LegacyAccountMigration.body().isEmpty)
    }

    func testNoDeviceIdentifiersInTheApp() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        let dir = root.appendingPathComponent("Sources")
        var hits: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            let text = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
            for bad in ["identifierForVendor", "advertisingIdentifier", ".appAccountToken(", "registerForRemoteNotifications"] where text.contains(bad) {
                hits.append("\(path): \(bad)")
            }
        }
        XCTAssertEqual(hits, [])
    }
}

final class LocalOnlyRulesTests: XCTestCase {
    func testAIIsForPaidAdultsOnlyInEveryCountry() {
        XCTAssertNil(AIAccess.refusal(teen: false, kids: false, paid: true))
        XCTAssertNotNil(AIAccess.refusal(teen: false, kids: false, paid: false), "free tier is locked")
        XCTAssertNotNil(AIAccess.refusal(teen: true, kids: false, paid: true))
        XCTAssertNotNil(AIAccess.refusal(teen: false, kids: true, paid: true))
    }

    func testTeenCountIsThisMonthOnlyAndNeverAStreak() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        XCTAssertEqual(MonthDays.count(days: ["2026-12-01", "2026-12-14", "2026-11-30"], today: today, calendar: cal), 2)
        XCTAssertFalse(MonthDays.text(3, spanish: false).lowercased().contains("in a row"))
        XCTAssertEqual(MonthDays.share(3, spanish: false), "I spent time with God 3 days this month. holysteps.org/get")
    }

    func testSOSTextHasNoHotlineAndAMapLink() {
        let t = SafetyAlertShare.text(kind: "SOS", name: "Ruth", lat: 42.1, lng: -72.6, spanish: false)
        XCTAssertTrue(t.hasPrefix("SOS from Ruth"))
        XCTAssertTrue(t.contains("https://maps.apple.com/?ll=42.10000,-72.60000"))
    }

    func testSermonLinksNeedAPlanExceptThisWeeks() {
        XCTAssertTrue(SermonAccess.canPlay(isThisWeeks: true, isFreeStory: false, paid: false, teenAllowed: true))
        XCTAssertFalse(SermonAccess.canPlay(isThisWeeks: false, isFreeStory: false, paid: false, teenAllowed: true))
        XCTAssertFalse(SermonAccess.canPlay(isThisWeeks: true, isFreeStory: false, paid: true, teenAllowed: false))
    }

    func testConsentTextsFollowTheRules() {
        for a in ConsentArea.allCases {
            XCTAssertTrue(Consents.areaTitle(a, teen: false, spanish: false).hasPrefix("Keep your"))
            XCTAssertTrue(Consents.areaTitle(a, teen: false, spanish: true).hasPrefix("¿Guardar"))
            XCTAssertTrue(Consents.areaBody(a, teen: false, spanish: false).joined().contains("never sends it to AI"))
        }
        XCTAssertTrue(Consents.prayerWallTexts(spanish: false).body.joined().contains("aren't end-to-end encrypted"))
        XCTAssertEqual(Consents.notNow(spanish: true), "Ahora no")
    }

    func testFreeWeekIsNeverATrialAndEndsWithDataKept() {
        let w = FreeWeekStatus.ended(spanish: false)
        XCTAssertFalse((w.title + w.body).lowercased().contains("trial"))
        XCTAssertTrue(w.body.contains("everything you saved is still here"))
        XCTAssertTrue(PlanLapseNotice.endedWords(spanish: false).body.contains("Everything you saved is still here"))
    }

    /// Contract 9a(6): a Kids Profile sends nothing: no usage counts, no plan pass, no AI.
    @MainActor func testKidsProfileSendsNothing() {
        let was = KidsMode.active
        KidsMode.active = true
        defer { KidsMode.active = was }
        XCTAssertTrue(UsageCounts.excluded)
        XCTAssertNil(EntPass.current)
        XCTAssertNotNil(AIAccess.refusal(teen: false, kids: KidsMode.active, paid: true))
    }
}

/// Owner, Dec 15: no AI provider is named anywhere in the app, in code strings or in any bundled text, and the one
/// neutral line is there in English and Spanish.
final class NoAIProviderNamesTests: XCTestCase {
    private func root() -> URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    func testNoProviderNamesInStringsOrResources() throws {
        let names = try NSRegularExpression(pattern: "\\b(Gemini|Groq|OpenAI|ChatGPT|Anthropic|Mistral|DeepSeek)\\b|Google may keep")
        let literal = try NSRegularExpression(pattern: "\"(?:[^\"\\\\\\n]|\\\\.)*\"")
        let fm = FileManager.default
        for dir in ["Sources", "Resources", "Widget", "Watch"] {
            guard let e = fm.enumerator(at: root().appendingPathComponent(dir), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where ["swift", "json", "strings"].contains(url.pathExtension) {
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let ns = text as NSString
                // Swift: only string literals (what a person can see); bundled texts: all of it.
                let spans = url.pathExtension == "swift"
                    ? literal.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
                    : [text]
                for s in spans {
                    let m = names.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
                    XCTAssertNil(m, "\(url.lastPathComponent): \(s.prefix(120))")
                }
            }
        }
    }

    func testProviderLineInBothLanguages() {
        let table = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(table.translate(AIConsent.providerLine, depth: 0),
                       "El chat con IA se envía a nuestro proveedor de IA para responderte. HolySteps no lo guarda.")
    }
}

/// The AI authorizations A5a/A5b v3 (IN-APP-STRINGS.md): neutral texts, a year, then asked again.
final class AIAuthorizationTests: XCTestCase {
    func testTextsNameNoProviderOrRetentionAndExpireAfterAYear() {
        for a in AIAuthorization.allCases {
            for es in [false, true] {
                let all = ([a.title(es), AIAuthorization.intro(es)] + a.rows(es, expiry: "X").map { $0.0 + " " + $0.1 }).joined(separator: " ")
                for bad in ["Gemini", "Groq", "OpenAI", "{providerName}", "{retentionDays}", " days.", "train"] { XCTAssertFalse(all.contains(bad), "\(a) \(es) \(bad)") }
                XCTAssertTrue(all.contains(es ? "nuestro proveedor de servicios de IA" : "our AI service provider"))
            }
        }
        XCTAssertEqual(AIAuthorization.chat.rawValue, "auth.ai.chat.v3")
        XCTAssertEqual(AIAuthorization.journal.rawValue, "auth.ai.journal.v3")
        let now: Int64 = 1_000_000
        let rec: [String: Any] = ["sig": "AM", "at": now, "exp": now + AIAuthorization.yearMs]
        XCTAssertTrue(AIAuthorization.valid(rec, now: now + 1))
        XCTAssertFalse(AIAuthorization.valid(rec, now: now + AIAuthorization.yearMs), "asked again after a year")
        XCTAssertFalse(AIAuthorization.valid(["sig": " ", "exp": now * 2], now: now), "a signature is needed")
        XCTAssertFalse(AIAuthorization.valid(nil, now: now))
    }
}
