import SwiftUI

/// Consent at first use (owner decision 9; audit/legal/CONSENT-TEXTS.md B1, B2 and B4, with the local-only v2 texts in
/// audit/local-only/texts/IN-APP-STRINGS.md §8). One purpose per screen, equal-weight Yes and Not now, nothing
/// pre-ticked; "Not now" or leaving means No. Every choice is kept on this phone (sealed) with its version and day, and
/// can be changed in Profile → Privacy → Consents (B6). Withdrawing takes effect on this phone right away.
enum ConsentArea: String, CaseIterable, Identifiable {
    case cycle, pregnancy, mind, body, bp, temp, headache, sleepsounds, calm, baby, wearables
    var id: String { rawValue }

    var key: String { "consent.collect.\(rawValue).v1" }

    /// The Teen variant applies to Cycle, mood and sleep (CONSENT-TEXTS B1 Teen).
    var hasTeenVariant: Bool { [.cycle, .mind, .sleepsounds].contains(self) }

    func name(spanish: Bool) -> String {
        let t: [ConsentArea: (String, String)] = [
            .cycle: ("Cycle", "Ciclo"), .pregnancy: ("Pregnancy & postpartum", "Embarazo y posparto"),
            .mind: ("Mood check-ins", "Estado de ánimo"), .body: ("Body & energy", "Cuerpo y energía"),
            .bp: ("Blood pressure", "Presión arterial"), .temp: ("Temperature", "Temperatura"),
            .headache: ("Headache diary", "Diario de dolores de cabeza"), .sleepsounds: ("Sleep sounds", "Sonidos del sueño"),
            .calm: ("Calm Check", "Chequeo de calma"), .baby: ("Baby tracker", "Registro del bebé"),
            .wearables: ("Rings & watches", "Anillos y relojes"),
        ]
        let v = t[self]!
        return spanish ? v.1 : v.0
    }

    func data(spanish: Bool) -> String {
        switch self {
        case .cycle: return spanish ? "fechas del periodo, flujo, síntomas, ánimo, recordatorios de anticonceptivos, señales de fertilidad y temperaturas"
            : "period dates, flow, symptoms, mood, birth control reminders, fertility signs and temperatures"
        case .pregnancy: return spanish ? "semana de embarazo, resultados de pruebas, síntomas, movimientos del bebé, contracciones, citas, chequeos de ánimo en el posparto, registros de pérdida del embarazo"
            : "pregnancy week, test results, symptoms, kick counts, contractions, appointments, postpartum mood check-ins, pregnancy-loss records"
        case .mind: return spanish ? "calificaciones de ánimo y respuestas de los chequeos" : "mood ratings and check-in answers"
        case .body: return spanish ? "las condiciones que elijas, energía, dolor, sueño y ánimo de cada día, síntomas, dosis y notas"
            : "the conditions you choose, daily energy, pain, sleep and mood ratings, symptoms, doses, notes"
        case .bp: return spanish ? "las lecturas de tu tensiómetro que escribas" : "readings you type in from your cuff"
        case .temp: return spanish ? "temperaturas que escribas o traigas de un termómetro, anillo o reloj"
            : "temperatures you type in or bring from a thermometer, ring or watch"
        case .headache: return spanish ? "días con dolor de cabeza, intensidad, posibles causas y notas (y, si permites la ubicación, el clima cerca de ti, de Open-Meteo, con una ubicación redondeada a unos 11 km)"
            : "headache days, intensity, triggers and notes (and, if you allow location, the weather near you, from Open-Meteo, using a location rounded to about 11 km)"
        case .sleepsounds: return spanish ? "conteos de tos y ronquidos hechos con el micrófono durante la noche (el sonido nunca sale del teléfono)"
            : "cough and snore counts made from the microphone overnight (the sound never leaves the phone)"
        case .calm: return spanish ? "frecuencia cardiaca y variabilidad medidas con la cámara y tu dedo"
            : "heart rate and heart-rate variability measured with your camera and fingertip"
        case .baby: return spanish ? "nombre, fecha de nacimiento, sexo, tomas, extracción de leche, sueño, pañales, medidas, logros y notas de tu bebé"
            : "your baby's name, birth date, sex, feeds, pumping, sleep, diapers, measurements, milestones, notes"
        case .wearables: return spanish ? "los tipos de Health Connect o Apple Health que permitas (pasos, entrenamientos, sueño, frecuencia cardiaca, variabilidad, oxígeno en sangre, temperatura)"
            : "the Health Connect or Apple Health types you allow (steps, workouts, sleep, heart rate, HRV, blood oxygen, temperature)"
        }
    }

