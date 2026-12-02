import SwiftUI

/// Android's ComfortWords (data/ComfortWords.kt): a word for the moment, a verse (King James Version, public domain) and
/// one line of comfort chosen for what today is actually like. Wellness mode gets the line without Scripture.
enum ComfortMoment: String {
    case periodPain, period, freshStart, strong, lateLuteal, luteal
    case shortSleep, lowMood, tired, strongDay, steadyDay, sabbath
    case menPeak, menBuild, menRest, menReset, laterLife
    case loss, anxious, perimenopause
}

struct ComfortVerse { let reference, verse, note: String }

struct ComfortWord {
    let moment: ComfortMoment
    let verse: ComfortVerse?
    let line: String
    /// The verse's note in Faith mode, the plain line in Wellness mode.
    func text(faith: Bool) -> String { faith && verse != nil ? verse!.note : line }
}

enum ComfortWords {
    private static let verses: [ComfortMoment: [ComfortVerse]] = [
        .loss: [
            ComfortVerse(reference: "Psalm 34:18", verse: "The LORD is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit.", note: "He is close to you today. You don't have to be strong."),
            ComfortVerse(reference: "Psalm 147:3", verse: "He healeth the broken in heart, and bindeth up their wounds.", note: "Healing takes the time it takes. He is not in a hurry with you."),
            ComfortVerse(reference: "Matthew 5:4", verse: "Blessed are they that mourn: for they shall be comforted.", note: "Your grief is seen, and it matters to Him."),
            ComfortVerse(reference: "Revelation 21:4", verse: "And God shall wipe away all tears from their eyes; and there shall be no more death, neither sorrow, nor crying, neither shall there be any more pain: for the former things are passed away.", note: "Every tear is counted. A day is coming with no more of them."),
        ],
        .anxious: [
            ComfortVerse(reference: "John 14:27", verse: "Peace I leave with you, my peace I give unto you: not as the world giveth, give I unto you. Let not your heart be troubled, neither let it be afraid.", note: "Hormones can stir up worry. His peace is still yours today."),
            ComfortVerse(reference: "Psalm 94:19", verse: "In the multitude of my thoughts within me thy comforts delight my soul.", note: "When your thoughts crowd in, slow your breathing and let Him comfort you."),
            ComfortVerse(reference: "1 Peter 5:7", verse: "Casting all your care upon him; for he careth for you.", note: "Name the worry, hand it over, and take the next small step."),
        ],
        .perimenopause: [
            ComfortVerse(reference: "Isaiah 46:4", verse: "And even to your old age I am he; and even to hoar hairs will I carry you: I have made, and I will bear; even I will carry, and will deliver you.", note: "Your body is changing. The One who carries you is not."),
            ComfortVerse(reference: "2 Corinthians 4:16", verse: "For which cause we faint not; but though our outward man perish, yet the inward man is renewed day by day.", note: "This season takes something from you and gives something too. You are being renewed."),
            ComfortVerse(reference: "Ecclesiastes 3:1", verse: "To every thing there is a season, and a time to every purpose under the heaven:", note: "This is a season, with a purpose of its own."),
        ],
        .periodPain: [
            ComfortVerse(reference: "Psalm 73:26", verse: "My flesh and my heart faileth: but God is the strength of my heart, and my portion for ever.", note: "Pain is real, and you don't have to push through it alone. Rest and warmth are the right plan today."),
            ComfortVerse(reference: "2 Corinthians 12:9", verse: "And he said unto me, My grace is sufficient for thee: for my strength is made perfect in weakness.", note: "On the hard days of your cycle, His strength carries what yours can't."),
            ComfortVerse(reference: "Isaiah 41:10", verse: "Fear thou not; for I am with thee: be not dismayed; for I am thy God: I will strengthen thee; yea, I will help thee; yea, I will uphold thee with the right hand of my righteousness.", note: "Be gentle with your body today. He is holding you up."),
        ],
        .period: [
            ComfortVerse(reference: "Matthew 11:28", verse: "Come unto me, all ye that labour and are heavy laden, and I will give you rest.", note: "Your body is doing hard work this week. Resting is not falling behind."),
            ComfortVerse(reference: "Psalm 46:10", verse: "Be still, and know that I am God.", note: "A slower day can be a holy one."),
        ],
        .freshStart: [
            ComfortVerse(reference: "Lamentations 3:22-23", verse: "It is of the LORD's mercies that we are not consumed, because his compassions fail not. They are new every morning: great is thy faithfulness.", note: "New energy, new mercies. A good week to start something."),
            ComfortVerse(reference: "Isaiah 43:19", verse: "Behold, I will do a new thing; now it shall spring forth; shall ye not know it?", note: "Energy is building. Watch for what He is starting in you."),
        ],
        .strong: [
            ComfortVerse(reference: "Psalm 139:14", verse: "I will praise thee; for I am fearfully and wonderfully made: marvellous are thy works; and that my soul knoweth right well.", note: "Many women feel their strongest this week. Enjoy the body God made."),
            ComfortVerse(reference: "Proverbs 31:25", verse: "Strength and honour are her clothing; and she shall rejoice in time to come.", note: "Strong today, and strong for the days ahead."),
        ],
        .lateLuteal: [
            ComfortVerse(reference: "Philippians 4:6-7", verse: "Be careful for nothing; but in every thing by prayer and supplication with thanksgiving let your requests be made known unto God. And the peace of God, which passeth all understanding, shall keep your hearts and minds through Christ Jesus.", note: "If feelings run high this week, that's your body, not a failing. Bring it to Him."),
            ComfortVerse(reference: "1 Peter 5:7", verse: "Casting all your care upon him; for he careth for you.", note: "Hand Him what feels heavy this week. He cares for you."),
            ComfortVerse(reference: "Psalm 34:18", verse: "The LORD is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit.", note: "On heavy days, He comes close."),
        ],
        .luteal: [
            ComfortVerse(reference: "Galatians 6:9", verse: "And let us not be weary in well doing: for in due season we shall reap, if we faint not.", note: "Steady and faithful is enough this week."),
            ComfortVerse(reference: "Psalm 23:2-3", verse: "He maketh me to lie down in green pastures: he leadeth me beside the still waters. He restoreth my soul: he leadeth me in the paths of righteousness for his name's sake.", note: "Let Him set the pace this week."),
        ],
        .shortSleep: [
            ComfortVerse(reference: "Psalm 3:5", verse: "I laid me down and slept; I awaked; for the LORD sustained me.", note: "A short night. Go gently today, and aim for an earlier evening."),
            ComfortVerse(reference: "Psalm 4:8", verse: "I will both lay me down in peace, and sleep: for thou, LORD, only makest me dwell in safety.", note: "Tonight, lay it all down. He keeps watch so you can rest."),
        ],
        .lowMood: [
            ComfortVerse(reference: "Psalm 42:11", verse: "Why art thou cast down, O my soul? and why art thou disquieted within me? hope thou in God: for I shall yet praise him, who is the health of my countenance, and my God.", note: "Hope is allowed on hard days. This one will pass."),
            ComfortVerse(reference: "Psalm 34:18", verse: "The LORD is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit.", note: "You're not alone in this. A short walk outside may help a little."),
        ],
        .tired: [
            ComfortVerse(reference: "Isaiah 40:31", verse: "But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles; they shall run, and not be weary; and they shall walk, and not faint.", note: "A gentle walk still counts. Strength is renewed along the way."),
            ComfortVerse(reference: "Isaiah 40:29", verse: "He giveth power to the faint; and to them that have no might he increaseth strength.", note: "Tired isn't weak. Go easy, and let Him add the strength."),
        ],
        .strongDay: [
            ComfortVerse(reference: "Philippians 4:13", verse: "I can do all things through Christ which strengtheneth me.", note: "Good energy today. Go for it, and give Him the glory."),
            ComfortVerse(reference: "1 Corinthians 9:24", verse: "Know ye not that they which run in a race run all, but one receiveth the prize? So run, that ye may obtain.", note: "Move with purpose today."),
        ],
        .steadyDay: [
            ComfortVerse(reference: "Psalm 37:23", verse: "The steps of a good man are ordered by the LORD: and he delighteth in his way.", note: "Every step today is seen."),
            ComfortVerse(reference: "Proverbs 16:9", verse: "A man's heart deviseth his way: but the LORD directeth his steps.", note: "Plan your walk, and let Him guide it."),
            ComfortVerse(reference: "1 Timothy 4:8", verse: "For bodily exercise profiteth little: but godliness is profitable unto all things, having promise of the life that now is, and of that which is to come.", note: "Train your body and your soul together today."),
        ],
        .sabbath: [
            ComfortVerse(reference: "Mark 6:31", verse: "And he said unto them, Come ye yourselves apart into a desert place, and rest a while: for there were many coming and going, and they had no leisure so much as to eat.", note: "Your Sabbath: your streaks and step goal are resting too. Walk only if it refreshes you."),
            ComfortVerse(reference: "Exodus 20:8", verse: "Remember the sabbath day, to keep it holy.", note: "A day set apart. Nothing breaks and nothing is behind."),
        ],
        .menPeak: [ComfortVerse(reference: "Joshua 1:9", verse: "Have not I commanded thee? Be strong and of a good courage; be not afraid, neither be thou dismayed: for the LORD thy God is with thee whithersoever thou goest.", note: "A strong day. Lead well and train hard.")],
        .menBuild: [ComfortVerse(reference: "Proverbs 27:17", verse: "Iron sharpeneth iron; so a man sharpeneth the countenance of his friend.", note: "Build today, and bring a brother along.")],
        .menRest: [ComfortVerse(reference: "Psalm 4:8", verse: "I will both lay me down in peace, and sleep: for thou, LORD, only makest me dwell in safety.", note: "Rest is part of strength.")],
        .menReset: [ComfortVerse(reference: "Psalm 51:10", verse: "Create in me a clean heart, O God; and renew a right spirit within me.", note: "A reset day. Clear the slate and start fresh.")],
        .laterLife: [
            ComfortVerse(reference: "Isaiah 46:4", verse: "And even to your old age I am he; and even to hoar hairs will I carry you: I have made, and I will bear; even I will carry, and will deliver you.", note: "He carries you in every season of life."),
            ComfortVerse(reference: "2 Corinthians 4:16", verse: "For which cause we faint not; but though our outward man perish, yet the inward man is renewed day by day.", note: "Renewed day by day. Keep moving, gently and often."),
        ],
    ]

