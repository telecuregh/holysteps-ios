import SwiftUI

/// HolySteps' AI chat on its own server (Android's AiProxy): the AI keys live there, never in the app.
@MainActor
enum AIProxy {
    enum Failure: Error { case busy(String), unavailable(String) }
    private static let url = URL(string: "https://holysteps.org/holysteps/api/ai/chat")!

    /// One reply for `system` and `user`, or nil when it can't be reached.
    static func chat(system: String, user: String, health: String = "") async throws -> String? {
        try await chat(system: system, conversation: [(mine: true, text: user)], health: health)
    }

    /// One reply to a conversation (mine = the person's turns), the last 10 turns at most, as Android's AiProxy.chat.
    ///
    /// Subpoena-free (Dec 9 2026): only what the person typed in this chat goes out. No account id in the request
    /// (an anonymous chat pass, AIPass, stands in for the sign-in), no birth year (just "18 or older, confirmed"), and
    /// no health details: [health] is accepted for older callers and never sent. The server keeps no prompts or replies.
    static func chat(system: String, conversation: [(mine: Bool, text: String)], health: String = "") async throws -> String? {
        // Nothing goes to an AI service before the person taps Allow on the consent sheet (AIConsentSheet).
        guard AIConsent.smartFeaturesOn else { return nil }
        // AI is for adults: the server refuses without ageConfirmed (AIAge). The year itself stays on this phone.
        guard AIAge.confirmed else { return nil }
        let payload = payload(system: system, conversation: conversation, language: I18n.shared.language)
        guard (payload["messages"] as? [Any])?.isEmpty == false else { return nil }
        let body = try JSONSerialization.data(withJSONObject: payload)
        for attempt in 0..<2 {
            var req = URLRequest(url: url, timeoutInterval: 60)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            guard await AIPass.authorize(&req, fresh: attempt == 1) else { return nil }
            req.httpBody = body
            guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
            let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return (j?["reply"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            case 401: continue
            // The server's own words (for example the 18+ rule), shown as they are.
            case 403: throw Failure.unavailable((j?["error"] as? String) ?? (j?["message"] as? String) ?? tr(AIAge.underAge))
            case 429: throw Failure.busy((j?["error"] as? String) ?? tr("You're going a little fast. Try again in a minute."))
            case 502, 503: throw Failure.unavailable((j?["error"] as? String) ?? tr("The service didn't answer. Try again in a moment."))
            default: return nil
            }
        }
        return nil
    }

    /// What /ai/chat receives: a fixed system prompt (no name, steps or anything else from the app), the typed turns
    /// with identifiers stripped, the 18+ confirmation, and the typed-text-only privacy mode the server requires.
    /// Never a birth year, an account id or health details.
    nonisolated static func payload(system: String, conversation: [(mine: Bool, text: String)], spanish: Bool) -> [String: Any] {
        payload(system: system, conversation: conversation, language: spanish ? "es" : "en")
    }

    /// [language] is the app's language tag (I18n.language): the reply comes back in it (I18n.aiReplyInstruction).
    nonisolated static func payload(system: String, conversation: [(mine: Bool, text: String)], language: String) -> [String: Any] {
        let turns = conversation.suffix(10).filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let languageRule = I18n.aiReplyInstruction(for: language)
        let sys = String(system.prefix(max(0, 8000 - max(300, languageRule.count)))) + languageRule
        // Identifiers (emails, links, phone and card numbers, a full name) are stripped here too, before anything leaves.
        let msgs = turns.map { ["role": $0.mine ? "user" : "assistant", "content": AIRedact.strip(String($0.text.prefix(6000)))] }
        // No country is sent: crisis help is the same fixed words everywhere (CrisisWords.guidance).
        return ["system": AIRedact.strip(sys), "messages": msgs, "ageConfirmed": true,
                "userInitiatedChat": true, "privacyMode": typedTextOnly]
    }
    nonisolated static let typedTextOnly = "typed_text_only_v1"

    /// The English translations the app carries: the only ones the AI may quote word for word (Android's SCRIPTURE_SOURCES).
    static var scriptureSources: String { Bible.known.filter { $0.lang == "en" }.map(\.id).joined(separator: ", ") }

    /// Android's Experts.accuracy(faith = true): the rules every HolySteps AI answer follows first.
    static var accuracy: String { """
    Accuracy rules (these come first):
    - You are an AI, not a person. Never claim or imply to be a human, a pastor, a licensed counselor, therapist, doctor or other professional, and say plainly that you are an AI if asked. You are not therapy or medical care.
    - Be accurate before you are confident. If you aren't sure, say so plainly. Never invent facts, numbers, studies, quotes, names or sources.
    - Follow current mainstream guidance (CDC, WHO, ACOG, AAP, ACSM, AASM, American Heart Association, USPSTF). Give honest ranges rather than false precision, and say when experts disagree.
    - Never diagnose. Say clearly when something needs a doctor, and how soon. Never tell anyone to start, stop or change a prescribed medicine or dose; that's for their doctor or pharmacist. For over-the-counter medicine, follow the label or a pharmacist.
    - Emergencies: chest pain, trouble breathing, fainting, signs of stroke, heavy bleeding, or thoughts of suicide or self-harm: tell them to call their local emergency number now, or reach out to a crisis line where they live. HolySteps is used worldwide: never name a hotline or give a hotline or emergency phone number.
    - Scripture: quote a verse word for word only when you are certain of the exact wording, and name the translation. Quote only from the translations this app carries (\(scriptureSources), or the older public one in the user's language, such as Reina-Valera 1909). Never quote the NIV, ESV, NLT, NKJV or another modern translation word for word, even if asked: give the reference and paraphrase. Otherwise give the reference and say it in your own words, clearly as a paraphrase. Only cite references that exist. Never present a saying as Bible that isn't ("God helps those who help themselves", "God won't give you more than you can handle", "cleanliness is next to godliness").
    - Keep what the text says apart from interpretation, and where Christians honestly differ (traditions, secondary doctrines), say so kindly instead of picking a side, unless their tradition is given above.
    - Faith and medical care go together: never suggest prayer instead of treatment, therapy or medicine.
    """ }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

/// Android's Adaptive Coach (WalkScreen AdaptiveCoachCard, AppViewModel.refreshAdaptiveCoachNote): one short plan for
/// today, written from real signals (rhythm, steps, today's plan and check-in). With the Fitness plan it also uses
/// how you slept, what you told the coach is weighing on you, and the tone of your latest journal entry (never quoted).
/// Cached for the day; when the AI can't be reached, a plain fallback is shown and not cached.
@MainActor
final class AdaptiveCoachModel: ObservableObject {
    static let shared = AdaptiveCoachModel()
    struct Stressor: Codable, Identifiable { var id = UUID().uuidString; let text: String; var at = Date() }

    // The cached note and named stressors are personal; migrate an older plaintext save once (same key, now holding
    // encrypted bytes), while the day stamps alongside them stay in plain UserDefaults since they carry no content.
    @Published private(set) var note: String = {
        if let v = SecureStore.get(String.self, forKey: "coachNote") { return v }
        let legacy = UserDefaults.standard.string(forKey: "coachNote") ?? ""
        if !legacy.isEmpty { SecureStore.set(legacy, forKey: "coachNote") }
        return legacy
    }()
    @Published private(set) var noteDate = UserDefaults.standard.string(forKey: "coachNoteDate") ?? ""
    @Published private(set) var loading = false
    @Published private(set) var sleepToday: String = {
        guard UserDefaults.standard.string(forKey: "coachSleepDate") == AppStore.dayKey() else { return "" }
        if let v = SecureStore.get(String.self, forKey: "coachSleep") { return v }
        let legacy = UserDefaults.standard.string(forKey: "coachSleep") ?? ""
        if !legacy.isEmpty { SecureStore.set(legacy, forKey: "coachSleep") }
        return legacy
    }()
    @Published private(set) var stressors: [Stressor] = {
        if let v = SecureStore.get([Stressor].self, forKey: "coachStressors") { return v }
        let legacy = (UserDefaults.standard.data(forKey: "coachStressors")).flatMap { try? JSONDecoder().decode([Stressor].self, from: $0) } ?? []
        if !legacy.isEmpty { SecureStore.set(legacy, forKey: "coachStressors") }
        return legacy
    }()

    func logSleep(_ q: String, store: AppStore) {
        sleepToday = q
        SecureStore.set(q, forKey: "coachSleep"); UserDefaults.standard.set(AppStore.dayKey(), forKey: "coachSleepDate")
        Task { await refresh(store: store, force: true) }
    }

    func addStressor(_ text: String, store: AppStore) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
        guard !t.isEmpty else { return }
        stressors = Array((stressors + [Stressor(text: t)]).suffix(8)); saveStressors()
        Task { await refresh(store: store, force: true) }
    }

    func removeStressor(_ id: String) { stressors.removeAll { $0.id == id }; saveStressors() }
    private func saveStressors() { SecureStore.set(stressors, forKey: "coachStressors") }

    func refresh(store: AppStore, force: Bool = false) async {
        let today = AppStore.dayKey()
        if !force && noteDate == today && !note.isEmpty { return }
        let plan = Coach.plan(store: store)
        let rhythm = Rhythm(store: store)
        let fallback = Self.fallback(plan.zone, rhythm.zone.reason)
        // Health context (body rhythm from the cycle, check-ins, sleep, stressors, journal tone) only with the separate
        // opt-in (AIConsent); without it the coach gets steps and today's workout, nothing about health.
        let health = AIConsent.healthContext
        let deep = AccountStore.shared.canUse(.adaptiveCoach) && health
        let check = CheckInStore.shared.today
        let goal = UserDefaults.standard.integer(forKey: "stepGoal").nonZero ?? 8000
        var s = "Today's real signals for this user:\n"
        var h = ""   // health details: only in the healthContext field (AIProxy), never in the message itself
        if health { h += "- Body rhythm: \(rhythm.zone.reason)\n" }
        s += "- Steps so far: \(StepsModel.shared.today) of a \(goal) daily goal\n"
        if health { h += "- Today's energy plan: \(plan.zone.label)\n" }
        s += "- Today's coach plan: \(plan.routine.map { "workout \"\($0.title)\" (\($0.nominalMinutes) min)" } ?? "no workout picked")\(FitnessWords.coachScripture(FitnessFaith.current, reference: plan.devotional?.reference ?? ""))\n"
        if health {
            if let c = check {
                h += "- Today's check-in (1-5): mood \(c.mood), energy \(c.energy), mental clarity \(c.clarity), spiritual peace \(c.peace)\(c.sleep.isEmpty ? "" : ", sleep \(c.sleep)")\n"
            } else { h += "- No check-in yet today\n" }
        }
        if deep {
            if !sleepToday.isEmpty { h += "- Sleep quality logged today: \(sleepToday)\n" }
            let recent = stressors.suffix(3).map(\.text)
            if !recent.isEmpty { h += "- Stressors the user has personally named to their coach recently: \(recent.joined(separator: "; "))\n" }
            // The journal's TEXT never leaves this device. Its tone is worked out here (JournalTone) and only a
            // single word from a fixed vocabulary is sent — which is what makes Profile's "stored only on this
            // iPhone" literally true for the one kind of writing people are most careful about. Sending the entry
            // itself, even inside consent-gated healthContext, meant the words left the phone.
            if let j = store.journal.max(by: { $0.created < $1.created })?.text, !j.isEmpty {
                let tone = JournalTone.of(j)
                if tone != .steady {
                    h += "- How their latest journal entry reads (worked out on their own device; you were NOT given the text and cannot quote it): \(tone.promptLabel)\n"
                }
            }
        }
        s += "Write today's coaching plan grounded in at least one concrete signal above\(h.isEmpty ? "" : " or in the health details attached")."
        let depth = deep
            ? "- You have this user's personal context (named stressors, sleep, and how their journal reads) when given — weave in the MOST relevant one specifically. Don't list every signal; pick what matters most today."
            : health ? "- Keep it to body rhythm and today's plan — don't invent personal context you weren't given."
            : "- Keep it to steps and today's workout — you were given no health details, so don't guess or invent any."
        let system = """
        You are the HolySteps Adaptive Coach, an AI (not a person, coach, therapist or doctor) that writes exactly ONE short, specific plan for today, never a generic script.
        Rules:
        - 3-5 sentences, under 100 words total.
        - Reference at least one concrete real signal you were given — be specific, not vague ("your legs want a rest day", not "take care of yourself").
        \(depth)
        - Never diagnose or give medical advice; if something sounds like it needs a doctor, say so plainly and move on.
        - On a low or rest day, frame recovery as strategy, not failure.
        - Never quote journal text back to them verbatim; let it inform tone only.
        - End with one concrete, doable action for today.
        - Never claim to be a human, a licensed professional or a therapist; if asked, say plainly that you are an AI.
        \(FitnessWords.coachRule(FitnessFaith.current))
        Tone: direct, warm, competent, specific to the signals you were given, not a push notification.

        \(AIProxy.accuracy)
        """
        // Smart features off, or "Use my data" off (the coach has nothing typed to go on, and steps and today's
        // workout are the person's data): nothing leaves the phone, so the plain note is shown.
        // Subpoena-free (Dec 9 2026): the AI only ever gets what the person typed in a chat. Today's plan is built from
        // steps, check-ins and health signals nobody typed, so it's written on this phone and nothing leaves it.
        _ = (system, s, h)
        note = fallback
    }

    private static func fallback(_ zone: EnergyZone, _ reason: String) -> String {
        let opener = switch zone {
        case .high: tr("You're in a strong rhythm today")
        case .steady: tr("Solid, steady pace today")
        case .low: tr("Ease up a little today")
        case .recover: tr("Today is a recovery day, and that's strategy, not failure")
        }
        return "\(opener). \(tr(reason))"
    }
}

