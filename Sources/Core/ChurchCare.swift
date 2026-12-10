import Foundation

// Church care (Android's data/ChurchCare.kt): the church features that keep a congregation together between Sundays.
// Plain data and pure rules, tested in ChurchCareTests; the screens are in Screens/ChurchCareViews.swift.
//
//  1. Sermon to week     Sunday's sermon as five short moments, Monday to Friday. Leaders see totals only.
//  3. Check on me        A member opts in; if they go quiet for two weeks a leader is nudged to reach out.
//  4. Care buddies       Two members paired for twelve weeks of a weekly call.
//  5. First six months   A new member's three steps: join a group, find a walking partner, start serving.
//  7. Pastor care        A private weekly check-in for leaders, on the phone only.
//
// What a member writes about themselves lives sealed in the church's group (CONTRACT 2.1, kind "church"): the sermon
// days and first steps in state tag("member", uid), the care choice in tag("care", uid), each pairing in
// tag("buddy", id) with t = "buddy". The same tags and fields as Android, so both phones read each other.

/// "yyyy-MM-dd" day arithmetic in whole calendar days.
enum ChurchDays {
    static func plus(_ day: String, _ n: Int) -> String { WeeklyReport.plusDays(day, n) }
    static func between(_ a: String, _ b: String) -> Int { WeeklyReport.daysBetween(a, b) }
    static func isDay(_ s: String) -> Bool { s.count == 10 }
}

// MARK: 1. Sermon to week

/// One of the five moments of a sermon's week. `day` 0 is Monday.
struct SermonMoment: Equatable {
    enum Kind: String { case verse, question, prayer, walk, live }
    let day: Int
    let kind: Kind
    let title: String
    let body: String
    var passage = ""
}

enum SundayToWeek {
    static let days = 5
    private static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"]
    static func dayName(_ day: Int) -> String { dayNames.indices.contains(day) ? dayNames[day] : "" }

