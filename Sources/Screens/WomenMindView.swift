import SwiftUI

// MARK: - Women's Mental Health data

struct WomenMindSession: Identifiable {
    let id: String
    let title: String
    let category: String   // Anxiety | PMS/PMDD | Postpartum | Grief | Self-Worth | Burnout
    let durationSeconds: Int
    let blurb: String
    let script: String

    /// How long Grace's reading actually runs.
    var durationLabel: String { MindStories.minutesLabel(script) }
}

let womenMindSessions: [WomenMindSession] = [
    WomenMindSession(
        id: "women_emotions_valid",
        title: "Your Emotions Are Valid",
        category: "Anxiety",
        durationSeconds: 420,
        blurb: "You were not built to feel less. Here's permission to feel it all.",
        script: """
If anyone has told you that you're too emotional — too sensitive, too much, too intense — this is for you.

Your emotional depth is not a flaw. It is how you were wired. The ability to feel deeply, to pick up on what others miss, to care with your whole self — that is not weakness. That is design.

Take a slow breath.

The world will sometimes ask you to manage yourself down. To be more professional, more composed, more measured. And there is wisdom in knowing when and how to express what you feel. But there is a difference between wisdom and suppression — and so many women have been taught to suppress without anyone calling it what it is.

What are you feeling right now? Not what you should feel, not what would look acceptable — what are you actually feeling?

Name it. Even to yourself.

Whatever it is — frustration, grief, loneliness, overwhelm, joy, longing — it is valid. It does not need to be explained or apologized for. It needs to be acknowledged.

Your inner life is real, and it makes sense. You are not too much. You do not need to simplify yourself to be acceptable. The whole of you is welcome here.

Where you are in your feelings right now is okay. Your feelings are information, not a problem to hide.

Breathe. You are allowed to feel.
"""
    ),
    WomenMindSession(
        id: "women_pms_wave",
        title: "Before Your Period",
        category: "PMS/PMDD",
        durationSeconds: 460,
        blurb: "The luteal phase is real. What to do when the wave hits.",
        script: """
If you're in the week before your period — the days when everything feels heavier, sharper, harder — this session was made for this exact moment.

What you're experiencing is real. The drop in estrogen and progesterone in the late luteal phase changes brain chemistry. The irritability, the sadness, the feeling that everything is wrong and you can't quite name why — that is not in your head. It is in your biology.

Take a slow breath.

This wave has a name. It has a timeline. It has an end.

You have survived every hard week before this one. You will survive this one too.

Right now, what does your body need most? Rest? To move? Warmth? Quiet? One honest conversation? Permission to feel what you feel without explaining it?

Give yourself that — not as a luxury, but as medicine.

If the pain of this week is severe — if it derails your life month after month — that is not something to manage in silence. PMDD is real. Treatment exists. You deserve support beyond just pushing through.

For today: be gentle. Reduce what you can reduce. Say no to what you can say no to. And if someone in your life does not understand what this week is like for you — that is a conversation worth having in a better week, so they can support you in this one.

You are not broken. You are cyclical. And cycles move.

Breathe. This will pass.
"""
    ),
    WomenMindSession(
        id: "women_postpartum_truth",
        title: "After the Baby",
        category: "Postpartum",
        durationSeconds: 540,
        blurb: "Postpartum anxiety and depression are common. You are not a bad mother.",
        script: """
If you have recently had a baby, or if you're in the postpartum season — whether that was months ago or years ago — and something has felt off in a way you haven't been able to name, this is for you.

Postpartum depression and anxiety are not rare. They are not signs of bad motherhood. They are not what you signed up for and also they are real and common and treatable, and nobody talks about them enough.

Breathe slowly.

If you've felt disconnected from your baby — or from yourself. If you've had intrusive thoughts that terrify you. If the joy everyone told you you'd feel hasn't come in the way you expected. If you feel exhausted in a way that sleep doesn't fix. If you've wondered if everyone would be better off without you — please hear me: you are not alone, and what you're experiencing has a name and help available.

You are not a bad mother for struggling. The fact that you care about struggling already tells you who you are.

Postpartum can look like sadness. It can also look like rage, numbness, constant anxiety, fear, or a detachment you can't explain. Any of these things, persisting for more than two weeks, is worth bringing to a doctor.

You are worth getting help for. Not just for your baby. For you.

If you have a partner, a family member, a midwife, an OB — tell them one true thing today. Even just: "I haven't been okay."

That one sentence opens the door.

Breathe. You are doing something hard and important. And you deserve support through it.
"""
    ),
    WomenMindSession(
        id: "women_carrying_everyone",
        title: "Carrying Everyone",
        category: "Burnout",
        durationSeconds: 500,
        blurb: "The invisible labor of holding a family together — and what it costs.",
        script: """
You make sure everyone has what they need. You remember the appointments, the allergies, the forms, the feelings. You carry the emotional weather of the whole household. You are the one who notices when something is wrong before anyone else does.

And nobody sees it. Because it's invisible. Because it's expected.

Take a breath.

The mental and emotional load that falls disproportionately on women in families and relationships is real. It is documented, named, and deeply exhausting in a way that is hard to explain to someone who doesn't carry it.

You are not complaining if you say it's too much. You are telling the truth.

What would it mean to put something down? Not forever. Just today. One thing that someone else could carry, even imperfectly. What if imperfect was enough for today?

You cannot pour from empty. And you have been pouring. When did someone last ask how you were and actually wait for the answer?

You need care too. Not as a reward for doing enough. As a human being who has needs, feelings, and limits — just like everyone you take care of.

What is one thing you can receive today? Not do — receive. Help, rest, a meal, a conversation, an hour to yourself.

Ask for it. Not later. This week.

You have permission to need things.

Breathe.
"""
    ),
    WomenMindSession(
        id: "women_grief_quiet",
        title: "The Quiet Grief",
        category: "Grief",
        durationSeconds: 480,
        blurb: "Pregnancy loss, infertility, the grief that often goes unwitnessed.",
        script: """
If you have lost a pregnancy — an early loss, a later one, a baby who didn't come home — this session is a space to hold what may not have been held enough.

If you have been trying to conceive and the months have turned into years, and hope has started to feel complicated — this is for you.

If there is a loss in your life that others moved past before you were ready, that didn't get the ceremony it deserved, that you still carry in a quiet place — this is for you.

Take a breath.

Grief that is not witnessed does not stop being grief. It just becomes a private weight. And some women carry this for years — across pregnancies, across holidays, across the babies of friends and family — and smile through it because there is no other option available.

You are allowed to mourn what you lost. You are allowed to name the child, the dream, the version of your life that did not come. You are allowed to be sad still, even if no one else remembers.

Grief does not come with a time limit. It does not expire when others think you should be over it.

Is there something — or someone — that you haven't allowed yourself to fully grieve? Something that needed more space than it got?

You can give it space now. You don't need a reason. You don't need an anniversary. You just need to say: this mattered. I miss this. I am still sad.

Say it. Even quietly.

You are not alone in this room.

Breathe.
"""
    ),
    WomenMindSession(
        id: "women_hormonal_anxiety",
        title: "Hormonal Anxiety Is Real",
        category: "Anxiety",
        durationSeconds: 440,
        blurb: "Estrogen, progesterone, cortisol — anxiety has a biology. Here's what to do.",
        script: """
If your anxiety spikes at specific times — before your period, around ovulation, postpartum, or during perimenopause — you are not imagining it.

Hormones directly affect the brain's anxiety and stress response systems. Estrogen modulates serotonin. Progesterone affects GABA — the calming neurotransmitter. Cortisol rises when hormones shift. The anxiety that arrives like a wave at predictable times in your cycle is not emotional instability. It is biology.

Take a slow breath.

Understanding this matters because when you know the pattern, you can prepare. You can track it. You can adjust what you do in that window — reduce caffeine, increase sleep, move your body differently, ask for more support, cancel what you can cancel.

You are not fragile. You are variable — which is completely different. All humans are variable. Women's variability has been pathologized for centuries. That does not make it a flaw.

Right now, in this moment: your nervous system is activated. That is what anxiety is. Your body thinks there is a threat.

There is no threat right now. You are safe.

Five slow breaths, counting each one. In through the nose. Out through the mouth.

One. You are safe.
Two. This is temporary.
Three. Your body is trying to protect you.
Four. You can help it settle.
Five. You are okay.

If this pattern is severe and recurring, a doctor who understands hormonal health can help. This is a physical thing — not a character thing.

Breathe. You are okay.
"""
    ),
    WomenMindSession(
        id: "women_body_peace",
        title: "The Body You Live In",
        category: "Self-Worth",
        durationSeconds: 460,
        blurb: "Your body has carried you through everything. What if you let it be enough?",
        script: """
If you have ever looked in the mirror and catalogued what was wrong — if the relationship between you and your body has been characterized more by criticism than by gratitude — this is for you.

Take a breath.

Your body has carried you here. Through every hard year. Through every loss and every joy. Through illness and recovery. Through growing up, through change, through things you didn't choose. It showed up — imperfectly, and completely.

The world has opinions about women's bodies. It has been having them for a very long time. And somewhere along the way, many of us internalized those opinions as our own. The number on a scale became a verdict. The size of clothing became a statement about worth.

It is not.

Your body is not a project to finish before you're allowed to live. The body you are in — with its stretch marks and its softness and its scars and its wrinkles and its strength — is worthy of care right now. There is no asterisk.

What would it mean to be at peace with the body you have today? Not to have fixed it first. Not to reach a goal and then allow peace. Peace today, in this body, as it is.

That is not resignation. That is kindness.

What is one thing your body did today that you could thank it for? Even something small. That it breathed. That it moved. That it held you together.

Say thank you. And mean it.

Breathe. You are not a project to be finished. You are a person.
"""
    ),
    WomenMindSession(
        id: "women_worth_knowing",
        title: "Worth More Than You Know",
        category: "Self-Worth",
        durationSeconds: 420,
        blurb: "When you've forgotten who you are outside of what you do for others.",
        script: """
If you've spent so long being what everyone else needs that you've lost track of who you are on your own — this is for you.

When did you last do something purely for yourself? Not to be a better mother, partner, or employee — just for you? When did you last have a full thought that wasn't about someone else?

Take a breath.

There is a version of selflessness that is beautiful. And then there is a version that becomes self-erasure — where you give so completely that you disappear inside the giving.

You are not meant to disappear.

You have a name. Needs. Preferences. Things that bring you alive. Things that only you notice. A sense of humor, a dream, a fear, a past, a future. These things are not extras to get to when everyone else is taken care of. They are you. And you matter.

You are not a better person the more invisible you are. You are not more worthy the more you suppress yourself.

Who were you before you became what everyone needed you to be? What did you love? What did you want? What made you laugh?

Those things did not go away. They waited.

You are worth knowing. Not as someone's mother, someone's partner, someone's employee — as yourself. A whole and interesting person with an interior life that matters.

What is one thing that is true about you that has nothing to do with what you do for others?

Say it. And remember it.

Breathe. You are still there.
"""
    ),
    WomenMindSession(
        id: "women_burnout_rest",
        title: "When Rest Doesn't Reach You",
        category: "Burnout",
        durationSeconds: 145,
        blurb: "For the tired that a weekend off just can't touch.",
        script: """
If you're tired in a way that sleep doesn't fix, this is for you. Maybe you took a day off and came back just as empty. Maybe you used to care about your work, your home and the people counting on you, and lately you mostly feel numb, or short-fused, or like you're watching yourself go through the motions.

That's not laziness. It's what happens when you've been giving more than you get back for a long time, with no real break. Your body is telling you the truth.

So let's give it a real break, right now. Let your shoulders drop. Unclench your jaw. Let your hands go loose. Breathe with me for a few slow rounds.

[BREATHE CALM 3]

Here's the thing about rest when you're burned out. Sometimes it doesn't reach you because part of you never clocks out. You're on the couch, but your mind is still answering emails and planning dinner. Real rest needs a door that closes, even for a few minutes.

So today, do two small things. Pick one task that doesn't truly have to be yours, or doesn't have to happen this week, and let it go. Hand it off, push it back, or let it be good enough. Then give yourself ten minutes that belong to no one. No phone, no chores. Sit outside, take a slow shower, look out the window. You don't have to earn it.

If this exhaustion has hung on for weeks, or it's sliding toward hopeless, talk to your doctor or a counselor. You deserve real help.

You're not failing. You're depleted. And depleted can be refilled, a little at a time.
"""
    ),
    WomenMindSession(
        id: "women_grief_waves",
        title: "When Grief Catches You Off Guard",
        category: "Grief",
        durationSeconds: 120,
        blurb: "A song, a smell, a date. When the wave comes out of nowhere.",
        script: """
Maybe it happened in the grocery store. A song came on, or you saw her favorite cereal, or someone laughed the way he used to laugh. And all of a sudden you were crying in the aisle, wondering where that came from when you'd been doing okay.

If grief just caught you off guard, take a breath. You're not going backward. This is how grief moves. It doesn't keep a schedule. It comes in waves, and some of them arrive with no warning at all. A wave like this doesn't erase the healing you've done. It's love, showing up with nowhere to go.

So let it be here for a moment. You don't have to push it down or explain it to anyone. Put one hand on your chest. Feel it rise and fall. Breathe in slowly, and let the breath out like a long sigh.

[PAUSE 6 SECONDS]

Now gently notice where you are. Feel your feet on the floor. Name three things you can see. You're here, in this moment, and you're safe enough to feel this.

When you're ready, here's one thing for today. Give that love somewhere to go. Say their name out loud. Write them a few lines. Text someone who knew them and say, I was thinking about her today. Grief gets a little lighter when it's shared.

And if the waves are so strong, for so long, that you can't eat, sleep or get through your days, please talk to a doctor or a grief counselor. You don't have to carry this alone.

The wave will pass. The love stays.
"""
    ),
    WomenMindSession(
        id: "women_pmdd_snap",
        title: "After You Snap",
        category: "PMS/PMDD",
        durationSeconds: 150,
        blurb: "For the moment the hard week boils over, and what to do next.",
        script: """
If you just snapped at someone you love, or you're shaking with a feeling that seems way too big for what just happened, and you know your period is coming, this is for you.

First, take a breath. You're not a monster, and you're not broken. In the days before a period, some women's brains react strongly to normal hormone shifts. Irritability can rise fast. The fuse gets short. Things that would roll off you in another week suddenly feel unbearable. That's real, and it has a pattern.

Right now, let's bring your body down a notch. Let your hands open. Drop your shoulders. Breathe with me.

[BREATHE CALM 3]

Now, let the shame step aside for a second. Shame says, you're terrible. The truth is more useful. You're having a hard week, and you reacted. Both things can be true: your feelings make sense, and the person on the other end may still need a repair.

So here's one thing for today. When you're a little calmer, go back and say something simple. I'm sorry I snapped. It's my hard week, and it wasn't about you. That's not groveling. It's love. Then give yourself the same kindness. Cancel one thing if you can. Eat something real. Go to bed early.

If this happens every month and it's wrecking your relationships or your work, write down how you feel each day for two cycles and take that to your doctor. PMDD is real, and it's treatable. And if your hard week ever brings thoughts of not wanting to be here, reach out to a crisis line where you live, right away.

This week will end. You're still you.
"""
    ),
    WomenMindSession(
        id: "women_night_feed",
        title: "Awake at the Night Feed",
        category: "Postpartum",
        durationSeconds: 120,
        blurb: "For the quiet hours when it's just you, the baby and your thoughts.",
        script: """
If you're up in the middle of the night with your baby, maybe feeding, maybe rocking, maybe just sitting in the dark waiting for the crying to stop, this is for you. You don't have to do anything right now except keep doing what you're doing.

The night feeds can be the loneliest part of new motherhood. The house is quiet. Everyone else seems to be asleep. And your thoughts get loud. Am I doing this right? Why don't I feel the way I thought I would? If your mind is spinning like that, you're not the only one. Right now, all over the world, other new moms are awake in the dark, asking the same questions.

Let your shoulders soften. Breathe in slowly, and breathe out even slower. Feel your body held by the chair or the bed beneath you.

[PAUSE 5 SECONDS]

You don't have to love every minute. Tired and loving can live in the same heart. So can grateful and overwhelmed.

Here's one thing for today, when the sun comes up. Ask your partner, a friend or a family member to take a feeding or watch the baby for a few hours, so you can sleep without listening for every sound. Sleep isn't a luxury right now. It's part of how you heal.

And if the heaviness lasts more than two weeks, or you're having scary thoughts, or you just don't feel like yourself, call your doctor or midwife. If you ever feel like you might harm yourself or your baby, call your local emergency number right away.

You're not alone in the dark. Morning is coming.
"""
    ),
    WomenMindSession(
        id: "women_gray_days",
        title: "When Everything Feels Gray",
        category: "Depression",
        durationSeconds: 120,
        blurb: "For the flat, numb days when nothing seems to matter.",
        script: """
If the color has drained out of things lately, this is for you. Maybe it's not sadness, exactly. It's more like flat. Food doesn't taste like much. The shows you used to love don't hold you. People talk and you nod along, but it's like you're behind glass.

Let's be clear about one thing. Numbness isn't you being cold or ungrateful. It's one of the most common ways depression shows up. When your mind has carried too much for too long, it can turn the volume down on everything, the good along with the bad.

So right now, I'm not going to ask you to feel joy. Just notice. Feel the air on your skin. Notice what you can hear, near and far. Let your breath come and go on its own.

[PAUSE 5 SECONDS]

That noticing counts. It's a small way of coming back into your body.

Here's one thing for today. Do one small thing that used to bring you even a flicker of good, and do it without needing to enjoy it. Step outside for five minutes. Put on one song you used to love. Text one person a simple hello. Don't grade how it feels. You're just giving the color a chance to come back.

If this gray has lasted more than two weeks, please tell your doctor or a counselor. Depression is common, and it's treatable. And if you ever have thoughts of not wanting to be here, reach out to a crisis line where you live, or call your local emergency number.

You're still in there. Gray isn't forever.
"""
    ),
    WomenMindSession(
        id: "women_heavy_morning",
        title: "When Mornings Feel Impossible",
        category: "Depression",
        durationSeconds: 135,
        blurb: "When getting out of bed feels like climbing a mountain.",
        script: """
If you're lying in bed right now, and getting up feels like more than you can manage, this is for you. Maybe you've been staring at the ceiling, running through everything the day needs from you. Or maybe you just feel heavy, like your body is full of wet sand.

For a lot of people with depression, mornings are the hardest part of the day. The weight is real. It isn't a lack of willpower, and you don't have to beat yourself up for it. Beating yourself up just adds more weight.

So let's not tackle the whole day. Let's just take the next tiny step. Breathe with me, slow and easy.

[BREATHE CALM 2]

Now wiggle your fingers and your toes. Stretch your arms over your head if you can. Turn toward the light in the room.

Here's the plan for today, and it's a small one. Sit up. Put your feet on the floor. Drink a glass of water. That counts. If you can, open a curtain and let some daylight in. Then pick just one more thing, like a shower or a slice of toast. Small steps aren't a sign that you're failing. They're how people climb out.

If mornings like this have been going on for more than two weeks, please tell your doctor or a counselor. You deserve care, not just grit. And if you ever have thoughts of not wanting to be here, reach out to a crisis line where you live, or call your local emergency number.

Feet on the floor. That's your first win today, and it's a real one.
"""
    ),
    WomenMindSession(
        id: "women_divorce_future",
        title: "The Future You Pictured",
        category: "Divorce",
        durationSeconds: 125,
        blurb: "Grieving the life you planned, not just the marriage.",
        script: """
If your marriage has ended, or it's ending right now, this is for you. Here's something people don't always say. You're not only losing a partner. You're losing a whole future you had pictured. The holidays you thought you'd have. The way you'd grow old. That's a real loss, and it deserves to be grieved.

Maybe you chose to leave, and you still feel this. Maybe it wasn't your choice at all. Either way, you're allowed to mourn, even if part of you is also relieved, or angry, or numb. Mixed feelings don't mean you're doing it wrong.

Take a slow breath with me. Let it fill your chest, and let it go.

[PAUSE 4 SECONDS]

Now picture that old future for a moment. Not to hurt yourself. Just to see it clearly. And then, quietly, tell it goodbye. You might say it in your head: I wanted that, and it's not coming, and I'm allowed to be sad.

[PAUSE 4 SECONDS]

Here's what's also true. An empty space is painful, but it's also open. You don't need a new plan today. You just need one small piece of a new life that's yours.

So for today, do one thing the old version of your life didn't have room for. Rearrange a room. Cook the meal only you like. Sign up for the class you kept putting off. Call the friend who drifted away. It doesn't have to be big. It just has to be yours.

And if the grief feels too heavy to carry, a counselor who works with divorce can help you sort through it.

The future you pictured is gone. Your future isn't.
"""
    ),
    WomenMindSession(
        id: "women_divorce_reply",
        title: "Before You Hit Send",
        category: "Divorce",
        durationSeconds: 150,
        blurb: "When a message from your ex sets you on fire.",
        script: """
If a message from your ex just landed, and your heart is pounding, and your thumbs are already itching to type something back, this is for you. Before you answer, give yourself two minutes.

Whatever you're feeling makes sense. Maybe it's anger. Maybe hurt, or that old familiar feeling of being misunderstood. After a split, one text can pull you right back into every fight you ever had. Your body reacts before your mind can catch up. That's normal.

But a reply written in the first rush of feeling usually isn't the one you'd choose later. So let's slow your body down first. Put the phone face down. Breathe with me.

[BREATHE CALM 4]

Now ask yourself a few quiet questions. What actually needs an answer here? Is there a fact, a time, or a decision about the kids? And does it need an answer right now, or can it wait until tomorrow?

Here's one thing to do today. If you do need to respond, keep it brief, kind, informative and firm. Answer the practical part, skip the bait, and leave out the history. You don't have to defend yourself in every message. You don't have to win. Read it once more before you send it, and ask, would I be okay with a judge, or my kids someday, reading this?

And if most of your conversations with your ex leave you feeling scared or controlled, that's worth telling a counselor or someone you trust. You deserve to feel safe.

Your peace is worth more than the last word.
"""
    ),
    WomenMindSession(
        id: "women_lonely_evening",
        title: "The Long Quiet Evening",
        category: "Loneliness",
        durationSeconds: 145,
        blurb: "For when the day ends and there's no one to tell about it.",
        script: """
If it's evening, and the house is quiet, and you've got no one to tell about your day, this is for you. Maybe something happened today, something funny or frustrating, and you reached for your phone and realized there wasn't really anyone to send it to. Maybe the TV's on just for the sound of voices.

Loneliness at the end of the day can feel especially sharp. And it can whisper some unkind things. Nobody would notice if you disappeared for a week. Everyone else has their people. Let's be honest about what that voice is. Loneliness is a signal, like hunger or thirst. It tells you that you need connection. It doesn't tell you that you're unlovable.

So let's take care of you for a moment. Get comfortable. Wrap yourself in a blanket if there's one nearby. Breathe with me, slowly.

[BREATHE CALM 3]

Now think of one person. Not a whole circle, just one. A cousin, an old coworker, a neighbor, the friend you lost touch with. Someone who'd probably be glad to hear from you.

Here's your one thing for tonight. Send them a short message. You don't have to explain the gap or make it a big deal. Something like, hey, I was thinking about you, how are you? And then put the phone down and let it be. If they answer, wonderful. If not tonight, you still did something brave.

If the loneliness has started to feel like a heavy, lasting low, talk to your doctor or a counselor. It's okay to need more support.

You're not too much, and you're not forgotten. You're just ready for more connection.
"""
    ),
    WomenMindSession(
        id: "women_new_town",
        title: "New Place, No People Yet",
        category: "Loneliness",
        durationSeconds: 120,
        blurb: "When you've moved and haven't found your people.",
        script: """
If you've moved recently, for a job, a partner, or a fresh start, and you don't have your people yet, this is for you. Maybe you know where the grocery store is now, but there's nobody you could call if your car broke down. Maybe weekends stretch out long and quiet, and photos of friends back home bring a pang every time.

That ache is normal. Friendships take time to grow, and starting over as an adult is hard. It's not a sign that something's wrong with you. It's a sign that you left something that mattered, and you're ready to build again.

Let's pause here. Put a hand on your heart, or on your stomach. Breathe in slowly, and let it out.

[PAUSE 5 SECONDS]

Here's something that helps. Instead of trying to find friends all at once, try finding a place you'll keep showing up. The same coffee shop on Saturday mornings. A weekly class. A volunteer shift. A walking group. When you keep seeing the same faces, small talk slowly turns into real talk. Most friendships grow out of repetition, not one perfect conversation.

So for today, pick one place, and put it on your calendar for this week and next. Then go, even if you feel awkward. Say hi to one person. Learn one name. That's enough.

And keep the old friendships going, too. A quick call home can carry you while the new ones grow.

If you've been feeling low for weeks, it's worth finding a doctor or counselor in your new area. That's part of settling in, too.

You're not behind. You're planting. Give it a few seasons.
"""
    )
]

