import SwiftUI

/// Mind Companion (Android's MindCompanionScreen): Grace speaking directly to a man or a woman about what they're going
/// through, as fixed written words with a few coping skills. No AI and nothing typed or sent: the words are bundled in
/// the app, and nothing about which topic was opened is kept. Android has no recordings of these yet and never uses
/// the phone's own voice, so there is no play button here either. Adult-only (Teen Mode hides it, as Android's
/// TeenProfile fails closed on it).
struct CompanionStory: Identifiable, Equatable {
    let id: String
    let symbol: String
    let topicLabel: String
    let tagline: String
    /// Grace speaking directly to the person.
    let bubbles: [String]
    /// What can help, each with its SF Symbol (Android draws an emoji in front of each).
    let copingSkills: [CopingSkill]
}

struct CopingSkill: Equatable { let symbol: String; let text: String }

enum MindCompanion {
    static let menStories: [CompanionStory] = [
        CompanionStory(
            id: "men_depression", symbol: "cloud.rain", topicLabel: "Depression & Low Mood",
            tagline: "That flat, grey fog where you feel nothing — I see you.",
            bubbles: [
                "Hey. I know you might not have many words right now. That fog where even getting out of bed feels impossible — I need you to know that feeling has a name. And it's not weakness.",
                "A lot of men I've talked with describe it the same way: it doesn't feel dramatic. No screaming, no big breakdown. Just quiet. A flat grey nothing where your personality used to be. You might have stopped returning calls, stopped caring about things you used to love. That's what this looks like.",
                "Sometimes it comes after a loss — a job, a relationship, a version of your life you expected to have. And the shame of struggling in silence can get heavier than the thing that started it. Men are trained to push through alone. But pushing through alone is what made it worse for most of the men who've sat with this.",
                "One thing that cracked it open for many of them: telling one person the real thing. Not 'I'm fine.' The actual thing. Something about being heard — not fixed, not lectured, just heard — changed something. If there's one person you trust even a little, that's the first step.",
                "There are small things that help more than they sound. Getting outside every morning, even just ten minutes in sunlight. It matters more than most people know. Writing three pages of whatever's in your head — unfiltered, ugly, doesn't matter. It gets the weight out of your system.",
                "And prayer — not the polished kind, not performance. Just honest conversation: 'God, I don't know what I'm doing. I'm angry. I'm scared. Help.' That's enough. A lot of men found that was more than enough.",
                "You're not broken. You're under pressure and you're exhausted. The men who made it through said the same thing: asking for help was the strongest thing they ever did. That strength is already in you.",
            ],
            copingSkills: [
                CopingSkill(symbol: "sun.max", text: "10 minutes of sunlight every morning"),
                CopingSkill(symbol: "book", text: "Write 3 pages — unfiltered, every day"),
                CopingSkill(symbol: "bubble.left", text: "Tell one person the actual truth"),
                CopingSkill(symbol: "heart", text: "Honest prayer — no performance needed"),
                CopingSkill(symbol: "stethoscope", text: "Talk to your doctor — tell them the truth too"),
            ]),
    ]

    static let womenStories: [CompanionStory] = [
        CompanionStory(
            id: "women_anxiety", symbol: "tornado", topicLabel: "Anxiety & Overthinking",
            tagline: "When your brain won't let you live in the moment — you're not alone.",
            bubbles: [
                "I want to start by saying something important: what you're feeling is real. Anxiety isn't a character flaw. It's not weakness. It's your brain working overtime to keep you safe — just misfiring in the wrong direction.",
                "A lot of women I've talked with describe it the same way: lying awake at 1am replaying conversations from years ago. Being in the room but your brain is somewhere else — spinning on something a coworker said last week, rehearsing arguments that never happened. Living in every moment except the one you're actually in. That exhaustion is real.",
                "It can start small. Checking things twice, then four times. Googling symptoms at 2am and convincing yourself something's wrong. The worry about the worry. It builds in ways you don't always notice — until one day it's running your whole life.",
                "Here's something that helped so many women I've walked with: a 'worry window.' Give yourself fifteen minutes each afternoon where you're allowed to worry on purpose — write it all down, every spiral, then close the notebook. Outside that window, when anxiety hits, tell yourself 'that's for the window.' It sounds too simple. I promise it works.",
                "When it hits your body, try this: cold water on your wrists. Three slow exhales — longer out than in. Then name five things you can see. It brings you back to the room, back to right now. That's the goal — not to stop the thoughts, just to come back to the present moment.",
                "Tell one person the real thing. Not 'I'm fine,' not 'I'm just tired.' Something true. That alone can lift so much weight off your chest. You don't have to carry this in silence.",
                "You don't have to be calm all the time. You just have to know how to come back. And you can. I've seen it happen, over and over again, for women carrying exactly what you're carrying right now.",
            ],
            copingSkills: [
                CopingSkill(symbol: "note.text", text: "Worry window — 15 min to worry on purpose, then close it"),
                CopingSkill(symbol: "drop", text: "Cold water on your wrists when panic hits"),
                CopingSkill(symbol: "eye", text: "5-4-3-2-1 — name 5 things you can see"),
                CopingSkill(symbol: "wind", text: "3 slow exhales — longer out than in"),
                CopingSkill(symbol: "bubble.left", text: "Tell one person the real thing — not 'I'm fine'"),
            ]),
    ]

