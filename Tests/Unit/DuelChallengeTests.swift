import XCTest
import CryptoKit
@testable import HolySteps

/// Shareable Scripture Duel challenges (DUEL-CHALLENGE-CONTRACT.md). The rounds come from the code alone, so every vector
/// of duel_vectors_v1.json (4 codes x 6 modes, made by duel_ref.py and asserted on Android too) must come out the same
/// from DuelSplitMix64 and the bundled, frozen duel_pool_v1.json.
final class DuelChallengeTests: XCTestCase {
    // MARK: Files

    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }

    private func poolData() throws -> Data {
        if let u = Bundle.main.url(forResource: "duel_pool_v1", withExtension: "json"), let d = try? Data(contentsOf: u) { return d }
        return try Data(contentsOf: Self.repoRoot.appendingPathComponent("Resources/duel_pool_v1.json"))
    }
    private func pool() throws -> DuelPool { try XCTUnwrap(DuelChallenge.decodePool(try poolData())) }

    private struct Vector { let code: String; let cid: String; let modes: [String: (seed: String, rounds: [ChallengeRound])] }

    private func vectors() throws -> [Vector] {
        let data: Data
        if let u = Bundle(for: Self.self).url(forResource: "duel_vectors_v1", withExtension: "json"), let d = try? Data(contentsOf: u) { data = d }
        else { data = try Data(contentsOf: Self.testsDir.appendingPathComponent("duel_vectors_v1.json")) }
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["poolSha256"] as? String, DuelChallenge.poolSha256)
        return try XCTUnwrap(root["vectors"] as? [[String: Any]]).map { e in
            var modes: [String: (seed: String, rounds: [ChallengeRound])] = [:]
            for (mode, mv) in e["modes"] as! [String: [String: Any]] {
                let rounds = (mv["rounds"] as! [[String: Any]]).map { w in
                    ChallengeRound(i: w["i"] as! Int, kind: w["kind"] as! String, verseId: w["verseId"] as? String, blank: w["blank"] as? [Int],
                                   quizIndex: w["quizIndex"] as? Int, prompt: w["prompt"] as? String,
                                   options: (w["options"] as? [String]) ?? [], answer: (w["answer"] as? String) ?? "")
                }
                modes[mode] = (mv["seed"] as! String, rounds)
            }
            return Vector(code: e["code"] as! String, cid: e["cid"] as! String, modes: modes)
        }
    }

    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: Code, ids, PRNG

    func test_splitmix64_matches_known_answers() {
        var r = DuelSplitMix64(seed: 0)
        XCTAssertEqual([r.next(), r.next(), r.next()], [0xE220A8397B1DCDAF, 0x6E789E6AA1B965F4, 0x06C45D188009454F])
        // Lists of 0 or 1 items make no call.
        var s = DuelSplitMix64(seed: 7), t = DuelSplitMix64(seed: 7)
        XCTAssertEqual(s.shuffle([Int]()), [])
        XCTAssertEqual(s.shuffle([1]), [1])
        XCTAssertEqual(s.next(), t.next())
    }

    func test_code_alphabet_and_length_are_enforced() {
        XCTAssertTrue(DuelChallenge.isValid("K7M2QX9HTW4P"))
        for bad in ["K7M2QX9HTW4", "K7M2QX9HTW4PA", "K7M2QX9HTW4O", "K7M2QX9HTW40", "K7M2QX9HTW4I", "K7M2QX9HTW41", "", "k7m2qx9htw4p"] {
            XCTAssertFalse(DuelChallenge.isValid(bad), bad)
        }
        let c = DuelChallenge.newCode()
        XCTAssertTrue(DuelChallenge.isValid(c), c)
        XCTAssertNotEqual(c, DuelChallenge.newCode())
        XCTAssertEqual(DuelChallenge.display("K7M2QX9HTW4P"), "K7M2-QX9H-TW4P")
        let t = DuelChallenge.newToken()
        XCTAssertEqual(t.count, 43)
        XCTAssertFalse(t.contains("=") || t.contains("+") || t.contains("/"))
    }

    func test_typed_code_with_dashes_and_spaces_normalizes() {
        for typed in ["K7M2-QX9H-TW4P", "k7m2 qx9h tw4p", " K7M2_QX9H_TW4P ", "k7m2qx9htw4p"] {
            XCTAssertEqual(DuelChallenge.valid(typed), "K7M2QX9HTW4P", typed)
        }
        XCTAssertNil(DuelChallenge.valid("K7M2-QX9H-TW4O"), "a letter is never fixed")
    }

    func test_cid_pid_and_seed_match_shared_vectors() throws {
        for v in try vectors() {
            XCTAssertEqual(DuelChallenge.cid(v.code), v.cid)
            for (mode, m) in v.modes {
                XCTAssertEqual(String(format: "%016llx", DuelChallenge.seed(pv: 1, mode: mode, code: v.code)), m.seed, "\(v.code) \(mode)")
            }
        }
        XCTAssertEqual(DuelChallenge.cid("K7M2QX9HTW4P"), "0929087823e7c76ca608")
        XCTAssertEqual(DuelChallenge.pid(cid: "0929087823e7c76ca608", playerToken: "t").count, 24)
        XCTAssertEqual(DuelChallenge.authorHash("t").count, 64)
        // One token is one result: the same token gives the same id, another token another.
        XCTAssertEqual(DuelChallenge.pid(cid: "a", playerToken: "t"), DuelChallenge.pid(cid: "a", playerToken: "t"))
        XCTAssertNotEqual(DuelChallenge.pid(cid: "a", playerToken: "t"), DuelChallenge.pid(cid: "a", playerToken: "u"))
    }

    // MARK: The pool and the rounds

    func test_pool_file_hash_matches_contract() throws {
        let data = try poolData()
        XCTAssertEqual(data.count, 143_274)
        XCTAssertEqual(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), DuelChallenge.poolSha256)
        let p = try pool()
        XCTAssertEqual(p.pv, 1)
        XCTAssertEqual(p.verses.count, 178)
        XCTAssertEqual(p.quiz.count, 147)
        XCTAssertEqual(p.books.count, 66)
        // The same file the Android app ships: it is never edited (a change is duel_pool_v2.json).
        XCTAssertEqual(p.books, DuelContent.books)
    }

    func test_rounds_match_shared_vectors_for_every_mode() throws {
        let p = try pool()
        var checked = 0
        for v in try vectors() {
            XCTAssertEqual(Set(v.modes.keys), Set(DuelChallenge.modes))
            for (mode, m) in v.modes {
                let got = DuelChallenge.rounds(pool: p, mode: mode, code: v.code)
                XCTAssertEqual(got.count, m.rounds.count, "\(v.code) \(mode)")
                for (g, w) in zip(got, m.rounds) {
                    XCTAssertEqual(g.i, w.i)
                    XCTAssertEqual(g.kind, w.kind, "\(v.code) \(mode) \(w.i)")
                    XCTAssertEqual(g.verseId, w.verseId, "\(v.code) \(mode) \(w.i)")
                    XCTAssertEqual(g.blank, w.blank, "\(v.code) \(mode) \(w.i)")
                    XCTAssertEqual(g.quizIndex, w.quizIndex, "\(v.code) \(mode) \(w.i)")
                    XCTAssertEqual(g.options, w.options, "\(v.code) \(mode) \(w.i)")
                    XCTAssertEqual(g.answer, w.answer, "\(v.code) \(mode) \(w.i)")
                    checked += 1
                }
            }
        }
        XCTAssertEqual(checked, 4 * (3 + 5 * 5), "4 codes x (3 blanks rounds + 5 modes x 5 rounds)")
    }

    func test_blanks_pick_three_distinct_verses_and_three_distinct_words_each() throws {
        let p = try pool()
        for code in ["K7M2QX9HTW4P", "ABCDEFGHJKLM", "222222223333", "ZZZZYYYYXXXX"] {
            let r = DuelChallenge.rounds(pool: p, mode: "blanks", code: code)
            XCTAssertEqual(r.count, 3)
            XCTAssertEqual(Set(r.compactMap(\.verseId)).count, 3)
            for round in r {
                let b = try XCTUnwrap(round.blank)
                XCTAssertEqual(b.count, 3)
                XCTAssertEqual(Set(b).count, 3)
                XCTAssertEqual(b, b.sorted())
                let verse = try XCTUnwrap(p.verses.first { $0.id == round.verseId })
                XCTAssertTrue(b.allSatisfy { verse.elig.contains($0) && $0 < DuelChallenge.words(verse.en).count })
            }
        }
    }

    func test_where_and_finish_options_are_four_distinct_with_one_answer() throws {
        let p = try pool()
        for code in ["K7M2QX9HTW4P", "ABCDEFGHJKLM", "222222223333", "ZZZZYYYYXXXX"] {
            for mode in ["where", "finish", "quiz", "books"] {
                for r in DuelChallenge.rounds(pool: p, mode: mode, code: code) {
                    XCTAssertEqual(r.options.count, 4, "\(mode) \(code)")
                    XCTAssertEqual(Set(r.options).count, 4)
                    XCTAssertEqual(r.options.filter { $0 == r.answer }.count, 1)
                }
            }
        }
        // Within one challenge a verse or a quiz question is not asked twice (the pool is far bigger than 5).
        let w = DuelChallenge.rounds(pool: p, mode: "where", code: "K7M2QX9HTW4P")
        XCTAssertEqual(Set(w.compactMap(\.verseId)).count, 5)
    }

    func test_mix_uses_each_kind_once_plus_one() throws {
        let p = try pool()
        for code in ["K7M2QX9HTW4P", "ABCDEFGHJKLM", "222222223333", "ZZZZYYYYXXXX", DuelChallenge.newCode(), DuelChallenge.newCode()] {
            let kinds = DuelChallenge.rounds(pool: p, mode: "mix", code: code).map(\.kind)
            XCTAssertEqual(kinds.count, 5)
            XCTAssertEqual(Set(kinds.prefix(4)), Set(["where", "finish", "quiz", "books"]))
            XCTAssertTrue(["where", "finish", "quiz", "books"].contains(kinds[4]))
        }
    }

    func test_rounds_are_deterministic_and_depend_on_mode_and_code() throws {
        let p = try pool()
        let a = DuelChallenge.rounds(pool: p, mode: "quiz", code: "K7M2QX9HTW4P")
        XCTAssertEqual(a, DuelChallenge.rounds(pool: p, mode: "quiz", code: "K7M2QX9HTW4P"))
        XCTAssertNotEqual(a, DuelChallenge.rounds(pool: p, mode: "quiz", code: "ABCDEFGHJKLM"))
        XCTAssertNotEqual(a.map(\.answer), DuelChallenge.rounds(pool: p, mode: "books", code: "K7M2QX9HTW4P").map(\.answer))
    }

    // MARK: Scoring

    func test_scoring_choice_round_matches_duel_content_points() {
        for last in [false, true] {
            for ms in [0, 1, 2999, 3000, 5999, 6000, 14_999, 15_000, 99_999] {
                XCTAssertEqual(Int64(DuelChallenge.choicePoints(correct: true, ms: ms, last: last)),
                               DuelContent.points(correct: true, elapsedMs: Int64(ms), last: last), "\(ms) \(last)")
                XCTAssertEqual(DuelChallenge.choicePoints(correct: false, ms: ms, last: last), 0)
            }
        }
        XCTAssertEqual(4 * DuelChallenge.choicePoints(correct: true, ms: 0, last: false) + DuelChallenge.choicePoints(correct: true, ms: 0, last: true), 60)
    }

    func test_scoring_blanks_round_caps_at_12() {
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 3, ms: 0), 12)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 3, ms: 9_999), 12)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 3, ms: 10_000), 11)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 3, ms: 30_000), 9)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 3, ms: 60_000), 9)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 2, ms: 0), 6)
        XCTAssertEqual(DuelChallenge.blanksPoints(wordsRight: 0, ms: 0), 0)
        XCTAssertEqual(3 * 12, DuelChallenge.maxScore("blanks"))
        XCTAssertTrue(DuelChallenge.sameWord(" “Lord,” ", "Lord") == false)
        XCTAssertTrue(DuelChallenge.sameWord("lord,", "Lord"))
    }

    func test_plausible_result_bounds_match_rules() {
        // Choice: 5c <= s <= 10c + 10, s <= 60, ms 5 s to 75 s.
        XCTAssertTrue(DuelChallenge.plausible(mode: "quiz", s: 60, c: 5, ms: 5_000))
        XCTAssertTrue(DuelChallenge.plausible(mode: "mix", s: 0, c: 0, ms: 75_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 61, c: 5, ms: 20_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 9999, c: 5, ms: 20_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 30, c: 6, ms: 20_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 30, c: 3, ms: 4_999))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 30, c: 3, ms: 75_001))
        XCTAssertFalse(DuelChallenge.plausible(mode: "quiz", s: 4, c: 1, ms: 20_000))
        // Blanks: 3c <= s <= 4c, s <= 36, c <= 9, ms 8 s to 180 s.
        XCTAssertTrue(DuelChallenge.plausible(mode: "blanks", s: 36, c: 9, ms: 8_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "blanks", s: 37, c: 9, ms: 20_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "blanks", s: 12, c: 10, ms: 20_000))
        XCTAssertFalse(DuelChallenge.plausible(mode: "blanks", s: 12, c: 3, ms: 7_999))
        XCTAssertFalse(DuelChallenge.plausible(mode: "blanks", s: 13, c: 3, ms: 20_000))
        // A finished challenge's own totals always satisfy the bounds the rules enforce.
        for mode in DuelChallenge.modes {
            let n = DuelChallenge.roundCount(mode)
            let best = (0..<n).map { i -> ChallengeAnswer in
                mode == "blanks" ? ChallengeAnswer(points: 12, right: 3, ms: 3_000)
                    : ChallengeAnswer(points: DuelChallenge.choicePoints(correct: true, ms: 0, last: i == n - 1), right: 1, ms: 1_000)
            }
            let t = DuelChallenge.totals(mode: mode, answers: best)
            XCTAssertTrue(DuelChallenge.plausible(mode: mode, s: t.s, c: t.c, ms: DuelChallenge.clampedMs(mode: mode, ms: t.ms)), mode)
            XCTAssertTrue(DuelChallenge.plausible(mode: mode, s: 0, c: 0, ms: DuelChallenge.clampedMs(mode: mode, ms: DuelChallenge.limitMs(mode) * n)), mode)
        }
    }

    // MARK: Links and paste

    func test_link_parser_reads_fragment_only_and_rejects_bad_codes() {
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel?d=K7M2QX9HTW4P"), "a query code is never accepted")
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel"))
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel#d=K7M2QX9HTW4O"))
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel#d=K7M2QX9HTW"))
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel#x=K7M2QX9HTW4P"))
        XCTAssertNil(DuelChallenge.parseLink("hello there"))
        XCTAssertNil(DuelChallenge.parseLink(""))
        XCTAssertNil(DuelChallenge.parseLink(String(repeating: "A", count: 700)))
        XCTAssertNil(DuelChallenge.code(inLink: URL(string: "https://holysteps.org/duel?d=K7M2QX9HTW4P")!))
    }

    func test_link_parser_accepts_full_link_scheme_link_and_bare_code() {
        let full = DuelChallenge.parseLink("https://holysteps.org/duel#d=K7M2QX9HTW4P&r=3F9A0C12BD")
        XCTAssertEqual(full?.code, "K7M2QX9HTW4P")
        XCTAssertEqual(full?.ref, "3F9A0C12BD")
        XCTAssertEqual(DuelChallenge.parseLink("holysteps://duel#d=K7M2QX9HTW4P")?.code, "K7M2QX9HTW4P")
        XCTAssertEqual(DuelChallenge.parseLink("K7M2QX9HTW4P")?.code, "K7M2QX9HTW4P")
        XCTAssertEqual(DuelChallenge.parseLink("k7m2-qx9h-tw4p")?.code, "K7M2QX9HTW4P")
        XCTAssertEqual(DuelChallenge.parseLink("  K7M2 QX9H TW4P \n")?.code, "K7M2QX9HTW4P")
        // The whole share sentence pasted in.
        let text = DuelChallenge.shareText(code: "K7M2QX9HTW4P", ref: "3F9A0C12BD", spanish: false)
        XCTAssertEqual(DuelChallenge.parseLink(text)?.code, "K7M2QX9HTW4P")
        XCTAssertEqual(DuelChallenge.parseLink(DuelChallenge.shareText(code: "K7M2QX9HTW4P", ref: nil, spanish: true))?.code, "K7M2QX9HTW4P")
        XCTAssertNil(DuelChallenge.parseLink("https://holysteps.org/duel#d=K7M2QX9HTW4P&r=ab")?.ref, "a bad ref is dropped")
    }

    func test_share_text_carries_the_link_in_en_and_es() {
        let en = DuelChallenge.shareText(code: "K7M2QX9HTW4P", ref: "3F9A0C12BD", spanish: false)
        let es = DuelChallenge.shareText(code: "K7M2QX9HTW4P", ref: "3F9A0C12BD", spanish: true)
        XCTAssertEqual(en, "I challenge you to a Scripture Duel on HolySteps. Same questions for everyone, play whenever you like (open for 7 days): https://holysteps.org/duel#d=K7M2QX9HTW4P&r=3F9A0C12BD")
        XCTAssertEqual(es, "Te reto a un Duelo de las Escrituras en HolySteps. Las mismas preguntas para todos, juega cuando quieras (abierto 7 días): https://holysteps.org/duel#d=K7M2QX9HTW4P&r=3F9A0C12BD")
        XCTAssertEqual(DuelChallenge.shareURL(code: "K7M2QX9HTW4P", ref: nil).absoluteString, "https://holysteps.org/duel#d=K7M2QX9HTW4P")
        XCTAssertEqual(DuelChallenge.shareURL(code: "K7M2QX9HTW4P", ref: "ab").absoluteString, "https://holysteps.org/duel#d=K7M2QX9HTW4P", "a bad ref is left out")
        for t in [en, es] { XCTAssertFalse(t.lowercased().contains("trial")) }
    }

    @MainActor func test_deep_link_duel_fragment_routes_to_duel_challenge() {
        let urls = ["https://holysteps.org/duel#d=K7M2QX9HTW4P", "https://holysteps.org/duel/#d=K7M2QX9HTW4P",
                    "https://www.holysteps.org/duel#d=K7M2QX9HTW4P&r=3F9A0C12BD", "holysteps://duel#d=K7M2QX9HTW4P"]
        for u in urls {
            guard case .duelChallenge(let c)? = DeepLinks.route(URL(string: u)!) else { return XCTFail(u) }
            XCTAssertEqual(c, "K7M2QX9HTW4P")
            XCTAssertTrue(DeepLinks.isOurs(URL(string: u)!))
        }
        // No code, a bad code, or a code in the query: only the app opens (no route).
        for u in ["https://holysteps.org/duel", "https://holysteps.org/duel#d=BAD", "https://holysteps.org/duel?d=K7M2QX9HTW4P"] {
            XCTAssertNil(DeepLinks.route(URL(string: u)!), u)
        }
    }

    @MainActor func test_deep_link_s_duel_still_opens_the_duels_screen() {
        guard case .feature(let t)? = DeepLinks.route(URL(string: "https://holysteps.org/s/duel/abc123")!) else { return XCTFail() }
        XCTAssertEqual(t, "Scripture duels")
        // The other routes are unchanged.
        XCTAssertNil(DeepLinks.route(URL(string: "https://holysteps.org/get?utm_source=share&utm_content=duel")!))
        if case .invite? = DeepLinks.route(URL(string: "https://holysteps.org/join#c=ABCD2345EFGH6789")!) {} else { XCTFail("join") }
    }

    func test_paste_is_never_read_without_a_tap() throws {
        for f in ["Sources/Screens/DuelChallengeView.swift", "Sources/Screens/DuelChallenge.swift"] {
            let s = try source(f)
            XCTAssertFalse(s.contains("UIPasteboard.general.string"), f)
            XCTAssertFalse(s.contains(".general.items"), f)
            XCTAssertFalse(s.contains("hasStrings") || s.contains("detectPatterns"), f)
        }
        // The only way the clipboard is read is the system PasteButton, which the person taps.
        let v = try source("Sources/Screens/DuelChallengeView.swift")
        XCTAssertTrue(v.contains("PasteButton(payloadType: String.self)"))
        XCTAssertEqual(v.components(separatedBy: "PasteButton(").count - 1, 1)
        // No other source in the app reads the clipboard for a challenge, and nothing reads it at launch.
        let app = try source("Sources/Core/HolyStepsApp.swift")
        XCTAssertFalse(app.contains("UIPasteboard"))
    }

    // MARK: Teens (owner decision: no challenges for 13-17 in this version)

    func test_teen_nickname_list_is_fixed_and_20_names() {
        XCTAssertEqual(DuelChallenge.teenNicknames, ["Abigail", "Barnabas", "Caleb", "Deborah", "Elijah", "Esther", "Gideon", "Hannah", "Isaiah", "Jonah",
                                                     "Lydia", "Miriam", "Naomi", "Noah", "Phoebe", "Ruth", "Samuel", "Silas", "Timothy", "Tabitha"])
    }

    func test_teen_cannot_create_or_share() {
        XCTAssertFalse(DuelChallenge.canCreate(teen: true))
        XCTAssertFalse(DuelChallenge.canPlay(teen: true))
        XCTAssertFalse(DuelChallenge.canShare(teen: true))
        XCTAssertTrue(DuelChallenge.canCreate(teen: false) && DuelChallenge.canPlay(teen: false) && DuelChallenge.canShare(teen: false))
        // The entry buttons and the first-launch sheet are off for a teen too.
        let d = UserDefaults(suiteName: "duelchallenge.teen.\(UUID().uuidString)")!
        XCTAssertFalse(DuelChallengeFirstLaunch.shouldShow(teen: true, flagOn: true, installAgeDays: 0, d))
    }

    func test_teen_allows_duel_challenge_route_only() throws {
        // A link reaches the screen so a teen sees the existing Teen Mode message there, and nothing else: the screen draws
        // no challenge for a teen (TeenGuard "DuelsView" = the duel message, "community") and the live duel stays hidden.
        XCTAssertTrue(TeenProfile.allows(.duelChallenge("K7M2QX9HTW4P"), teen: true))
        XCTAssertTrue(TeenProfile.allows(.duelChallenge("K7M2QX9HTW4P"), teen: false))
        XCTAssertTrue(TeenProfile.hides(screen: "DuelsView", teen: true))
        XCTAssertEqual(TeenProfile.hiddenScreens["DuelsView"], "community")
        XCTAssertFalse(TeenProfile.allows(feature: "Scripture duels", teen: true))
        let intents = try source("Sources/Core/HolyIntents.swift")
        XCTAssertTrue(intents.contains("TeenGuard(screen: \"DuelsView\") { DuelChallengeScreen(code: c) }"))
        let view = try source("Sources/Screens/DuelChallengeView.swift")
        XCTAssertTrue(view.contains("TeenNotHereView(reason: \"community\")"))
        XCTAssertTrue(view.contains("!TeenProfile.isTeen"))
    }

    // MARK: Rating, privacy, store

    func test_challenge_result_never_changes_rating() throws {
        for f in ["Sources/Screens/DuelChallenge.swift", "Sources/Screens/DuelChallengeView.swift"] {
            let s = try source(f)
            for forbidden in ["publicProfiles", "duelRating", "duelQueue", "\"settled\"", "lastDuelId", "\"duels/", "DuelModel", "@AppStorage(\"duelRating\")"] {
                XCTAssertFalse(s.contains(forbidden), "\(f) must not touch \(forbidden)")
            }
        }
        let before = UserDefaults.standard.object(forKey: "duelRating")
        _ = DuelChallenge.totals(mode: "quiz", answers: [ChallengeAnswer(points: 10, right: 1, ms: 1000)])
        XCTAssertEqual(UserDefaults.standard.object(forKey: "duelRating") as? Int, before as? Int)
        // The share card never prints a rating for a challenge.
        let share = try source("Sources/Screens/DuelShare.swift")
        XCTAssertTrue(share.contains("if info.challenge == nil { Text(rating)"))
    }

    func test_no_challenge_field_holds_a_uid() throws {
        let s = try source("Sources/Screens/DuelChallengeView.swift")
        // The documents written: exactly the fields the rules allow (hasOnly), and no account, email, device or location field.
        for key in ["\"uid\"", "\"email\"", "\"displayName\"", "\"avatar\"", "\"device", "\"platform\"", "\"appVersion\"", "\"country\"", "\"ip\"", "\"authorUid\": .string(uid"] {
            XCTAssertFalse(s.contains(key), key)
        }
        for key in ["\"v\"", "\"mode\"", "\"pv\"", "\"max\"", "\"players\"", "\"ah\"", "\"box\"", "\"at\"", "\"exp\"", "\"t\"", "\"s\"", "\"ms\"", "\"c\"", "\"hid\""] {
            XCTAssertTrue(s.contains(key), key)
        }
        // The phone's copy holds the code and tokens, never an account id.
        let e = DuelChallengeEntry.make(code: "K7M2QX9HTW4P", host: true)
        let json = String(data: try JSONEncoder().encode(e), encoding: .utf8)!.lowercased()
        for banned in ["uid", "email", "account"] { XCTAssertFalse(json.contains(banned), banned) }
        XCTAssertEqual(e.creatorToken?.count, 43)
        XCTAssertEqual(e.playerToken.count, 43)
        XCTAssertEqual(e.myPid, DuelChallenge.pid(cid: e.cid, playerToken: e.playerToken))
    }

    func test_my_challenges_store_keeps_30_and_drops_expired() {
        let d = UserDefaults(suiteName: "duelchallenge.store.\(UUID().uuidString)")!
        let now: Int64 = 1_800_000_000_000
        for i in 0..<35 {
            var e = DuelChallengeEntry.make(code: DuelChallenge.newCode(), mode: "quiz", max: 20, exp: now + 86_400_000, host: false, status: "open", now: now + Int64(i))
            e.added = now + Int64(i)
            DuelChallengeStore.upsert(e, d, now: now)
        }
        XCTAssertEqual(DuelChallengeStore.load(d).count, 30)
        XCTAssertEqual(DuelChallengeStore.entries(d, now: now).count, 30)
        XCTAssertEqual(DuelChallengeStore.entries(d, now: now).first?.added, now + 34, "newest first")
        // Dropped 3 days after exp, not before.
        XCTAssertEqual(DuelChallengeStore.entries(d, now: now + 86_400_000 + 3 * 86_400_000 - 1).count, 30)
        XCTAssertEqual(DuelChallengeStore.entries(d, now: now + 86_400_000 + 3 * 86_400_000 + 1).count, 0)
        // A challenge that was never read (pending) goes 7 + 3 days after it was added.
        let p = DuelChallengeEntry.make(code: "K7M2QX9HTW4P", now: now)
        XCTAssertEqual(DuelChallengeStore.pruned([p], now: now + 9 * 86_400_000).count, 1)
        XCTAssertEqual(DuelChallengeStore.pruned([p], now: now + 10 * 86_400_000 + 1).count, 0)
        // Forget removes it from this phone only.
        let first = DuelChallengeStore.load(d)[0]
        DuelChallengeStore.forget(first.cid, d)
        XCTAssertNil(DuelChallengeStore.entry(first.cid, d))
    }

    func test_create_limits_five_a_day_and_ten_open() {
        let d = UserDefaults(suiteName: "duelchallenge.limits.\(UUID().uuidString)")!
        let now: Int64 = 1_800_000_000_000
        XCTAssertNil(DuelChallengeStore.limitReached(d, now: now))
        for _ in 0..<5 { DuelChallengeStore.noteCreated(d, now: now) }
        XCTAssertEqual(DuelChallengeStore.limitReached(d, now: now + 1000), .daily)
        XCTAssertNil(DuelChallengeStore.limitReached(d, now: now + 86_400_000 + 1), "a day later")
        let o = UserDefaults(suiteName: "duelchallenge.limits2.\(UUID().uuidString)")!
        for _ in 0..<10 {
            DuelChallengeStore.upsert(DuelChallengeEntry.make(code: DuelChallenge.newCode(), mode: "quiz", max: 20, exp: now + 86_400_000, host: true, status: "open", now: now), o, now: now)
        }
        XCTAssertEqual(DuelChallengeStore.limitReached(o, now: now), .open(10))
    }

    func test_first_launch_sheet_shows_once() {
        let d = UserDefaults(suiteName: "duelchallenge.first.\(UUID().uuidString)")!
        XCTAssertFalse(DuelChallengeFirstLaunch.shouldShow(teen: false, flagOn: false, installAgeDays: 0, d), "owner switch off")
        XCTAssertFalse(DuelChallengeFirstLaunch.shouldShow(teen: false, flagOn: true, installAgeDays: 40, d), "an app in use for weeks gets no new sheet")
        XCTAssertTrue(DuelChallengeFirstLaunch.shouldShow(teen: false, flagOn: true, installAgeDays: 0.1, d))
        XCTAssertFalse(DuelChallengeFirstLaunch.shouldShow(teen: false, flagOn: true, installAgeDays: 0.1, d), "only once")
    }

    func test_owner_switch_reads_the_app_config_flag() {
        let d = UserDefaults(suiteName: "duelchallenge.flag.\(UUID().uuidString)")!
        DuelChallengeFlag.set(fromFlags: ["usage_analytics"], d)
        XCTAssertEqual(d.object(forKey: DuelChallengeFlag.key) as? Bool, false)
        DuelChallengeFlag.set(fromFlags: ["usage_analytics", "duel_challenges"], d)
        XCTAssertEqual(d.object(forKey: DuelChallengeFlag.key) as? Bool, true)
        XCTAssertEqual(DuelChallengeFlag.flag, "duel_challenges")
    }

    func test_names_use_the_content_filter_and_block_impersonation() throws {
        XCTAssertTrue(DuelChallenge.impersonates("HolySteps"))
        XCTAssertTrue(DuelChallenge.impersonates("Holy Steps Team"))
        XCTAssertTrue(DuelChallenge.impersonates("h0lysteps"))
        XCTAssertTrue(DuelChallenge.impersonates("Admin"))
        XCTAssertTrue(DuelChallenge.impersonates("official support"))
        XCTAssertFalse(DuelChallenge.impersonates("Administrative Kofi"))
        XCTAssertFalse(DuelChallenge.impersonates("Maya"))
        XCTAssertEqual(DuelChallenge.cleanName("  " + String(repeating: "a", count: 40)).unicodeScalars.count, 20)
        let s = try source("Sources/Screens/DuelChallengeView.swift")
        XCTAssertTrue(s.contains("ContentFilter.problem(n)"))
        XCTAssertTrue(s.contains("DuelChallenge.impersonates(n)"))
    }

    func test_content_filter_vectors_match_android_and_server() {
        // The same accepted and rejected strings the server's contentFilter.ts and Android's ContentFilter take.
        for ok in ["Maya", "Scunthorpe", "Sam", "Holly Stephens", "María José", "John 3:16", "Dickens", "Class of 2026", "Ruth", "Caleb K."] {
            XCTAssertTrue(ContentFilter.isClean(ok), ok)
        }
        for bad in ["shit", "sh1t", "f.u.c.k", "fuuuck", "www.example.com", "https://x.org/a", "call 555 123 4567", "bitch", "name.com", "a@b.co"] {
            XCTAssertFalse(ContentFilter.isClean(bad), bad)
        }
    }

    // MARK: Copy and words

    func test_spanish_strings_cover_every_new_english_line_and_avoid_banned_words() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_duelchallenge.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for k in ["Challenge someone", "Have a challenge link?", "Create and share", "Invite more", "Share my result",
                  "This challenge has ended. Scores are removed after 7 days.", "You already played this one. Your score: {0}.",
                  "Challenges don't change your rating.", "Did a friend send you a Scripture Duel challenge?"] {
            XCTAssertNotNil(es[k], k)
        }
        XCTAssertEqual(es["Challenge someone"], "Reta a alguien")
        XCTAssertEqual(es["Challenges don't change your rating."], "Los retos no cambian tu puntuación.")
        for (en, sp) in es {
            XCTAssertFalse(en.lowercased().contains("trial") || sp.lowercased().contains("prueba gratuita"), en)
            XCTAssertEqual(en.components(separatedBy: "{").count, sp.components(separatedBy: "{").count, "placeholders: \(en)")
        }
        for f in ["Sources/Screens/DuelChallenge.swift", "Sources/Screens/DuelChallengeView.swift"] {
            let s = try source(f).lowercased()
            XCTAssertFalse(s.contains("trial"), f)
            XCTAssertFalse(s.contains("sparkle"), f)
            XCTAssertFalse(s.contains("repeatforever"), "no looping animation: \(f)")
        }
    }
}