    func use(spanish: Bool) -> String {
        switch self {
        case .cycle: return spanish ? "predecir tu próximo periodo y tus días fértiles, y recordártelo" : "predict your next period and fertile days, and remind you"
        case .pregnancy: return spanish ? "mostrar tu semana, llevar lo que registras y recordártelo" : "show your week, track what you log, and remind you"
        case .mind: return spanish ? "mostrar tus patrones con el tiempo (una reflexión de bienestar, no un diagnóstico)" : "show your patterns over time (a wellness reflection, not a diagnosis)"
        case .body: return spanish ? "ajustar tu meta de pasos y mostrar tus tendencias" : "adjust your step goal and show your trends"
        case .bp: return spanish ? "llevar un registro para compartir con tu médico si quieres" : "keep a log to share with your doctor if you want"
        case .temp: return spanish ? "llevar un registro de temperatura" : "keep a temperature log"
        case .headache: return spanish ? "mostrar qué tienen en común tus días con dolor de cabeza" : "show what your headache days have in common"
        case .sleepsounds: return spanish ? "mostrar tus conteos de cada noche" : "show your nightly counts"
        case .calm: return spanish ? "dar una estimación de bienestar (no para uso médico)" : "give a wellness estimate (not for medical use)"
        case .baby: return spanish ? "llevar el registro y recordártelo" : "track and remind you"
        case .wearables: return spanish ? "mostrar el resumen de hoy y, si \"Pasos\" está activado, igualar tu conteo de pasos al de tu anillo o reloj"
            : "show today's summary and, if \"Steps\" is on, raise your step count to match your ring or watch"
        }
    }
}

enum Consents {
    static let storeKey = "consents.v1"
    static let faithKey = "consent.faith.v2"
    static let prayerWallKey = "consent.prayerwall.v2"

    struct Record: Codable, Equatable { var on: Bool; var day: String }

