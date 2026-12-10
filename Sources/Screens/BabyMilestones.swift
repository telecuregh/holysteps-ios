import SwiftUI

/// CDC's "Learn the Signs. Act Early." developmental milestones (revised 2022), birth to 2 years: what most babies
/// (75% or more) do by each age. US government work, public domain. Not a screening tool: missing one is a reason to
/// talk with the doctor, not a diagnosis. Ported verbatim from Android's data/CdcMilestones.kt; do not edit by hand.
enum CdcMilestones {
    struct Group { let area: String; let items: [String] }
    struct Age { let months: Int; let label: String; let groups: [Group]; let screening: Bool }

    static let ages: [Age] = [
        Age(months: 2, label: "2 months", groups: [
            Group(area: "Social and emotional", items: ["Calms down when spoken to or picked up", "Looks at your face", "Seems happy to see you when you walk up to her", "Smiles when you talk to or smile at her"]),
            Group(area: "Language and communication", items: ["Makes sounds other than crying", "Reacts to loud sounds"]),
            Group(area: "Learning and thinking", items: ["Watches you as you move", "Looks at a toy for several seconds"]),
            Group(area: "Movement", items: ["Holds head up when on tummy", "Moves both arms and both legs", "Opens hands briefly"]),
        ], screening: false),
        Age(months: 4, label: "4 months", groups: [
            Group(area: "Social and emotional", items: ["Smiles on his own to get your attention", "Chuckles (not yet a full laugh) when you try to make her laugh", "Looks at you, moves, or makes sounds to get or keep your attention"]),
            Group(area: "Language and communication", items: ["Makes sounds like “oooo”, “aahh” (cooing)", "Makes sounds back when you talk to him", "Turns head towards the sound of your voice"]),
            Group(area: "Learning and thinking", items: ["If hungry, opens mouth when she sees breast or bottle", "Looks at his hands with interest"]),
            Group(area: "Movement", items: ["Holds head steady without support when you are holding her", "Holds a toy when you put it in his hand", "Uses her arm to swing at toys", "Brings hands to mouth", "Pushes up onto elbows/forearms when on tummy"]),
        ], screening: false),
        Age(months: 6, label: "6 months", groups: [
            Group(area: "Social and emotional", items: ["Knows familiar people", "Likes to look at himself in a mirror", "Laughs"]),
            Group(area: "Language and communication", items: ["Takes turns making sounds with you", "Blows “raspberries” (sticks tongue out and blows)", "Makes squealing noises"]),
            Group(area: "Learning and thinking", items: ["Puts things in her mouth to explore them", "Reaches to grab a toy he wants", "Closes lips to show she doesn’t want more food"]),
            Group(area: "Movement", items: ["Rolls from tummy to back", "Pushes up with straight arms when on tummy", "Leans on hands to support himself when sitting"]),
        ], screening: false),
        Age(months: 9, label: "9 months", groups: [
            Group(area: "Social and emotional", items: ["Is shy, clingy, or fearful around strangers", "Shows several facial expressions, like happy, sad, angry, and surprised", "Looks when you call her name", "Reacts when you leave (looks, reaches for you, or cries)", "Smiles or laughs when you play peek-a-boo"]),
            Group(area: "Language and communication", items: ["Makes different sounds like “mamamama” and “babababa”", "Lifts arms up to be picked up"]),
            Group(area: "Learning and thinking", items: ["Looks for objects when dropped out of sight (like his spoon or toy)", "Bangs two things together"]),
            Group(area: "Movement", items: ["Gets to a sitting position by herself", "Moves things from one hand to her other hand", "Uses fingers to “rake” food towards himself", "Sits without support"]),
        ], screening: true),
        Age(months: 12, label: "1 year", groups: [
            Group(area: "Social and emotional", items: ["Plays games with you, like pat-a-cake"]),
            Group(area: "Language and communication", items: ["Waves “bye-bye”", "Calls a parent “mama” or “dada” or another special name", "Understands “no” (pauses briefly or stops when you say it)"]),
            Group(area: "Learning and thinking", items: ["Puts something in a container, like a block in a cup", "Looks for things he sees you hide, like a toy under a blanket"]),
            Group(area: "Movement", items: ["Pulls up to stand", "Walks, holding on to furniture", "Drinks from a cup without a lid, as you hold it", "Picks things up between thumb and pointer finger, like small bits of food"]),
        ], screening: false),
        Age(months: 15, label: "15 months", groups: [
            Group(area: "Social and emotional", items: ["Copies other children while playing, like taking toys out of a container when another child does", "Shows you an object she likes", "Claps when excited", "Hugs stuffed doll or other toy", "Shows you affection (hugs, cuddles, or kisses you)"]),
            Group(area: "Language and communication", items: ["Tries to say one or two words besides “mama” or “dada,” like “ba” for ball or “da” for dog", "Looks at a familiar object when you name it", "Follows directions given with both a gesture and words. For example, he gives you a toy when you hold out your hand and say, “Give me the toy.”", "Points to ask for something or to get help"]),
            Group(area: "Learning and thinking", items: ["Tries to use things the right way, like a phone, cup, or book", "Stacks at least two small objects, like blocks"]),
            Group(area: "Movement", items: ["Takes a few steps on his own", "Uses fingers to feed herself some food"]),
        ], screening: false),
        Age(months: 18, label: "18 months", groups: [
            Group(area: "Social and emotional", items: ["Moves away from you, but looks to make sure you are close by", "Points to show you something interesting", "Puts hands out for you to wash them", "Looks at a few pages in a book with you", "Helps you dress him by pushing arm through sleeve or lifting up foot"]),
            Group(area: "Language and communication", items: ["Tries to say three or more words besides “mama” or “dada”", "Follows one-step directions without any gestures, like giving you the toy when you say, “Give it to me.”"]),
            Group(area: "Learning and thinking", items: ["Copies you doing chores, like sweeping with a broom", "Plays with toys in a simple way, like pushing a toy car"]),
            Group(area: "Movement", items: ["Walks without holding on to anyone or anything", "Scribbles", "Drinks from a cup without a lid and may spill sometimes", "Feeds herself with her fingers", "Tries to use a spoon", "Climbs on and off a couch or chair without help"]),
        ], screening: true),
        Age(months: 24, label: "2 years", groups: [
            Group(area: "Social and emotional", items: ["Notices when others are hurt or upset, like pausing or looking sad when someone is crying", "Looks at your face to see how to react in a new situation"]),
            Group(area: "Language and communication", items: ["Points to things in a book when you ask, like “Where is the bear?”", "Says at least two words together, like “More milk.”", "Points to at least two body parts when you ask him to show you", "Uses more gestures than just waving and pointing, like blowing a kiss or nodding yes"]),
            Group(area: "Learning and thinking", items: ["Holds something in one hand while using the other hand; for example, holding a container and taking the lid off", "Tries to use switches, knobs, or buttons on a toy", "Plays with more than one toy at the same time, like putting toy food on a toy plate"]),
            Group(area: "Movement", items: ["Kicks a ball", "Runs", "Walks (not climbs) up a few stairs with or without help", "Eats with a spoon"]),
        ], screening: true),
    ]

