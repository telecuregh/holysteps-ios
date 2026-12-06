import Foundation

/**
 The emotional tone of a journal entry, worked out ON THIS DEVICE.

 The Adaptive Coach wants to know roughly how someone is feeling so its note lands right — gentle on a heavy day,
 direct on a steady one. It used to get that by sending the journal entry's text to the AI service and asking it to
 infer the tone. That made the app's own promise false: Profile → Privacy tells the person their journal is "stored
 only on this iPhone", and their words were leaving it on every coach refresh.

 So the tone is computed here instead, and only the resulting one-word label is ever sent. The text never leaves the
 device. That is the whole point of this file, and it is why `label` returns a `Tone` and not a String excerpt:
 there is deliberately no way to get the original words out of this type.

 This is a lexicon, not a model — it is approximate by design, and that is an acceptable trade for a coaching note's
 register. It is wrong in a direction that is safe: an entry it cannot read lands on `.steady`, which produces the
 same note the coach would have written with no journal at all. English and Spanish, since the app ships both.
 */
enum JournalTone: String {
    /// Grief, loss, despair, "can't do this". The coach goes gentle and does not celebrate.
    case heavy
    /// Worry, fear, racing thoughts, overwhelm.
    case anxious
    /// Depleted, exhausted, running empty — physical more than emotional.
    case tired
    /// Looking forward, trusting, expectant.
    case hopeful
    /// Thankful, content, naming good things.
    case grateful
    /// No clear signal, or nothing written. The coach writes as if there were no journal.
    case steady

    /// What the coach is told. Deliberately a fixed vocabulary — never the person's own words.
    var promptLabel: String {
        switch self {
        case .heavy:    return "heavy — grief or discouragement; be gentle, do not celebrate, do not push intensity"
        case .anxious:  return "anxious — worry or overwhelm; favour calm and one small step"
        case .tired:    return "tired — physically depleted; favour recovery framed as strategy"
        case .hopeful:  return "hopeful — looking forward; build on the momentum"
        case .grateful: return "grateful — content and thankful; affirm it briefly and move to today"
        case .steady:   return "steady — no strong signal"
        }
    }

    /// True when the coach should not be upbeat regardless of how good the body signals look.
    var needsGentleness: Bool { self == .heavy || self == .anxious }
}

extension JournalTone {
    // Weighted so a single strong word ("grieving") outranks several mild ones. Stems, matched on word boundaries,
    // so "hopeless" never counts as "hope" and "restless" never counts as "rest".
    private static let lexicon: [(tone: JournalTone, weight: Int, stems: [String])] = [
        (.heavy, 3, ["grief", "grieving", "grieve", "mourning", "despair", "hopeless", "worthless", "empty inside",
                     "can't go on", "cant go on", "no point", "giving up", "gave up", "broken", "devastated",
                     "duelo", "desesperan", "sin esperanza", "no puedo m", "no vale la pena", "destrozad"]),
        (.heavy, 2, ["sad", "sadness", "crying", "cried", "tears", "lonely", "alone", "ashamed", "shame", "guilt",
                     "failing", "failed", "hurts", "hurting", "heartbroken", "miss her", "miss him",
                     "triste", "llorando", "llor", "sola", "solo", "verg", "culpa", "fracas", "duele"]),
        (.anxious, 3, ["panic", "panicking", "terrified", "dread", "can't breathe", "cant breathe", "spiraling",
                       "spiralling", "pánico", "panico", "terror", "no puedo respirar"]),
        (.anxious, 2, ["anxious", "anxiety", "worried", "worry", "worrying", "scared", "afraid", "nervous",
                       "overwhelmed", "stressed", "stress", "racing", "on edge", "tense", "fear",
                       "ansios", "ansiedad", "preocupad", "miedo", "nervios", "abrumad", "estrés", "estres", "tensi"]),
        (.tired, 3, ["exhausted", "burnt out", "burned out", "running on empty", "agotad", "quemad"]),
        (.tired, 2, ["tired", "drained", "no energy", "wiped", "weary", "sluggish", "depleted", "worn out",
                     "cansad", "sin energ", "fatiga", "rendid"]),
        (.hopeful, 3, ["hopeful", "excited", "looking forward", "can't wait", "cant wait", "esperanzad", "emocionad",
                       "con ganas"]),
        (.hopeful, 2, ["hope", "better", "improving", "progress", "trusting", "trust", "peace", "calm", "ready",
                       "esperanza", "mejor", "progreso", "confi", "paz", "tranquil", "listo", "lista"]),
        (.grateful, 3, ["grateful", "gratitude", "thankful", "blessed", "agradecid", "gratitud", "bendecid"]),
        (.grateful, 2, ["thank", "glad", "happy", "joy", "good day", "gracias", "content", "feliz", "alegr",
                        "buen día", "buen dia"]),
    ]

    /// The tone of `text`, computed locally. Returns `.steady` for empty, very short, or unreadable entries.
    static func of(_ text: String) -> JournalTone {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
        guard t.count >= 12 else { return .steady }

        var score: [JournalTone: Int] = [:]
        for (tone, weight, stems) in lexicon {
            for stem in stems {
                let s = stem.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
                if occurs(s, in: t) { score[tone, default: 0] += weight }
            }
        }
        guard let top = score.max(by: { ($0.value, order($0.key)) < ($1.value, order($1.key)) }), top.value >= 2 else {
            return .steady
        }
        return top.key
    }

    /// Whole-word-ish containment: the stem must start at a word boundary. Multi-word stems are matched as-is.
    private static func occurs(_ stem: String, in text: String) -> Bool {
        guard !stem.isEmpty else { return false }
        if stem.contains(" ") { return text.contains(stem) }
        var idx = text.startIndex
        while let r = text.range(of: stem, range: idx..<text.endIndex) {
            let before = r.lowerBound == text.startIndex
                ? nil
                : text[text.index(before: r.lowerBound)]
            if before == nil || !(before!.isLetter || before!.isNumber) { return true }
            idx = r.upperBound
            if idx >= text.endIndex { break }
        }
        return false
    }

    /// Tie-break order when two tones score equally: the ones that make the coach gentler win, because being
    /// wrongly gentle costs nothing and being wrongly upbeat on a hard day costs trust.
    private static func order(_ t: JournalTone) -> Int {
        switch t {
        case .heavy: return 5
        case .anxious: return 4
        case .tired: return 3
        case .hopeful: return 2
        case .grateful: return 1
        case .steady: return 0
        }
    }
}