    static var all: [String: Record] {
        guard let d = UserDefaults.hs.data(forKey: storeKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Record].self, from: d)) ?? [:]
    }

    /// nil when never asked; true or false once the person chose.
    static func decision(_ key: String) -> Bool? { all[key]?.on }

    static func set(_ key: String, _ on: Bool) {
        var a = all
        a[key] = Record(on: on, day: AppStore.dayKey())
        if let d = try? JSONEncoder().encode(a) { UserDefaults.hs.set(d, forKey: storeKey) }
        SealedKeyBox.changed(storeKey)
    }

    static func allowed(_ area: ConsentArea) -> Bool { decision(area.key) == true }

    // MARK: Texts (B1, B1 Teen, B2 v2, B4 v2)

    static func areaTitle(_ a: ConsentArea, teen: Bool, spanish: Bool) -> String {
        if teen && a.hasTeenVariant {
            return spanish ? "¿Guardar tus notas de \(a.name(spanish: true)) en este teléfono?" : "Keep your \(a.name(spanish: false)) notes on this phone?"
        }
        return spanish ? "¿Guardar tus registros de \(a.name(spanish: true)) en este teléfono?" : "Keep your \(a.name(spanish: false)) logs on this phone?"
    }

    static func areaBody(_ a: ConsentArea, teen: Bool, spanish: Bool) -> [String] {
        if teen && a.hasTeenVariant {
            return spanish
                ? ["Se quedan solo en este teléfono. HolySteps nunca las recibe y nadie más las ve, ni siquiera tus padres, a menos que tú se las muestres. Sin anuncios, nunca se venden.",
                   "Puedes desactivarlo y borrar todo en Ajustes de adolescente → Mis datos."]
                : ["They stay only on this phone. HolySteps never gets them, and nobody else sees them, not even your parents, unless you show them. No ads, never sold.",
                   "You can turn this off and delete everything in Teen settings → My data."]
        }
        let n = a.name(spanish: spanish)
        return spanish
            ? ["Qué: \(a.data(spanish: true)).",
               "Para qué: para que \(n) funcione para ti: \(a.use(spanish: true)).",
               "Adónde va: se queda en este teléfono, cifrado. Solo sale si activas la copia de seguridad cifrada (protegida con tu código de recuperación) o decides compartirlo, y te lo preguntaremos antes. HolySteps nunca lo vende, nunca lo usa para publicidad y nunca lo envía a la IA.",
               "Puedes parar cuando quieras: Perfil → Privacidad → Consentimientos. Ahí también puedes borrar estos registros."]
            : ["What: \(a.data(spanish: false)).",
               "Why: to run \(n) for you: \(a.use(spanish: false)).",
               "Where it goes: it stays on this phone, encrypted. It leaves only if you turn on encrypted backup (locked with your recovery code) or choose to share it, and we'll ask you first. HolySteps never sells it, never uses it for ads, and never sends it to AI.",
               "Stop any time: Profile → Privacy → Consents. You can also delete these logs there."]
    }

    static func areaYes(_ a: ConsentArea, teen: Bool, spanish: Bool) -> String {
        if teen && a.hasTeenVariant { return spanish ? "Sí" : "Yes" }
        return spanish ? "Sí, usar \(a.name(spanish: true))" : "Yes, use \(a.name(spanish: false))"
    }

    static func notNow(spanish: Bool) -> String { spanish ? "Ahora no" : "Not now" }

    static func faithTexts(spanish: Bool) -> (title: String, body: [String], yes: String, no: String) {
        spanish
            ? ("¿Usar tus preferencias de fe en HolySteps?",
               ["El modo Fe recuerda lo que nos cuentas sobre tu fe (tu tradición y tu camino de fe) y tu historial de oración, lectura bíblica y devocionales, para personalizar devocionales, planes y recordatorios. Esta es información sobre tus creencias religiosas.",
                "Se queda en este teléfono. Solo sale dentro de tu copia de seguridad cifrada, o si compartes en un grupo o publicas en el Muro de Oración, y te lo preguntaremos por separado. Nunca se vende ni se usa para publicidad.",
                "Puedes retirar tu consentimiento cuando quieras en Perfil → Privacidad → Consentimientos. HolySteps cambiará entonces al modo Bienestar, que no tiene contenido de fe."],
               "Usar el modo Fe", "Usar el modo Bienestar")
            : ("Use your faith choices in HolySteps?",
               ["Faith mode remembers what you tell us about your faith (your tradition and faith walk) and your prayer, Bible-reading and devotional history, to personalize devotionals, plans and reminders. This is information about your religious beliefs.",
                "It stays on this phone. It leaves only inside your encrypted backup, or if you share in a group or post on the Prayer Wall, and we'll ask you separately for those. Never sold, never used for ads.",
                "You can withdraw at any time in Profile → Privacy → Consents. HolySteps then switches to Wellness mode, which has no faith content."],
               "Use Faith mode", "Use Wellness mode instead")
    }

    static func prayerWallTexts(spanish: Bool) -> (title: String, body: [String], yes: String, no: String) {
        spanish
            ? ("¿Publicar en el Muro de Oración público?",
               ["Las publicaciones del Muro de Oración son públicas: cualquiera que use HolySteps puede leerlas, y también nuestros moderadores. No tienen cifrado de extremo a extremo.",
                "Lo que escribas muestra tu fe y puede incluir detalles de salud u otros datos personales que decidas agregar. Si prefieres, usa un nombre visible que no te identifique y no escribas nada que quieras mantener en privado.",
                "Se guarda: 7 días como máximo y después se borra. Puedes borrar una publicación antes.",
                "Puedes parar cuando quieras: borra tus publicaciones o retira tu consentimiento en Perfil → Privacidad → Consentimientos."],
               "Entiendo, publicar", "Ahora no")
            : ("Post on the public Prayer Wall?",
               ["Prayer Wall posts are public: anyone using HolySteps can read them, and so can our moderators. They aren't end-to-end encrypted.",
                "What you write shows your faith and may include health or other personal details you choose to add. Use a display name that doesn't identify you if you prefer, and leave out anything you want to keep private.",
                "Kept: 7 days at most, then deleted. You can delete a post sooner.",
                "Stop any time: delete your posts, or withdraw in Profile → Privacy → Consents."],
               "I understand, post", "Not now")
    }
}