    private static let lines: [ComfortMoment: String] = [
        .loss: "There is no right way to feel today. Rest, and let people help you.",
        .anxious: "Worry often rises with hormone shifts. Slow your breathing, then take one small step.",
        .perimenopause: "Your body is changing, and that takes energy. Be as patient with yourself as you would be with a friend.",
        .periodPain: "Pain is real. Rest, warmth and gentleness are the right plan today.",
        .period: "Your body is doing hard work this week. Slowing down is not falling behind.",
        .freshStart: "Energy is building. A good week to start something new.",
        .strong: "Many people feel their strongest around now. Enjoy what your body can do.",
        .lateLuteal: "If feelings run high this week, that's your body, not a failing. Be kind to yourself.",
        .luteal: "Steady is enough this week.",
        .shortSleep: "A short night. Go gently today, and aim for an earlier evening.",
        .lowMood: "Hard days pass. A short walk outside may help a little.",
        .tired: "Tired isn't weak. A gentle walk still counts.",
        .strongDay: "Good energy today. Go for it.",
        .steadyDay: "Consistent beats intense. Every step counts.",
        .sabbath: "Your rest day: your streaks and step goal are resting too.",
        .menPeak: "A strong day. Train hard and lead well.",
        .menBuild: "Build today, and bring a friend along.",
        .menRest: "Rest is part of strength.",
        .menReset: "A reset day. Clear the slate and start fresh.",
        .laterLife: "Strength and balance at every age. Keep moving, gently and often.",
    ]