// MARK: - Screen

struct WomenMindView: View {
    @ObservedObject private var account = AccountStore.shared
    /// The session Grace is reading now (played through the sermon player, like the stories).
    @State private var listen: Sermon?
    @State private var played: Set<String> = {
        Set(UserDefaults.standard.stringArray(forKey: "womenMindPlayed") ?? [])
    }()
    @State private var selectedCat = "All"
    @State private var mindTab = 0
    @State private var showPaywall = false
    @State private var sourcesFor: Sermon?
    @EnvironmentObject private var store: AppStore

    /// First two sessions of the master list are always free.
    private func isLocked(_ s: WomenMindSession) -> Bool {
        guard let i = womenMindSessions.firstIndex(where: { $0.id == s.id }) else { return false }
        return i >= 2 && !account.canUse(.womenMindAudio)
    }

    private let cats = ["All", "Anxiety", "PMS/PMDD", "Postpartum", "Grief", "Self-Worth", "Burnout"]
    private var filtered: [WomenMindSession] {
        selectedCat == "All" ? womenMindSessions : womenMindSessions.filter { $0.category == selectedCat }
    }
    private let catColors: [String: Color] = [
        "Anxiety":    Color(hex: 0x0EA5E9),
        "PMS/PMDD":   Color(hex: 0xA78BFA),
        "Postpartum": Color(hex: 0xF472B6),
        "Grief":      Color(hex: 0x64748B),
        "Self-Worth": Color(hex: 0xF59E0B),
        "Burnout":    Color(hex: 0xF43F5E),
        "Depression": Color(hex: 0x6366F1),
        "Divorce":    Color(hex: 0x94A3B8),
        "Loneliness": Color(hex: 0x14B8A6),
    ]
    private let catEmoji: [String: String] = [
        "Anxiety":    "🌊",
        "PMS/PMDD":   "🌙",
        "Postpartum": "🤱",
        "Grief":      "🕊️",
        "Self-Worth": "✨",
        "Burnout":    "🔥",
    ]

