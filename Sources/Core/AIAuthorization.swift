import SwiftUI

/// The AI authorizations (texts/IN-APP-STRINGS.md A5a `auth.ai.chat.v3` and A5b `auth.ai.journal.v3`): no provider
/// name, no retention period, no country. Signed with the person's name or initials, kept on this phone (sealed) for a
/// year; then the app asks again. Earlier consents (v1/v2 "Allow") don't count: the first AI use asks for this one.
enum AIAuthorization: String, CaseIterable {
    case chat = "auth.ai.chat.v3"
    case journal = "auth.ai.journal.v3"

    static let yearMs: Int64 = 365 * 86_400_000

    /// Signed and not past its end.
    var valid: Bool { Self.valid(UserDefaults.hs.dictionary(forKey: rawValue), now: PlanClock.nowMs()) }

    /// Pure (tested).
    static func valid(_ record: [String: Any]?, now: Int64) -> Bool {
        guard let r = record, !RJ.str(r["sig"]).trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return RJ.long(r["exp"]) > now
    }

    func sign(_ signature: String, now: Int64 = PlanClock.nowMs()) {
        UserDefaults.hs.set(["sig": String(signature.prefix(80)), "at": NSNumber(value: now), "exp": NSNumber(value: now + Self.yearMs)], forKey: rawValue)
    }
    func revoke() { UserDefaults.hs.removeObject(forKey: rawValue) }

    var signedAt: Int64 { RJ.long(UserDefaults.hs.dictionary(forKey: rawValue)?["at"]) }

    // MARK: Texts (EN + es, word for word from IN-APP-STRINGS.md)

    func title(_ es: Bool) -> String {
        switch self {
        case .chat: return es ? "Autorización para enviar tus mensajes del chat a nuestro proveedor de servicios de IA"
                              : "Authorization to send your chat messages to our AI service provider"
        case .journal: return es ? "Autorización para enviar entradas del diario a nuestro proveedor de servicios de IA para reflexiones"
                                 : "Authorization to send journal entries to our AI service provider for reflections"
        }
    }

    static func intro(_ es: Bool) -> String {
        es ? "El Chat con IA es un sistema de IA, no una persona, un pastor, un consejero ni un médico. Sus respuestas pueden tener errores. Es para personas adultas de 18 años o más con un plan de pago."
           : "AI Chat is an AI system, not a person, a pastor, a counselor or a doctor. Its answers can be wrong. It is for adults 18 and older with a paid plan."
    }