    static var epochDay: Int { Int(floor(Date().timeIntervalSince1970 / 86_400)) }

    static func word(_ moment: ComfortMoment, daySeed: Int = ComfortWords.epochDay) -> ComfortWord {
        let list = verses[moment] ?? []
        let verse = list.isEmpty ? nil : list[((daySeed % list.count) + list.count) % list.count]
        return ComfortWord(moment: moment, verse: verse, line: lines[moment] ?? "")
    }

    /// A night under 6 hours on the ring, watch or Apple Health.
    @MainActor private static var shortNight: Bool { (StepsModel.shared.sleepLastNight ?? Int.max) < 6 * 60 }
    @MainActor private static var lowMood: Bool { (CheckInStore.shared.today?.mood ?? 5) <= 2 }

    /// For the Fitness tab: the Sabbath, a short night, or the kind of day the coach planned.
    @MainActor static func forFitness(zone: EnergyZone, sabbath: Bool) -> ComfortMoment {
        if sabbath { return .sabbath }
        if shortNight { return .shortSleep }
        switch zone {
        case .recover, .low: return .tired
        case .high: return .strongDay
        case .steady: return .steadyDay
        }
    }

    /// For the men's health tab.
    @MainActor static func forMen(_ phase: MensPhase) -> ComfortMoment {
        if shortNight { return .shortSleep }
        if lowMood { return .lowMood }
        switch phase {
        case .peak: return .menPeak
        case .build: return .menBuild
        case .rest: return .menRest
        case .reset: return .menReset
        }
    }
}

/// Android's ComfortCard (TogetherCards.kt): "A word for today", the verse, then the note.
struct ComfortCard: View {
    let word: ComfortWord
    var faith = true
    var body: some View {
        GlassCard(glow: HS.goldButton, warm: true) {
            VStack(alignment: .leading, spacing: 0) {
                T(faith ? "💛 A word for today" : "💛 For today").font(.hs(12, .bold)).foregroundStyle(HS.peach)
                if faith, let v = word.verse {
                    D("“\(v.verse)”").font(.hs(14)).foregroundStyle(HS.text).padding(.top, 6)
                    D("\(v.reference) (KJV)").font(.hs(11, .semibold)).foregroundStyle(HS.peach).padding(.top, 2)
                }
                T(word.text(faith: faith)).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