    var body: some View {
        ZStack {
            HSBackground().appScreen("mental_health")
            listBody
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .fullScreenCover(item: $listen) { s in SermonPlayerView(sermon: s) }
        .sheet(isPresented: $showPaywall) { PlansView(feature: .womenMindAudio) }
    }

    private func play(_ s: WomenMindSession) {
        if !played.contains(s.id) { EngagementStore.shared.recordAudioPlay() }
        played.insert(s.id)
        UserDefaults.standard.set(Array(played), forKey: "womenMindPlayed")
        listen = MindStories.session(id: s.id, title: s.title, subtitle: s.blurb, script: s.script, hub: "women")
    }

    // Sessions and talks, as one list. Bible stories live in Faith > Bible ("Bible stories for hard days").
    private enum Item: Identifiable {
        case session(WomenMindSession), talk(Sermon)
        var id: String { switch self { case .session(let s): s.id; case .talk(let t): t.id } }
        var category: String { switch self { case .session(let s): s.category; case .talk(let t): MindTalks.category(t) } }
        var title: String { switch self { case .session(let s): s.title; case .talk(let t): t.title } }
    }
    private var items: [Item] { womenMindSessions.map { .session($0) } + MindTalks.list("women").map { .talk($0) } }
    private var topics: [String] {
        var seen = Set<String>(); return ["All"] + items.map(\.category).filter { seen.insert($0).inserted }
    }
    private var recent: [String] { UserDefaults.standard.stringArray(forKey: "womenMindRecent") ?? [] }
    private func heard(_ id: String) {
        let list = Array((recent.filter { $0 != id } + [id]).suffix(20))
        UserDefaults.standard.set(list, forKey: "womenMindRecent")
    }

    /// One pick for right now, learned from her: new-parent season, the days before her period, or the topic
    /// she keeps coming back to. Skips what she heard recently. (Android: mindPickFor.)
    private var pick: (Item, String)? {
        let all = items.filter { i in
            switch i { case .session(let s): !isLocked(s); case .talk(let t): !MindTalks.locked(t) }
        }
        guard !all.isEmpty else { return nil }
        let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var counts: [String: Int] = [:]
        recent.compactMap { byId[$0]?.category }.forEach { counts[$0, default: 0] += 1 }
        let usual = counts.max { $0.value < $1.value }.flatMap { $0.value >= 2 ? $0.key : nil }
        let (cat, why): (String?, String) = {
            if !Postpartum.checks.isEmpty { return ("Postpartum", "For the new-parent season") }
            if Rhythm(store: store).phase == .luteal { return ("PMS/PMDD", "For the days before your period") }
            if let u = usual { return (u, "Because you often listen to \(u)") }
            return (nil, "A good place to start")
        }()
        let skip = Set(recent.suffix(5))
        let fresh = all.filter { !skip.contains($0.id) }
        let m = fresh.first { $0.category == cat } ?? all.first { $0.category == cat } ?? fresh.first ?? all[0]
        return (m, m.category == cat ? why : "A good place to start")
    }

    private func start(_ item: Item) {
        switch item {
        case .session(let s):
            guard !isLocked(s) else { showPaywall = true; return }
            heard(item.id); play(s)
        case .talk(let t):
            guard !MindTalks.locked(t) else { showPaywall = true; return }
            heard(item.id); listen = t
        }
    }

    private var listBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    T("💜 Women's Mental Health").font(.hs(24, .bold)).foregroundStyle(HS.text)
                    T("Spoken guidance for anxiety, PMS/PMDD, postpartum, grief, burnout and self-worth. Read by Grace. Private, on your phone.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 58).padding(.bottom, 12)

                SubTabs(tabs: ["Listen", "Check-ins"], selected: $mindTab).padding(.bottom, 10)

                if mindTab == 0 { listenTab } else { checkInsTab }

                T("Not medical advice. If you're in crisis or in danger, call your local emergency number, or reach out to a crisis line where you live.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 100)
            }
        }
        .sheet(item: $sourcesFor) { s in MindTalkSourcesSheet(talk: s) }
    }