    /// The milestone age to show: the next checklist the baby is heading toward (or the last one after 2 years).
    static func age(forDays ageDays: Int) -> Age {
        let months = Double(ageDays) / 30.44
        return ages.first { Double($0.months) + 0.5 >= months } ?? ages.last!
    }

    static func key(_ babyId: String, _ months: Int, _ group: Int, _ item: Int) -> String { "\(babyId):\(months):\(group):\(item)" }
}

struct BabyMilestonesView: View {
    let baby: BabyLog.Baby
    @ObservedObject private var store = BabyStore.shared
    @State private var months: Int

    init(baby: BabyLog.Baby) {
        self.baby = baby
        _months = State(initialValue: CdcMilestones.age(forDays: BabyLog.ageDays(baby.birth)).months)
    }

    private var sel: CdcMilestones.Age { CdcMilestones.ages.first { $0.months == months }! }

    var body: some View { TeenGuard(screen: "BabyMilestonesView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(CdcMilestones.ages, id: \.months) { a in
                            let on = a.months == months
                            Button { months = a.months } label: {
                                T(a.months < 24 ? "\(a.months)m" : "2y").font(.hs(12, .semibold))
                                    .foregroundStyle(on ? HS.text : HS.textSecondary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(on ? Color(hex: 0x38BDF8).opacity(0.25) : HS.overlay(0.05)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 4) {
                            T("What most babies do by \(sel.label)").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T("Most babies (3 in 4) do these by this age. Tick what you've seen.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                    }
                    ForEach(Array(sel.groups.enumerated()), id: \.offset) { gi, g in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 4) {
                                T(g.area).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                ForEach(Array(g.items.enumerated()), id: \.offset) { ii, item in
                                    let key = CdcMilestones.key(baby.id, sel.months, gi, ii)
                                    let on = store.data.milestones.contains(key)
                                    Button { store.toggleMilestone(key) } label: {
                                        HStack(alignment: .top, spacing: 8) {
                                            Image(systemName: on ? "checkmark.square.fill" : "square")
                                                .foregroundStyle(on ? HS.readable(0x38BDF8) : HS.textMuted)
                                            T(item).font(.hs(13)).foregroundStyle(HS.text)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.vertical, 3)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    let total = sel.groups.reduce(0) { $0 + $1.items.count }
                    let done = sel.groups.enumerated().reduce(0) { acc, g in
                        acc + g.element.items.indices.filter { store.data.milestones.contains(CdcMilestones.key(baby.id, sel.months, g.offset, $0)) }.count
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 4) {
                            T("\(done) of \(total) ticked").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                            T("Every child grows at their own pace. If your baby isn't doing some of these by this age, has lost skills they had, or you're worried, don't wait: talk with your baby's doctor. Acting early helps most.")
                                .font(.hs(12)).foregroundStyle(HS.textSecondary)
                            if sel.screening {
                                T("Doctors also do a developmental screening at this age. Ask about it at the checkup.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                            }
                            T("Milestones: CDC's Learn the Signs. Act Early.").font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 2)
                        }
                    }
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationTitle(tr("Milestones"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