    /// (label, text) rows, in order. `expiry` is the end date in words.
    func rows(_ es: Bool, expiry: String) -> [(String, String)] {
        let shares = (es ? "Quién los comparte:" : "Who shares it:", "AMDAN HOLDINGS LLC (HolySteps).")
        let receives = (es ? "Quién los recibe:" : "Who receives it:",
                        es ? "nuestro proveedor de servicios de IA, que genera las respuestas. Tu mensaje pasa por nuestro servidor, y HolySteps no guarda ninguna copia."
                           : "our AI service provider, which generates the answers. Your message passes through our server, and HolySteps doesn't keep a copy.")
        let used = (es ? "Cómo se puede usar:" : "How it may be used:",
                    es ? "para generar la respuesta. El proveedor puede guardar tus mensajes durante un tiempo limitado, según sus condiciones, para vigilar el abuso de su servicio. Tu historial de chat se queda en tu teléfono."
                       : "to generate the answer. The provider may keep your messages for a limited time under its terms, to monitor for abuse of its service. Your chat history stays on your phone.")
        switch self {
        case .chat:
            return [shares, receives,
                    (es ? "Qué se envía:" : "What is sent:",
                     es ? "solo las palabras que escribes en el Chat con IA y las respuestas recientes del mismo chat. Antes quitamos correos, números de teléfono y enlaces, y nunca enviamos tu nombre, tu perfil, tus registros, tus pasos, los datos de tu reloj o anillo ni tu ubicación. No escribas detalles sobre tus periodos, fertilidad, embarazo o vida sexual. HolySteps bloquea los mensajes que parezcan tratar de eso."
                        : "only the words you type in AI Chat and the recent replies in the same chat. We remove email addresses, phone numbers and links first, and we never send your name, profile, logs, steps, wearable data or location. Don't type details about your periods, fertility, pregnancy or sex life. HolySteps blocks messages that look like they do."),
                    used,
                    (es ? "Termina:" : "Ends:", es ? "el \(expiry) (un año a partir de hoy). Después, el Chat con IA te lo vuelve a preguntar." : "\(expiry) (one year from today). Then AI Chat asks you again."),
                    (es ? "Tus derechos:" : "Your rights:",
                     es ? "No tienes que firmar esto para usar HolySteps. Puedes revocarla cuando quieras en Perfil → Privacidad → Mis autorizaciones. Los mensajes ya enviados no se pueden recuperar. Tienes derecho a una copia de esta autorización."
                        : "You don't have to sign this to use HolySteps. You can revoke it at any time in Profile → Privacy → My authorizations. Messages already sent can't be called back. You have the right to a copy of this authorization.")]
        case .journal:
            return [shares, receives,
                    (es ? "Qué se envía:" : "What is sent:",
                     es ? "el texto de cada entrada que guardes, solo del diario de Fe o de Bienestar, para que nuestro proveedor de servicios de IA escriba una breve reflexión. Nunca se envían las entradas de las áreas de Ciclo, Embarazo, Posparto y Cuerpo y energía, las entradas de oración ni Freedom. HolySteps también omite cualquier entrada que parezca tratar de tu ciclo, fertilidad, embarazo o vida sexual, y te avisa."
                        : "the text of each journal entry you save, from the Faith or Wellness journal only, so our AI service provider can write a short reflection. Entries from the Cycle, Pregnancy, Postpartum and Body & energy areas, prayer entries and Freedom are never sent. HolySteps also skips any entry that looks like it's about your cycle, fertility, pregnancy or sex life, and tells you it did."),
                    used,
                    (es ? "Termina:" : "Ends:", es ? "el \(expiry) (un año a partir de hoy)." : "\(expiry) (one year from today)."),
                    (es ? "Tus derechos:" : "Your rights:",
                     es ? "No tienes que firmar esto para usar el diario. Puedes revocarla cuando quieras en Perfil → Privacidad → Mis autorizaciones. Tienes derecho a una copia de esta autorización."
                        : "You don't have to sign this to use the journal. You can revoke it at any time in Profile → Privacy → My authorizations. You have the right to a copy of this authorization.")]
        }
    }

    static func signPrompt(_ es: Bool) -> String { es ? "Escribe tu nombre o iniciales para firmar:" : "Type your name or initials to sign:" }
    static func dateLabel(_ es: Bool) -> String { es ? "Fecha:" : "Date:" }
    static func signButton(_ es: Bool) -> String { es ? "Firmar autorización" : "Sign authorization" }
    static func notNow(_ es: Bool) -> String { es ? "Ahora no" : "Not now" }
}

/// The authorization form: the text, a signature line with today's date, Sign and Not now.
struct AIAuthorizationForm: View {
    let kind: AIAuthorization
    var onSigned: () -> Void
    var onCancel: () -> Void
    @State private var signature = ""

    var body: some View {
        let es = I18n.shared.spanish
        let now = Date(timeIntervalSince1970: Double(PlanClock.nowMs()) / 1000)
        let end = now.addingTimeInterval(365 * 86_400)
        VStack(alignment: .leading, spacing: 12) {
            D(kind.title(es)).font(.hs(20, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            if kind == .chat {
                D(AIAuthorization.intro(es)).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(kind.rows(es, expiry: FreeWeekStatus.longDate(end, spanish: es)).enumerated()), id: \.offset) { _, row in
                (Text(row.0).bold() + Text(" " + row.1)).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            }
            D(AIAuthorization.signPrompt(es)).font(.hs(13, .semibold)).foregroundStyle(HS.text)
            TextField("", text: $signature).textFieldStyle(.roundedBorder).textContentType(.name).accessibilityLabel(AIAuthorization.signPrompt(es))
            D(AIAuthorization.dateLabel(es) + " " + FreeWeekStatus.longDate(now, spanish: es)).font(.hs(12)).foregroundStyle(HS.textMuted)
            GoldButton(title: AIAuthorization.signButton(es)) {
                kind.sign(signature); onSigned()
            }
            .disabled(signature.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(action: onCancel) {
                D(AIAuthorization.notNow(es)).font(.hs(14)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
        }
    }
}