    @ViewBuilder private var listenTab: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(topics, id: \.self) { cat in
                    Button(cat) { selectedCat = cat }
                        .font(.hs(13, .medium))
                        .foregroundStyle(selectedCat == cat ? .white : HS.textMuted)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(selectedCat == cat ? (catColors[cat] ?? Color(hex: 0xF472B6)) : HS.cardFill))
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 12)

        if selectedCat == "All", let p = pick {
            let m = p.0, why = p.1
            Button { start(m) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    T("FOR YOU NOW").font(.hs(11, .bold)).foregroundStyle(HS.ink(0xF472B6))
                    T(m.title).font(.hs(18, .bold)).foregroundStyle(HS.text)
                    T(why).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0xF472B6).opacity(0.16)))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: 0xF472B6).opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20).padding(.bottom, 12)
        }

        T("Sessions and talks, read by Grace. Practical, with no faith content; talks list their sources.")
            .font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20).padding(.bottom, 10)

        VStack(spacing: 10) {
            ForEach(items.filter { selectedCat == "All" || $0.category == selectedCat }) { item in
                switch item {
                case .session(let session):
                    WomenMindCard(
                        session: session,
                        isPlayed: played.contains(session.id),
                        catColor: catColors[session.category] ?? Color(hex: 0xF472B6),
                        catEmoji: catEmoji[session.category] ?? "💜",
                        isFeatured: false,
                        isLocked: isLocked(session),
                        onTap: { start(item) }
                    )
                    // No .lockedLook here: that disables hit-testing on the whole card, which would silently
                    // swallow the tap instead of letting start() show the paywall — the card already shows its
                    // own lock icon/"Cycle plan" tag when isLocked.
                case .talk(let t): talkRow(t, item)
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }

    private func talkRow(_ s: Sermon, _ item: Item) -> some View {
        let locked = MindTalks.locked(s)
        let tint = catColors[MindTalks.category(s)] ?? Color(hex: 0xF472B6)
        return VStack(alignment: .leading, spacing: 8) {
            Button { start(item) } label: {
                HStack(spacing: 14) {
                    T("🎙️").font(.system(size: 24)).frame(width: 48, height: 48).background(Circle().fill(tint.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 4) {
                        T(s.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T(s.subtitle).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2)
                        HStack(spacing: 8) {
                            D(tr(MindStories.minutesLabel(s.script))).font(.hs(11)).foregroundStyle(HS.textMuted)
                            T(MindTalks.category(s)).font(.hs(11, .medium)).foregroundStyle(tint)
                                .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(tint.opacity(0.12)))
                            if locked { T("Cycle plan").font(.hs(11, .medium)).foregroundStyle(HS.textMuted) }
                            else if MindTalks.isFree(s) { T("Free").font(.hs(11, .semibold)).foregroundStyle(HS.ink(0x10B981)) }
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: locked ? "lock.fill" : "play.circle").font(.system(size: locked ? 18 : 24)).foregroundStyle(locked ? HS.textMuted : tint)
                }
            }
            .buttonStyle(.plain)
            Button { sourcesFor = s } label: {
                Label(tr("Sources"), systemImage: "doc.text.magnifyingglass").font(.hs(11, .medium)).foregroundStyle(HS.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        // No .lockedLook here: that disables hit-testing (and the inner Sources button) for the whole row,
        // which would silently swallow the tap instead of letting start() show the paywall via MindTalks.locked —
        // the row already shows its own lock icon/"Cycle plan" tag when locked.
    }

    @ViewBuilder private var checkInsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            T("Private, on your phone. Nothing is shared.").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.horizontal, 20)
            NavigationLink(destination: MoodCheckView()) {
                WomenMindToolRow(emoji: "🧠", title: "Mood check-in", sub: "A private 1-minute check, with crisis help if you need it", color: Color(hex: 0xA78BFA))
            }
            NavigationLink(destination: PostpartumView()) {
                WomenMindToolRow(emoji: "🤱", title: "Postpartum check-in", sub: "The EPDS screening, tips, and help for you and your partner", color: Color(hex: 0xF472B6))
            }
        }
        .padding(.bottom, 12)
    }
}

// MARK: - Featured / regular card

private struct WomenMindCard: View {
    let session: WomenMindSession
    let isPlayed: Bool
    let catColor: Color
    let catEmoji: String
    let isFeatured: Bool
    var isLocked: Bool = false
    var isFreeTag: Bool { womenMindSessions.prefix(2).contains { $0.id == session.id } }
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            if isFeatured {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 18).fill(
                        LinearGradient(colors: [catColor.opacity(0.9), catColor.opacity(0.4)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            T("Featured").font(.hs(11, .semibold)).foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(.white.opacity(0.2)))
                            Spacer()
                            if isPlayed {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.white).font(.system(size: 18))
                            }
                        }
                        Spacer()
                        T(catEmoji).font(.system(size: 40))
                        T(session.title).font(.hs(22, .bold)).foregroundStyle(.white)
                        T(session.blurb).font(.hs(13)).foregroundStyle(.white.opacity(0.85))
                        HStack(spacing: 10) {
                            Label(session.durationLabel, systemImage: "headphones")
                                .font(.hs(12, .medium)).foregroundStyle(.white.opacity(0.9))
                            T("·").foregroundStyle(.white.opacity(0.5))
                            T(session.category).font(.hs(12)).foregroundStyle(.white.opacity(0.85))
                            Spacer()
                            Image(systemName: isLocked ? "lock.circle.fill" : "play.circle.fill").font(.system(size: 32)).foregroundStyle(.white)
                        }
                    }
                    .padding(18)
                }
                .frame(height: 220)
            } else {
                HStack(spacing: 14) {
                    T(catEmoji).font(.system(size: 26))
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(catColor.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            T(session.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            Spacer()
                            if isPlayed {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(catColor).font(.system(size: 15))
                            }
                        }
                        T(session.blurb).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2)
                        HStack(spacing: 8) {
                            Label(session.durationLabel, systemImage: "headphones")
                                .font(.hs(11)).foregroundStyle(HS.textMuted)
                            T(session.category).font(.hs(11, .medium)).foregroundStyle(catColor)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(catColor.opacity(0.12)))
                            if isLocked {
                                T("Cycle plan").font(.hs(11, .medium)).foregroundStyle(HS.textMuted)
                            } else if !isPlayed && isFreeTag {
                                T("Free").font(.hs(11, .semibold)).foregroundStyle(HS.ink(0x10B981))
                            }
                        }
                    }
                    Image(systemName: isLocked ? "lock.fill" : "play.circle").font(.system(size: isLocked ? 18 : 24)).foregroundStyle(isLocked ? HS.textMuted : catColor)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tool row