    /// Men see the men's topics; everyone else the women's (Android's gender "men" / "women").
    static func stories(men: Bool) -> [CompanionStory] { men ? menStories : womenStories }

    static let verse = "\"God is close to the brokenhearted and saves those who are crushed in spirit.\" — Psalm 34:18"

    /// Every line the screen can show, for the Spanish and wording checks.
    static var allLines: [String] {
        var out = ["Grace — Men's Companion", "Grace — Women's Companion", "Someone who understands.",
                   "Grace has been with people through what you're facing. She's here for you now.", "WHAT ARE YOU GOING THROUGH?",
                   "More topics coming soon...", "All topics", "Grace", "WHAT CAN HELP YOU", "You are not alone in this.", verse,
                   "Grace will talk with you", "Mind Companion", "Grace speaks to what you're going through. Written words, not a chat."]
        for s in menStories + womenStories { out += [s.topicLabel, s.tagline] + s.bubbles + s.copingSkills.map(\.text) }
        return out
    }
}

struct MindCompanionView: View {
    let men: Bool
    @State private var selected: CompanionStory?

    var body: some View { TeenGuard(screen: "MindCompanionView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label { T(men ? "Grace — Men's Companion" : "Grace — Women's Companion").font(.hs(13, .semibold)) } icon: { Image(systemName: "bubble.left") }
                            .foregroundStyle(HS.peach)
                        T("Someone who understands.").font(.hs(26, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T("Grace has been with people through what you're facing. She's here for you now.")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 58)

                    if let story = selected { storyBody(story) } else { topics }
                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 20)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }

    @ViewBuilder private var topics: some View {
        T("WHAT ARE YOU GOING THROUGH?").font(.hs(11, .semibold)).tracking(1.2).foregroundStyle(HS.textMuted).padding(.top, 8)
        ForEach(MindCompanion.stories(men: men)) { s in
            Button { selected = s } label: {
                GlassCard {
                    HStack(spacing: 12) {
                        IconBadge(symbol: s.symbol, size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            T(s.topicLabel).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T(s.tagline).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                            T("Grace will talk with you").font(.hs(11, .semibold)).foregroundStyle(HS.gold)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.scaled(12)).foregroundStyle(HS.textSubtle)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        T("More topics coming soon...").font(.hs(12)).foregroundStyle(HS.textMuted)
    }

    @ViewBuilder private func storyBody(_ story: CompanionStory) -> some View {
        Button { selected = nil } label: {
            HStack(spacing: 4) { Image(systemName: "chevron.left").font(.scaled(11)); T("All topics").font(.hs(13, .semibold)) }
                .foregroundStyle(HS.gold).frame(minHeight: 44)
        }
        HStack(spacing: 10) {
            IconBadge(symbol: "bird", size: 40)
            VStack(alignment: .leading, spacing: 4) {
                T("Grace").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T(story.topicLabel).font(.hs(11, .semibold)).foregroundStyle(HS.gold)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(HS.gold.opacity(0.14)))
            }
        }
        D("\"" + tr(story.tagline) + "\"").font(.accent(17)).foregroundStyle(HS.italicStyle).fixedSize(horizontal: false, vertical: true)
        ForEach(story.bubbles, id: \.self) { b in
            T(b).font(.hs(14)).foregroundStyle(HS.text).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HS.cardFill))
        }
        GlassCard(warm: true) {
            VStack(alignment: .leading, spacing: 8) {
                T("WHAT CAN HELP YOU").font(.hs(11, .semibold)).tracking(1.2).foregroundStyle(HS.peach)
                ForEach(story.copingSkills, id: \.text) { c in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: c.symbol).font(.scaled(14)).foregroundStyle(HS.gold).frame(width: 20).accessibilityHidden(true)
                        T(c.text).font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        T("You are not alone in this.").font(.hs(16, .semibold)).foregroundStyle(HS.text).padding(.top, 6)
        T(MindCompanion.verse).font(.accent(15)).foregroundStyle(HS.italicStyle).fixedSize(horizontal: false, vertical: true)
    }
}