/// One consent screen: the title, the lines and two equal-weight buttons (CONSENT-TEXTS rule 1).
struct ConsentCard: View {
    let title: String
    let lines: [String]
    let yes: String
    let no: String
    let onYes: () -> Void
    let onNo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            D(title).font(.hs(22, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            ForEach(lines, id: \.self) { D($0).font(.hs(15)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                Button(action: onYes) { D(yes).font(.hs(15, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(.bordered).accessibilityIdentifier("consentYes")
                Button(action: onNo) { D(no).font(.hs(15, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(.bordered).accessibilityIdentifier("consentNotNow")
            }
        }
        .padding(20)
    }
}

/// Wraps a wellness area's screen: until the person says yes (B1), the area shows its consent card instead.
struct FirstUseConsentGate<Content: View>: View {
    let area: ConsentArea
    @ViewBuilder let content: () -> Content
    @ObservedObject private var box = SealedKeyBox.box(Consents.storeKey)

    init(area: ConsentArea, @ViewBuilder content: @escaping () -> Content) {
        self.area = area
        self.content = content
    }

    var body: some View {
        // UI tests (fresh data each run) answer yes, so every screen they tour stays reachable.
        if Consents.allowed(area) || ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") {
            content()
        } else {
            let es = I18n.shared.spanish, teen = TeenProfile.isTeen
            ScrollView {
                ConsentCard(title: Consents.areaTitle(area, teen: teen, spanish: es), lines: Consents.areaBody(area, teen: teen, spanish: es),
                            yes: Consents.areaYes(area, teen: teen, spanish: es), no: Consents.notNow(spanish: es),
                            onYes: { Consents.set(area.key, true) }, onNo: { Consents.set(area.key, false) })
                if Consents.decision(area.key) == false {
                    D(es ? "Desactivado. Puedes activarlo aquí o en Perfil → Privacidad → Consentimientos."
                         : "Turned off. You can turn it on here or in Profile → Privacy → Consents.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).padding(.horizontal, 20)
                }
            }
            .background(HSBackground())
        }
    }
}

/// Faith mode (B2): asked once when Faith is the mode and the person hasn't chosen yet. "Use Wellness mode instead"
/// switches to Wellness mode (no faith content).
struct FaithModeConsent: ViewModifier {
    let deferUntilFaithTab: Bool
    init(deferUntilFaithTab: Bool = false) { self.deferUntilFaithTab = deferUntilFaithTab }
    @ObservedObject private var router = TabRouter.shared
    @SealedStorage(ContentMode.key) private var mode = ContentMode.faith.rawValue
    @ObservedObject private var box = SealedKeyBox.box(Consents.storeKey)

    private var needed: Bool {
        (!deferUntilFaithTab || router.tab == 1) && mode == ContentMode.faith.rawValue && Consents.decision(Consents.faithKey) == nil
            && !ProcessInfo.processInfo.arguments.contains("-uiTestAcceptLegal") && !KidsMode.active
    }

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { needed }, set: { shown in
            // Swiping it away means No (CONSENT-TEXTS rule 1): Wellness mode.
            if !shown && needed { Consents.set(Consents.faithKey, false); mode = ContentMode.wellness.rawValue }
        })) {
            let t = Consents.faithTexts(spanish: I18n.shared.spanish)
            ScrollView {
                ConsentCard(title: t.title, lines: t.body, yes: t.yes, no: t.no,
                            onYes: { Consents.set(Consents.faithKey, true) },
                            onNo: { Consents.set(Consents.faithKey, false); mode = ContentMode.wellness.rawValue })
            }
            .presentationDetents([.large])
        }
    }
}

extension View {
    func faithModeConsent(deferUntilFaithTab: Bool = false) -> some View { modifier(FaithModeConsent(deferUntilFaithTab: deferUntilFaithTab)) }
}

/// Profile → Privacy → Consents (B6 v2): every switch, with "Delete these logs from this phone too?" when a wellness
/// area is turned off.
struct ConsentsView: View {
    @ObservedObject private var box = SealedKeyBox.box(Consents.storeKey)
    @State private var askDelete: ConsentArea?
    @State private var usage = UsageCounts.shared.enabled
    /// Bumped when an authorization is revoked, so the list redraws.
    @State private var revoked = 0

    var body: some View {
        let es = I18n.shared.spanish
        let _ = revoked
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                D(es ? "Tus consentimientos" : "Your consents").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                D(es ? "Todo lo que has permitido que HolySteps use y todo lo que has firmado. Desactivar un interruptor siempre es tan fácil como activarlo, y tiene efecto al momento en este teléfono."
                     : "Everything you've allowed HolySteps to use, and everything you've signed. Turning a switch off is always as easy as turning it on, and it takes effect right away on this phone.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(ConsentArea.allCases) { a in
                    row(a.name(spanish: es), key: a.key) { on in if !on { askDelete = a } }
                }
                if !TeenProfile.isTeen {
                    row(es ? "Modo Fe" : "Faith mode", key: Consents.faithKey) { on in
                        if !on { UserDefaults.hs.set(ContentMode.wellness.rawValue, forKey: ContentMode.key) }
                    }
                }
                row(es ? "Muro de Oración" : "Prayer Wall", key: Consents.prayerWallKey) { _ in }
                Toggle(isOn: Binding(get: { usage }, set: { usage = $0; UsageCounts.shared.enabled = $0 })) {
                    D(es ? "Conteos de uso" : "Usage counts").font(.hs(15)).foregroundStyle(HS.text)
                }
                .disabled(UsageCounts.excluded)
                if !TeenProfile.isTeen && !KidsMode.active {
                    Toggle(isOn: Binding(get: { AIConsent.smartFeaturesOn }, set: { on in
                        UserDefaults.hs.set(on, forKey: "aiFeaturesOn")
                        // Off revokes the AI authorizations; on asks to sign A5a at the first AI use.
                        if !on { AIAuthorization.chat.revoke(); AIAuthorization.journal.revoke() }
                    })) {
                        D(es ? "Chat con IA" : "AI Chat").font(.hs(15)).foregroundStyle(HS.text)
                    }
                    .disabled(!AIAccess.allowed)
                    T(AIConsent.providerLine).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    // My authorizations: each signed AI authorization, its date, and a way to revoke it.
                    D(es ? "Mis autorizaciones" : "My authorizations").font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.top, 6)
                    ForEach(AIAuthorization.allCases, id: \.rawValue) { a in
                        if a.valid {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    D(a.title(es)).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                                    D((es ? "Firmada el " : "Signed ") + FreeWeekStatus.longDate(Date(timeIntervalSince1970: Double(a.signedAt) / 1000), spanish: es))
                                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                                }
                                Spacer(minLength: 8)
                                Button(es ? "Revocar" : "Revoke") {
                                    a.revoke()
                                    if a == .chat { AIAuthorization.journal.revoke(); UserDefaults.hs.set(false, forKey: "aiFeaturesOn") }
                                    revoked += 1
                                }
                                .font(.hs(13, .semibold))
                            }
                        }
                    }
                    if !AIAuthorization.allCases.contains(where: \.valid) {
                        D(es ? "No has firmado ninguna autorización." : "You haven't signed any authorizations.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
            }
            .padding(20)
        }
        .background(HSBackground())
        .navigationTitle(es ? "Consentimientos" : "Consents")
        .alert(es ? "¿Borrar también estos registros de este teléfono?" : "Delete these logs from this phone too?",
               isPresented: Binding(get: { askDelete != nil }, set: { if !$0 { askDelete = nil } })) {
            Button(es ? "Borrar" : "Delete", role: .destructive) { if let a = askDelete { ConsentErase.erase(a) }; askDelete = nil }
            Button(es ? "Conservarlos y desactivar" : "Keep them, turn off", role: .cancel) { askDelete = nil }
        }
    }

    private func row(_ title: String, key: String, changed: @escaping (Bool) -> Void) -> some View {
        let rec = Consents.all[key]
        let es = I18n.shared.spanish
        return Toggle(isOn: Binding(get: { rec?.on == true }, set: { Consents.set(key, $0); changed($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                D(title).font(.hs(15)).foregroundStyle(HS.text)
                if let rec, rec.on { D((es ? "Permitido el " : "Allowed ") + rec.day).font(.hs(11)).foregroundStyle(HS.textMuted) }
            }
        }
    }
}

/// "Delete these logs from this phone too?" → Delete: the area's own records on this phone.
enum ConsentErase {
    static func keys(_ a: ConsentArea) -> [String] {
        switch a {
        case .cycle: return ["periodStarts", "periodDays", "periodConfirmedStarts", "periodLegacyStarts", "cycleSymptoms", "cycleFlow",
                             "signsBBT", "signsMucus", "signsLH", "signsSex", "cycleConditions", "cycleMood", "bcMethod", "bcStart", "severityLog"]
        case .pregnancy: return ["pregnancyDue", "pregnancyTests", "pregKicks", "pregContractions", "pregAppointments", "ppUsing", "ppChanges", "ppFlags", "ppChecks", "loss_since_v1"]
        case .mind: return ["checkIns", "checkupMoods", "checkupPhq2", "npMoods"]
        case .headache: return ["headaches"]
        default: return []
        }
    }
    static func erase(_ a: ConsentArea) {
        for k in keys(a) { UserDefaults.hs.removeObject(forKey: k) }
    }
}