    /// The sermon's main points: the outline's lines, without bullets, numbers and empty lines.
    static func points(_ outline: String) -> [String] {
        let bullets = CharacterSet(charactersIn: "-•*·–—")
        return outline.components(separatedBy: .newlines)
            .map { line -> String in
                var t = line.trimmingCharacters(in: .whitespaces)
                while let f = t.unicodeScalars.first, bullets.contains(f) { t.removeFirst() }
                t = t.trimmingCharacters(in: .whitespaces)
                t = t.replacingOccurrences(of: #"^\(?\d{1,2}[.):]\s*"#, with: "", options: .regularExpression)
                return t.trimmingCharacters(in: .whitespaces)
            }
            .filter { $0.count >= 3 }
            .prefix(12).map { $0 }
    }

    /// The passages written for the sermon, split ("John 3:16-21; Romans 8" is two).
    static func passages(_ passages: String) -> [String] {
        passages.split(whereSeparator: { $0 == ";" || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(6).map { $0 }
    }

    /// The five moments, made from what the leader already posted (no extra work for them). Monday the main passage,
    /// Tuesday a question on the first point, Wednesday a prayer on the second, Thursday a walk with the third,
    /// Friday the sermon's big idea to live out over the weekend.
    static func moments(title: String, passages p: String, outline: String) -> [SermonMoment] {
        let ps = passages(p), pts = points(outline)
        let main = ps.first ?? ""
        func point(_ i: Int) -> String { pts.indices.contains(i) ? pts[i] : (pts.last ?? title) }
        return [
            SermonMoment(day: 0, kind: .verse, title: "Read it again",
                         body: main.isEmpty ? "Think back to Sunday: \"\(title)\". What is one line you still remember?"
                                            : "Sunday's sermon came from \(main). Read it slowly, then read it once more.", passage: main),
            SermonMoment(day: 1, kind: .question, title: "One question",
                         body: "\"\(point(0))\"\nWhere does this meet your life this week?", passage: ps.count > 1 ? ps[1] : main),
            SermonMoment(day: 2, kind: .prayer, title: "Pray it",
                         body: "Lord, about \"\(point(1))\": show me where I need You in this, and give me what I need to follow You. Amen."),
            SermonMoment(day: 3, kind: .walk, title: "Walk with it",
                         body: "Take a ten-minute walk and turn this over as you go:\n\"\(point(2))\""),
            SermonMoment(day: 4, kind: .live, title: "Live it this weekend",
                         body: "\"\(title)\". Name one thing you will do differently before Sunday, and tell someone.", passage: ps.last ?? main),
        ]
    }

    /// Which day of the sermon's week `today` is (0 = Monday … 4 = Friday), or -1 before Monday or after Friday.
    static func dayIndex(sermonDate: String, today: String) -> Int {
        guard ChurchDays.isDay(sermonDate), ChurchDays.isDay(today) else { return -1 }
        let d = ChurchDays.between(ChurchDays.plus(sermonDate, 1), today)
        return (0..<days).contains(d) ? d : -1
    }

    /// The days done, as a bit set (bit 0 = Monday).
    static func isDone(_ bits: Int, _ day: Int) -> Bool { (0..<days).contains(day) && (bits >> day) & 1 == 1 }
    static func withDone(_ bits: Int, _ day: Int) -> Int { (0..<days).contains(day) ? bits | (1 << day) : bits }
    static func withoutDone(_ bits: Int, _ day: Int) -> Int { bits & ~(1 << day) }
    static func doneCount(_ bits: Int) -> Int { (0..<days).filter { isDone(bits, $0) }.count }

    /// For leaders: how many members did each day of `sermonId`, as totals (never who).
    static func totals(_ members: [ChurchMemberState], sermonId: String) -> [Int] {
        var out = Array(repeating: 0, count: days)
        for m in members where m.sermonId == sermonId { for d in 0..<days where isDone(m.sermonDays, d) { out[d] += 1 } }
        return out
    }
}

/// One member of a church as this phone sees them: the plain row's join time, the sealed card's name and the sealed
/// member state (sermon days, first steps).
struct ChurchMemberState: Equatable {
    var uid: String
    var name = ""
    var joinedAt: Int64 = 0
    var sermonId = ""
    var sermonDays = 0
    var path = 0
}

// MARK: 3. Check on me if I go quiet

/// A member's own choice to be checked on, sealed in the church's group. `lastActive` is the last day they opened the
/// church in HolySteps (nothing about what they did). `checkedAt` is set by a leader who reached out, so the same
/// person isn't flagged again until they have been quiet again.
struct ChurchCareDoc: Equatable {
    var uid = ""
    var optIn = false
    var name = ""
    var lastActive = ""
    var checkedAt = ""
    var checkedBy = ""

    init(uid: String = "", optIn: Bool = false, name: String = "", lastActive: String = "", checkedAt: String = "", checkedBy: String = "") {
        self.uid = uid; self.optIn = optIn; self.name = name; self.lastActive = lastActive; self.checkedAt = checkedAt; self.checkedBy = checkedBy
    }
    init(_ p: [String: FSValue]) {
        uid = p["uid"]?.string.nilIfEmpty ?? p["from"]?.string ?? ""
        optIn = p["optIn"]?.bool ?? false; name = p["name"]?.string ?? ""; lastActive = p["lastActive"]?.string ?? ""
        checkedAt = p["checkedAt"]?.string ?? ""; checkedBy = p["checkedBy"]?.string ?? ""
    }
    var payload: [String: Any] {
        ["from": uid, "uid": uid, "optIn": optIn, "name": String(name.prefix(160)), "lastActive": lastActive, "checkedAt": checkedAt, "checkedBy": checkedBy]
    }
}

enum ChurchQuiet {
    static let quietDays = 14
    static let ttlDays: Double = 60

    static func daysQuiet(_ c: ChurchCareDoc, today: String) -> Int {
        ChurchDays.isDay(c.lastActive) ? max(0, ChurchDays.between(c.lastActive, today)) : 0
    }

    /// Someone a leader might call: opted in, quiet for two weeks, and nobody has reached out since they went quiet.
    static func mightCall(_ c: ChurchCareDoc, today: String) -> Bool {
        c.optIn && ChurchDays.isDay(c.lastActive) && daysQuiet(c, today: today) >= quietDays && (c.checkedAt.isEmpty || c.checkedAt < c.lastActive)
    }

    static func list(_ care: [ChurchCareDoc], today: String) -> [ChurchCareDoc] {
        care.filter { mightCall($0, today: today) }.sorted { daysQuiet($0, today: today) > daysQuiet($1, today: today) }
    }
}

// MARK: 4. Care buddies

/// Two members a leader paired for a weekly call. `callWeeks`: weeks (0-based, from `startDate`) in which either of
/// them said they talked, as a bit set.
struct CareBuddyDoc: Equatable {
    var id = ""
    var aUid = "", aName = "", bUid = "", bName = ""
    var startDate = ""
    var createdBy = ""
    var callWeeks: Int64 = 0
    var lastCall = ""

    init(id: String = "", aUid: String = "", aName: String = "", bUid: String = "", bName: String = "", startDate: String = "",
         createdBy: String = "", callWeeks: Int64 = 0, lastCall: String = "") {
        self.id = id; self.aUid = aUid; self.aName = aName; self.bUid = bUid; self.bName = bName; self.startDate = startDate
        self.createdBy = createdBy; self.callWeeks = callWeeks; self.lastCall = lastCall
    }
    init(id: String, _ p: [String: FSValue]) {
        self.id = id
        aUid = p["aUid"]?.string ?? ""; aName = p["aName"]?.string ?? ""; bUid = p["bUid"]?.string ?? ""; bName = p["bName"]?.string ?? ""
        startDate = p["startDate"]?.string ?? ""; createdBy = p["createdBy"]?.string ?? ""
        callWeeks = p["callWeeks"]?.int ?? 0; lastCall = p["lastCall"]?.string ?? ""
    }
    var payload: [String: Any] {
        ["t": "buddy", "aUid": aUid, "aName": String(aName.prefix(160)), "bUid": bUid, "bName": String(bName.prefix(160)),
         "startDate": startDate, "createdBy": createdBy, "callWeeks": callWeeks, "lastCall": lastCall]
    }
    func has(_ uid: String) -> Bool { !uid.isEmpty && (uid == aUid || uid == bUid) }
    func otherName(_ uid: String) -> String { uid == aUid ? bName : aName }
}

enum CareBuddies {
    static let weeks = 12
    static let ttlDays: Double = 400

    static func week(_ b: CareBuddyDoc, today: String) -> Int {
        ChurchDays.isDay(b.startDate) ? max(0, ChurchDays.between(b.startDate, today)) / 7 : 0
    }
    static func isOver(_ b: CareBuddyDoc, today: String) -> Bool { week(b, today: today) >= weeks }
    static func talkedThisWeek(_ b: CareBuddyDoc, today: String) -> Bool {
        let w = week(b, today: today); return w < 63 && (b.callWeeks >> Int64(w)) & 1 == 1
    }
    static func markTalked(_ b: CareBuddyDoc, today: String) -> Int64 {
        let w = min(max(week(b, today: today), 0), 62); return b.callWeeks | (Int64(1) << Int64(w))
    }
    static func weeksTalked(_ b: CareBuddyDoc) -> Int { b.callWeeks.nonzeroBitCount }

    /// Members not paired yet (in a pairing that is still running), for the leader's "pair two people" picker.
    static func unpaired(_ members: [ChurchMemberState], _ buddies: [CareBuddyDoc], today: String) -> [ChurchMemberState] {
        let taken = Set(buddies.filter { !isOver($0, today: today) }.flatMap { [$0.aUid, $0.bUid] })
        return members.filter { !taken.contains($0.uid) }
    }
}

// MARK: 5. A new member's first six months

enum NewcomerPath {
    static let windowDays = 183
    static let group = 1      // joined a group (a circle, reading group or the season)
    static let partner = 2    // has a walking partner or a care buddy
    static let serving = 4    // has started serving

    struct Step: Equatable { let bit: Int; let title: String; let hint: String; let byDay: Int }
    static let steps = [
        Step(bit: group, title: "Join a group", hint: "A circle, a reading group, or a walking group in the season.", byDay: 14),
        Step(bit: partner, title: "Find a walking partner", hint: "Someone to walk with, or a care buddy your church pairs you with.", byDay: 30),
        Step(bit: serving, title: "Start serving", hint: "Greeting, kids, music, food: ask a leader where to begin.", byDay: 60),
    ]

    static func isNew(_ m: ChurchMemberState, nowMs: Int64) -> Bool { m.joinedAt > 0 && nowMs - m.joinedAt < Int64(windowDays) * 86_400_000 }
    static func daysIn(_ m: ChurchMemberState, nowMs: Int64) -> Int { max(0, Int((nowMs - m.joinedAt) / 86_400_000)) }

    /// On track: every step that should be done by now is done.
    static func onTrack(_ m: ChurchMemberState, nowMs: Int64) -> Bool {
        let d = daysIn(m, nowMs: nowMs)
        return steps.allSatisfy { d < $0.byDay || m.path & $0.bit != 0 }
    }

    /// For leaders: (new members, how many are on track).
    static func summary(_ members: [ChurchMemberState], nowMs: Int64) -> (new: Int, onTrack: Int) {
        let n = members.filter { isNew($0, nowMs: nowMs) }
        return (n.count, n.filter { onTrack($0, nowMs: nowMs) }.count)
    }
}

// MARK: 7. Pastor care

/// A leader's private weekly check-in. Kept on the phone only; nothing about it is ever sent.
enum PastorCare {
    static let questions = ["How is your soul, not your ministry?", "Did you take a real day off this week?", "Who has been looking after you?"]
    static let answers = ["Doing well", "Getting by", "Running on empty"]
    static let storeKey = "pastorCheckIns"

    /// "yyyy-MM-dd|answer" lines, newest last, at most a year of weeks.
    static func parse(_ raw: String?) -> [(day: String, answer: Int)] {
        (raw ?? "").split(separator: "\n").compactMap { line in
            let p = line.split(separator: "|", omittingEmptySubsequences: false)
            guard p.count == 2, p[0].count == 10, let a = Int(p[1]), answers.indices.contains(a) else { return nil }
            return (String(p[0]), a)
        }
    }
    static func add(_ raw: String?, day: String, answer: Int) -> String {
        (parse(raw).filter { $0.day != day } + [(day, answer)]).suffix(52).map { "\($0.day)|\($0.answer)" }.joined(separator: "\n")
    }
    static func answeredThisWeek(_ entries: [(day: String, answer: Int)], weekStart: String) -> Bool { entries.contains { $0.day >= weekStart } }

    /// Three "running on empty" answers in the last four is worth saying something about.
    static func runningLow(_ entries: [(day: String, answer: Int)]) -> Bool { entries.suffix(4).filter { $0.answer == 2 }.count >= 3 }

    /// Monday of the week `today` is in.
    static func weekStart(_ today: String) -> String {
        guard let d = AppStore.date(fromKey: today) else { return today }
        let back = (Calendar(identifier: .gregorian).component(.weekday, from: d) + 5) % 7
        return ChurchDays.plus(today, -back)
    }

    /// This week's question (the same one all week, turning each week; Android's epochDay / 7).
    static func question(weekStart: String) -> String {
        let weeks = ChurchDays.between("1970-01-01", weekStart) / 7
        return questions[((weeks % questions.count) + questions.count) % questions.count]
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