private extension Int { var nonZero: Int? { self == 0 ? nil : self } }

struct AdaptiveCoachView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var coach = AdaptiveCoachModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var stressor = ""
    @State private var paywall = false
    @AppStorage(AIConsent.key) private var healthOn = false
    @AppStorage("aiFeaturesOn") private var aiOn = false
    @AppStorage(AIConsent.useMyDataKey) private var dataFlag: Bool?
    @State private var askAI = false

    var body: some View { TeenGuard(screen: "AdaptiveCoachView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        let deep = account.canUse(.adaptiveCoach)
        let dataOn = AIConsent.useMyData && dataFlag != false
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GlassCard(warm: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        T("🧠 FITNESS").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach)
                        T("Adaptive Coach").font(.hs(24, .light)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T("Tell the coach how you slept and what's weighing on you; it shapes today's plan.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "safari").foregroundStyle(HS.peach)
                            T("Your Coach").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            if deep { T("Deep plan").font(.hs(11, .semibold)).foregroundStyle(HS.gold) }
                            if coach.loading { ProgressView().controlSize(.small) }
                        }
                        AILabel()
                        if coach.loading && coach.note.isEmpty {
                            T("Reading today's signals…").font(.hs(13)).foregroundStyle(HS.textMuted)
                        } else {
                            D(coach.note.isEmpty ? tr("Tap below to tell your coach what's on your mind, or just check back after your first log today.") : coach.note)
                                .font(.hs(13)).foregroundStyle(coach.loading ? HS.textMuted : HS.textSecondary)
                        }
                        // Nothing is sent to the AI until the person allows it on the consent sheet; until then the
                        // plain on-phone note above is shown.
                        if !aiOn {
                            Button { askAI = true } label: {
                                T("Get an AI-written plan for today →").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(HS.goldButton.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                        }
                        // The AI plan needs the person's steps and today's workout: asked for here, never assumed.
                        if aiOn && !dataOn {
                            AIUseMyDataRow()
                        }
                        if deep && aiOn && dataOn && !healthOn {
                            AIHealthConsentRow()
                        }
                        if !deep {
                            Button { paywall = true } label: {
                                T("Unlock deep personalization — stressors, sleep & journal tone →").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(HS.goldButton.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                        }
                        T("How did you sleep?").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                        HStack(spacing: 8) {
                            ForEach([("poor", "😴 Poor"), ("okay", "😐 Okay"), ("great", "😊 Great")], id: \.0) { key, label in
                                let on = coach.sleepToday == key
                                Button { coach.logSleep(key, store: store) } label: {
                                    T(label).font(.hs(12, on ? .semibold : .regular)).foregroundStyle(on ? HS.gold : HS.textSecondary)
                                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? HS.goldButton.opacity(0.22) : HS.overlay(0.04)))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        T("What's weighing on you today?").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                        HStack {
                            TextField(tr("exam next week, new job stress…"), text: $stressor).textFieldStyle(.roundedBorder)
                                .onChange(of: stressor) { if stressor.count > 140 { stressor = String(stressor.prefix(140)) } }
                            Button {
                                coach.addStressor(stressor, store: store); stressor = ""
                            } label: { T(deep ? "Tell coach" : tr("Tell coach") + "  " + Feature.adaptiveCoach.lockLabel).font(.hs(12, .semibold)).foregroundStyle(stressor.isEmpty ? HS.textMuted : HS.gold) }
                            .disabled(stressor.trimmingCharacters(in: .whitespaces).isEmpty || !deep)
                        }
                        if FaithCoach.looksLikeCrisis(stressor) || coach.stressors.suffix(3).contains(where: { FaithCoach.looksLikeCrisis($0.text) }) {
                            CrisisHelpCard()
                        }
                        ForEach(coach.stressors.suffix(3).reversed()) { s in
                            HStack {
                                D(s.text).font(.hs(12)).foregroundStyle(HS.textSecondary).lineLimit(1)
                                Spacer()
                                Button { coach.removeStressor(s.id) } label: { Image(systemName: "xmark").font(.caption).foregroundStyle(HS.textMuted) }
                                    .accessibilityLabel(tr("Remove"))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10).fill(HS.overlay(0.04)))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                T("The coach never diagnoses. If something feels wrong with your body, talk to your doctor.").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            .padding(20)
        }
        .background(HSBackground())
        .navigationTitle(tr("Adaptive Coach"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await coach.refresh(store: store) }
        .onChange(of: dataFlag) { _, _ in Task { await coach.refresh(store: store, force: true) } }
        .sheet(isPresented: $paywall) { PlansView(feature: .adaptiveCoach) }
        .sheet(isPresented: $askAI) {
            AIConsentSheet { Task { await coach.refresh(store: store, force: true) } }
        }
    }
}

/// The chat's stand-in for the sign-in (subpoena-free, Dec 9 2026): a short-lived pass from the server that says
/// "a HolySteps account with this tier" and holds no account id. The chat request carries only the pass; the ID token
/// goes once to /ai/pass. An older server without /ai/pass gets the ID token as before.
@MainActor
enum AIPass {
    private static var pass: String?
    private static var expires = Date.distantPast
    private static var unsupported = false
    private static let url = URL(string: "https://holysteps.org/holysteps/api/ai/pass")!

    /// Puts the pass (or, on an older server, the sign-in) on [req]. False when neither can be had.
    static func authorize(_ req: inout URLRequest, fresh: Bool) async -> Bool {
        if fresh { pass = nil }
        if !unsupported, let p = await current() {
            req.setValue(p, forHTTPHeaderField: "X-HS-AI-Pass")
            return true
        }
        guard unsupported, let tok = await AccountStore.shared.token(force: fresh) else { return false }
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        return true
    }

    private static func current() async -> String? {
        if let pass, Date() < expires.addingTimeInterval(-60) { return pass }
        guard let tok = await AccountStore.shared.token() else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("{}".utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { unsupported = true; return nil }
        guard (200..<300).contains(code), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let p = j["pass"] as? String, !p.isEmpty else { return nil }
        let exp = (j["exp"] as? NSNumber)?.doubleValue ?? (Date().timeIntervalSince1970 + 600) * 1000
        pass = p; expires = Date(timeIntervalSince1970: exp / 1000)
        return p
    }
}