private struct WomenMindToolRow: View {
    let emoji: String; let title: String; let sub: String; let color: Color
    var body: some View {
        HStack(spacing: 14) {
            T(emoji).font(.system(size: 22))
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T(sub).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(HS.textMuted)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 13).fill(HS.cardFill))
        .padding(.horizontal, 20)
    }
}

// MARK: - Player

private struct WomenMindPlayerView: View {
    let session: WomenMindSession
    let isPlayed: Bool
    let onComplete: () -> Void
    let onClose: () -> Void

    @State private var progress: Double = 0
    @State private var playing = false
    @State private var elapsed = 0
    @State private var timer: Timer?
    @State private var marked = false

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 0) {
                HStack {
                    Button(action: { timer?.invalidate(); onClose() }) {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .medium))
                            .foregroundStyle(HS.text).padding(10)
                            .background(Circle().fill(HS.cardFill))
                    }
                    Spacer()
                    T(session.category).font(.hs(13, .medium)).foregroundStyle(HS.textMuted)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(HS.cardFill))
                }
                .padding(.horizontal, 20).padding(.top, 54)

                ScrollView {
                    VStack(spacing: 24) {
                        T("💜").font(.system(size: 72)).padding(.top, 24)

                        VStack(spacing: 6) {
                            T(session.title).font(.hs(24, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                            T(session.durationLabel).font(.hs(13)).foregroundStyle(HS.textMuted)
                        }

                        VStack(spacing: 8) {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.1)).frame(height: 6)
                                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xF472B6))
                                        .frame(width: geo.size.width * progress, height: 6)
                                }
                            }
                            .frame(height: 6)
                            HStack {
                                T(timeLabel(elapsed)).font(.hs(11)).foregroundStyle(HS.textMuted)
                                Spacer()
                                T(session.durationLabel).font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .padding(.horizontal, 20)

                        Button(action: togglePlay) {
                            Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 72))
                                .foregroundStyle(HS.ink(0xF472B6))
                        }

                        if isPlayed || marked {
                            Label("Session complete", systemImage: "checkmark.circle.fill")
                                .font(.hs(13, .medium)).foregroundStyle(HS.ink(0x10B981))
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            T("Session transcript").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted)
                                .padding(.bottom, 10)
                            T(session.script).font(.hs(14)).foregroundStyle(HS.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                        .padding(.horizontal, 20)

                        Spacer().frame(height: 60)
                    }
                }
            }
        }
        .onDisappear { timer?.invalidate() }
    }

    private func timeLabel(_ s: Int) -> String {
        "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    private func togglePlay() {
        playing.toggle()
        if playing {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                guard elapsed < session.durationSeconds else {
                    timer?.invalidate(); playing = false
                    if !marked { marked = true; onComplete() }
                    return
                }
                elapsed += 1
                progress = Double(elapsed) / Double(session.durationSeconds)
            }
        } else {
            timer?.invalidate()
        }
    }
}
