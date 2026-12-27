import SwiftUI
import UIKit
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

/// Apple's Declared Age Range (iOS 26+): the age range the person or their parent already set for the Apple Account,
/// shared with HolySteps through the system's own sheet. Asked with the gates 13 and 18. The answer is turned into a band
/// at once and not kept (TEEN-CONTRACT §1.1). Nil when the phone can't answer (older iOS, declined, not available), and
/// the neutral age-group choice is used instead.
enum DeclaredAge {
    @MainActor static func request() async -> AgeBand? {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uiTestDelayedAge") {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return nil
        }
        #endif
        #if canImport(DeclaredAgeRange)
        if #available(iOS 26.0, *) {
            guard let vc = topViewController() else { return nil }
            do {
                let response = try await AgeRangeService.shared.requestAgeRange(ageGates: 13, 18, in: vc)
                switch response {
                case .sharing(let range): return AgeGate.band(lowerBound: range.lowerBound, upperBound: range.upperBound)
                case .declinedSharing: return nil
                @unknown default: return nil
                }
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    @MainActor private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

/// Month and year menus that start empty: no default year, no hint about any age (legal drafts §1).
struct AgeGatePickers: View {
    @Binding var month: Int?
    @Binding var year: Int?
    private var years: [Int] { Array((AIAge.currentYear - 100)...AIAge.currentYear).reversed() }
    private var months: [String] { DateFormatter.localizedMonths }

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(1...12, id: \.self) { m in Button(months[m - 1]) { month = m } }
            } label: { box(month.map { months[$0 - 1] } ?? tr("Month")) }
            Menu {
                ForEach(years, id: \.self) { y in Button(String(y)) { year = y } }
            } label: { box(year.map { String($0) } ?? tr("Year")) }
        }
    }

    private func box(_ text: String) -> some View {
        HStack {
            D(text).font(.hs(15)).foregroundStyle(HS.text)
            Spacer()
            Image(systemName: "chevron.up.chevron.down").foregroundStyle(HS.textMuted)
        }
        .padding(12).frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
    }
}

private extension DateFormatter {
    static var localizedMonths: [String] {
        let f = DateFormatter()
        f.locale = I18n.shared.locale
        return f.monthSymbols
    }
}

/// The gate itself, before the Terms (new installs) and once for everyone who used the app before it (unless they
/// already told the app they're 18 or older). Under 13: a kind message, no account, no data, no retry for 24 hours.
struct AgeGateView: View {
    var onDone: () -> Void
    enum Phase { case asking, checkingStore, teenWelcome, blocked }
    @State private var phase: Phase = AgeGate.blocked ? .blocked : .checkingStore
    @State private var selection: AgeBand?
    @State private var explainer = false
    @State private var signal: AgeBand?

    var body: some View {
        ZStack {
            HSBackground().appScreen("age_gate")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch phase {
                    case .checkingStore:
                        ProgressView("Checking age eligibility…").frame(maxWidth: .infinity).padding(.top, 120)
                    case .asking: asking
                    case .teenWelcome: teenWelcome
                    case .blocked: blocked
                    }
                }
                .padding(24).padding(.top, 40)
            }
        }
        .task {
            guard phase == .checkingStore else { return }
            // The phone's own answer first; it can't be raised by typing (TEEN-CONTRACT §2.2, legal file §5.1).
            let response = await DeclaredAge.request()
            guard !Task.isCancelled, phase == .checkingStore || phase == .asking else { return }
            if let b = response {
                signal = b
                finish(b, source: .store)
            } else {
                phase = .asking
            }
        }
        // An OS sheet may never return. Keep the existing age gate and offer its manual path.
        .task {
            guard phase == .checkingStore else { return }
            do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            if phase == .checkingStore { phase = .asking }
        }
        .sheet(isPresented: $explainer) { TeenModeExplainerView() }
    }

    private var asking: some View {
        VStack(alignment: .leading, spacing: 14) {
            T("Welcome to HolySteps").font(.hs(26, .semibold)).foregroundStyle(HS.text)
            T("Choose your age group so HolySteps can set up the right experience.")
                .font(.hs(15)).foregroundStyle(HS.textSecondary)
            groupOption(.under13, "0–12")
            groupOption(.teen, "13–17")
            groupOption(.adult, "18+")
            GoldButton(title: "Continue") {
                guard let answer = selection else { return }
                finish(AgeGate.combine(signal: signal, typed: answer) ?? answer, source: signal == nil ? .typed : .store)
            }
            .disabled(selection == nil)
            .opacity(selection == nil ? 0.5 : 1)
        }
    }

    private func groupOption(_ band: AgeBand, _ label: String) -> some View {
        Button { selection = band } label: {
            HStack {
                Image(systemName: selection == band ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(HS.gold).accessibilityHidden(true)
                Text(verbatim: label).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                Spacer()
            }
            .padding().background(HS.text.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("age-group-" + band.rawValue)
        .accessibilityAddTraits(selection == band ? .isSelected : [])
    }

    private var teenWelcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            T("You're all set with Teen Mode.").font(.hs(24, .semibold)).foregroundStyle(HS.text)
            T("Teen Mode keeps HolySteps private and focused on you: Bible, prayer, walks, your cycle and topics picked for teens. Some features are for adults, and others need a parent later.")
                .font(.hs(15)).foregroundStyle(HS.textSecondary)
            GoldButton(title: "Let's go") { onDone() }
            Button { explainer = true } label: { T("What's in Teen Mode?").font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
                .buttonStyle(.plain).frame(maxWidth: .infinity)
        }
    }

    private var blocked: some View {
        VStack(alignment: .leading, spacing: 14) {
            T("HolySteps is for ages 13 and up.").font(.hs(24, .semibold)).foregroundStyle(HS.text)
            T("Thanks for your interest. When you're older, we'd love to have you.").font(.hs(15)).foregroundStyle(HS.textSecondary)
        }
    }

    private func finish(_ b: AgeBand, source: AgeGate.Source) {
        let effective = AgeGate.record(b, source: source)
        switch effective {
        case .under13: phase = .blocked
        case .teen: phase = .teenWelcome
        case .adult: onDone()
        }
    }
}
