import SwiftUI

// Android's WomenNeedsCards.kt, card for card: the privacy promise, the menopause-transition read, the next period as a
// window, the quiet way into pregnancy-loss support and the support itself, and short sourced answers.

private func shortDay(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale)) }

// MARK: - Privacy promise bar

/// The privacy promise, first thing on the Cycle tab instead of at the bottom of the last one.
struct PrivacyPromiseBar: View {
    var onMore: (() -> Void)? = nil
    var body: some View {
        Button { onMore?() } label: {
            HStack(spacing: 10) {
                D("🔒").font(.scaled(18))
                VStack(alignment: .leading, spacing: 2) {
                    T("Your cycle data is kept on this phone").font(.hs(13, .bold)).foregroundStyle(HS.text)
                    T("Never sold, never used for ads. Nothing is shared unless you choose to. Export or delete it anytime.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                D("›").font(.hs(18)).foregroundStyle(HS.textMuted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.body.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.body.opacity(0.45), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Peri stage card

/// Her own logs against the stages doctors use for the menopause transition.
struct PeriStageCard: View {
    let starts: [Date]
    var onVitality: (() -> Void)? = nil
    @State private var open = false

    var body: some View {
        let read = PeriStage.read(starts: starts)
        GlassCard(glow: HS.cycle) {
            VStack(alignment: .leading, spacing: 0) {
                T("🌗 Where you are in the transition").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                T(read.title).font(.hs(16, .bold)).foregroundStyle(HS.text).padding(.top, 2)
                T(read.body).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 6)
                if read.stage == .twelveMonths, let onVitality {
                    Button(action: onVitality) {
                        T("🌿 Switch to the Vitality plan").font(.hs(14, .bold)).foregroundStyle(HS.onGold)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                            .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                }
                Button { withAnimation { open.toggle() } } label: {
                    T(open ? "Hide when to see a doctor ‹" : "When to see a doctor ›").font(.hs(13, .semibold)).foregroundStyle(HS.faith)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain).padding(.top, 8)
                if open {
                    T("Irregular periods are expected now, but these are not part of it:").font(.hs(12)).foregroundStyle(HS.textSecondary)
                    ForEach(PeriStage.seeADoctor, id: \.self) { line in
                        D("• " + tr(line)).font(.hs(12)).foregroundStyle(HS.textSecondary).padding(.top, 3)
                    }
                }
                T(PeriStage.source).font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Prediction range card

/// The next period as a window, with how sure the app is and why.
struct PredictionRangeCard: View {
    let starts: [Date]
    let cycleLength: Int
    let predictedNext: Date
    let isIrregular: Bool

    var body: some View {
        // Android passes the user's own life-stage answer here, not the auto-detected PeriStage.
        let r = PredictionRange.forNext(starts: starts, predictedNext: predictedNext, isIrregular: isIrregular,
                                        perimenopause: Profile.lifeStage == "PERIMENOPAUSE")
        // Gold for high confidence, champagne for medium, muted for low: the one accent, no traffic lights.
        let dot: Color = r.confidence == .high ? HS.goldButton : r.confidence == .medium ? HS.peachTone : HS.textMuted
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("Most likely between").font(.hs(11)).foregroundStyle(HS.textMuted)
                D("\(shortDay(r.earliest)) – \(shortDay(r.latest))").font(.hs(18, .semibold).monospacedDigit()).foregroundStyle(HS.text).padding(.top, 2)
                HStack(spacing: 6) {
                    Circle().fill(dot).frame(width: 7, height: 7)
                    D(tr(r.confidence.label) + " " + tr("confidence")).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                }
                .padding(.top, 6)
                T(r.why).font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Pregnancy loss entry (More tab)

/// A quiet way in. Nothing about loss is shown to anyone who hasn't asked for it.
struct PregnancyLossEntry: View {
    @ObservedObject private var loss = PregnancyLoss.shared
    var onStart: (Date) -> Void = { _ in }
    @State private var asking = false
    @State private var picking = false
    @State private var date = Date()

    var body: some View {
        if !loss.isActive {
            Button { asking = true } label: {
                T("🕊️ I've had a pregnancy loss ›").font(.hs(13)).foregroundStyle(HS.textMuted).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .alert(tr("We're so sorry"), isPresented: $asking) {
                Button(tr("Continue")) { picking = true }
                Button(tr("Not now"), role: .cancel) {}
            } message: {
                T("HolySteps will stop period predictions, fertile days, pregnancy weeks and baby prompts, and show gentle recovery support instead. This stays on this phone and is never shared with a partner or a circle.")
            }
            .sheet(isPresented: $picking) {
                HSSheet(title: "When did it happen?") {
                    VStack(spacing: 18) {
                        // A date in the future is a slip of the finger; today is the latest it can be.
                        DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden().tint(HS.goldButton)
                        GoldButton(title: "Save") { loss.start(date); onStart(date); picking = false }
                    }
                    .padding(20)
                }
                .presentationDetents([.large])
            }
        }
    }
}

// MARK: - Pregnancy loss card (Today tab, when active)

/// Recovery, warning signs, grief support and (in Faith mode) a verse and a prayer. No baby content, no predictions.
struct PregnancyLossCard: View {
    @ObservedObject private var loss = PregnancyLoss.shared
    @State private var section = -1
    @State private var confirmLeave = false

    var body: some View {
        let faith = ContentMode.isFaith
        let sections: [(String, [String])] = [
            ("What to expect in your body", PregnancyLoss.whatToExpect),
            ("When to call your doctor", PregnancyLoss.callDoctor + [PregnancyLoss.emergency]),
            ("Grief, and people who can help", [PregnancyLoss.grief] + PregnancyLoss.support),
            ("Thinking about trying again", [PregnancyLoss.tryingAgain]),
        ] + (faith ? [("A prayer for today", [PregnancyLoss.prayer])] : [])
        if loss.isActive {
            GlassCard(warm: true) {
                VStack(alignment: .leading, spacing: 0) {
                    D("🕊️").font(.scaled(26))
                    T(PregnancyLoss.opening).font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.top, 4)
                    T(PregnancyLoss.notYourFault).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 8)
                    if !loss.paused { T(PregnancyLoss.returned).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 8) }
                    if faith {
                        T("“The LORD is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit.”")
                            .font(.hs(14)).foregroundStyle(HS.text).padding(.top, 10)
                        T("Psalm 34:18 (KJV)").font(.hs(11, .semibold)).foregroundStyle(HS.peach)
                    }
                    Spacer().frame(height: 8)
                    ForEach(Array(sections.enumerated()), id: \.offset) { i, item in
                        Button { withAnimation { section = section == i ? -1 : i } } label: {
                            HStack {
                                T(item.0).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                Spacer()
                                D(section == i ? "‹" : "›").font(.hs(16)).foregroundStyle(HS.textMuted)
                            }
                            .padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if section == i {
                            ForEach(item.1, id: \.self) { line in
                                D(item.1.count > 1 ? "• " + tr(line) : tr(line)).font(.hs(13))
                                    .foregroundStyle(line == PregnancyLoss.emergency ? HS.ink(0xFCA5A5) : HS.textSecondary)
                                    .padding(.bottom, 5)
                            }
                        }
                    }
                    T(PregnancyLoss.source).font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 6)
                    HStack(spacing: 16) {
                        if loss.paused {
                            Button { loss.resume() } label: { T("Start predictions again").font(.hs(13)).foregroundStyle(HS.faith) }.buttonStyle(.plain)
                        }
                        Button { confirmLeave = true } label: { T("Hide this").font(.hs(13)).foregroundStyle(HS.textMuted) }.buttonStyle(.plain)
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .alert(tr("Hide this support?"), isPresented: $confirmLeave) {
                Button(tr("Hide")) { loss.clear() }
                Button(tr("Keep"), role: .cancel) {}
            } message: { T("The date is removed from this phone and regular tracking returns. You can come back to it from the More tab.") }
        }
    }
}

// MARK: - Cycle facts card (Insights tab)

/// Short answers that name where they come from.
struct CycleFactsCard: View {
    @State private var open: String? = nil

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("📚 Straight answers").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Short, sourced, and never a sales pitch.").font(.hs(12)).foregroundStyle(HS.textMuted)
                ForEach(CycleFacts.all) { f in
                    let isOpen = open == f.id
                    Button { withAnimation { open = isOpen ? nil : f.id } } label: {
                        HStack(spacing: 10) {
                            D(f.emoji).font(.scaled(16))
                            T(f.question).font(.hs(14, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            D(isOpen ? "‹" : "›").font(.hs(16)).foregroundStyle(HS.textMuted)
                        }
                        .padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if isOpen {
                        T(f.answer).font(.hs(13)).foregroundStyle(HS.textSecondary)
                        D(tr("Source:") + " " + f.source).font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 4).padding(.bottom, 6)
                    }
                }
                T("General information, not medical advice.").font(.hs(10)).foregroundStyle(HS.textSubtle).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
