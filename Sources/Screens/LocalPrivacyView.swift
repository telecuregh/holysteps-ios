import SwiftUI

/// Profile → Privacy & security (local-only; texts from audit/local-only/texts/IN-APP-STRINGS.md §§1-10).
struct LocalPrivacyView: View {
    @Environment(\.openURL) private var openURL
    @State private var crashOn = CrashReports.optedIn
    @State private var waiting = CrashReports.waiting
    @State private var showSent = false

    var body: some View {
        let es = I18n.shared.spanish
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    D(es ? "Privacidad y seguridad" : "Privacy & security").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    D(es ? "Tus registros están en este teléfono, cifrados con claves que no salen de aquí, y nuestros servidores no los guardan. HolySteps crea una cuenta anónima para este teléfono que solo guarda tus planes, los códigos que canjeas y algunos ajustes. Los mensajes de grupo tienen cifrado de extremo a extremo; el Muro de Oración es público."
                         : "Your logs are on this phone, encrypted with keys that stay here, and our servers don't keep them. HolySteps makes an anonymous account for this phone that holds only your plans, the codes you redeem and a few settings. Group messages are end-to-end encrypted; Prayer Wall posts are public.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    HStack {
                        Button(es ? "Política de privacidad" : "Privacy Policy") { openURL(URL(string: AppLinks.site + "/privacy")!) }
                        Button(es ? "Política de privacidad de datos de salud del consumidor" : "Consumer Health Data Privacy Policy") {
                            openURL(URL(string: AppLinks.site + "/privacy#consumer-health-data")!)
                        }
                    }
                    .font(.hs(13))

                    GlassCard { AppLockToggle() }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            UsageCountsToggle()
                            // Only while the server has "Screens and features I use" on (and for an adult with counts on).
                            LinkedUsageToggle()
                            Button(es ? "Qué se envía" : "What's sent") { showSent.toggle() }.font(.hs(13))
                            if showSent {
                                D(es ? "Una vez al día: versión de la app, la versión principal del sistema, el país de la tienda o la región del teléfono, si tienes un plan, y cuántas veces abriste las funciones principales ese día. Nunca se envía: ningún identificador, nada de lo que escribes o registras, tus áreas de bienestar ni tu ubicación."
                                     : "Once a day: the app version, the system's major version, the store country or the phone's region, whether you have a plan, and how often the main features were opened that day. Never sent: any ID, anything you write or log, your wellness areas, your location.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }

                    if !KidsMode.active {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(isOn: Binding(get: { crashOn }, set: { crashOn = $0; CrashReports.optedIn = $0 })) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        D(es ? "Enviar informes de fallos" : "Send crash reports").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                        D(es ? "La versión de la app, el modelo del teléfono, la versión del sistema y en qué parte de la app ocurrió. Sin identificador ni ninguno de tus registros."
                                             : "The app version, phone model, system version and where in the app it happened. No ID and none of your logs.")
                                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                                    }
                                }
                                if waiting > 0 && !crashOn {
                                    D(es ? "\(waiting) informes esperan en este teléfono." : "\(waiting) reports are waiting on this phone.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                    HStack {
                                        Button(es ? "Enviar este informe" : "Send this report") { CrashReports.sendNow(); waiting = 0 }
                                        Button(es ? "No enviar" : "Don't send", role: .destructive) { CrashReports.deleteWaiting(); waiting = 0 }
                                    }
                                    .font(.hs(13))
                                }
                            }
                        }
                    }

                    if !TeenProfile.isTeen && !KidsMode.active {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                D(es ? "Las notificaciones de grupo solo dicen \"Hay algo nuevo en tu grupo\": nunca quién escribió ni qué."
                                     : "Group notifications say only \"New in your group\": never who wrote or what.")
                                    .font(.hs(13)).foregroundStyle(HS.text)
                                D(es ? "Los mensajes llegan cuando HolySteps se abre o revisa en segundo plano, lo que puede tardar un poco."
                                     : "Messages arrive when HolySteps opens or checks in the background, which can take a while.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }

                    NavigationLink { ConsentsView() } label: {
                        GlassCard { D(es ? "Consentimientos" : "Consents").font(.hs(15, .semibold)).foregroundStyle(HS.text).frame(maxWidth: .infinity, alignment: .leading) }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            D(es ? "Tu plan del App Store se verifica en este teléfono con Apple, y HolySteps no guarda ningún registro de esa compra. Los planes de un código, un regalo o nuestro equipo de soporte se guardan en tu cuenta de HolySteps."
                                 : "Your App Store plan is checked on this phone with Apple, and HolySteps keeps no record of that purchase. Plans from a code, a gift or our support team are kept on your HolySteps account.")
                                .font(.hs(13)).foregroundStyle(HS.text)
                            D(es ? "¿Teléfono nuevo? Toca Restaurar compras con el mismo Apple ID, o restaura tu archivo de copia. No podemos buscar planes por nombre ni correo."
                                 : "New phone? Tap Restore Purchases while signed in with the same Apple ID, or restore your backup file. We can't look up plans by name or email.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            D(SealedKeys.secureEnclaveWrapped
                              ? (es ? "Las claves de tus datos están protegidas por el Secure Enclave de este iPhone." : "Your data keys are protected by this iPhone's Secure Enclave.")
                              : (es ? "Las claves de tus datos están en el llavero de este iPhone, solo en este dispositivo." : "Your data keys are in this iPhone's Keychain, on this device only."))
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle(es ? "Privacidad" : "Privacy")
        .onAppear { waiting = CrashReports.waiting }
    }
}

/// Profile → About → Imprint (legal notice; "Impressum" in German, DDG § 5). The address, title, fast contact and
/// registration number are the owner's to fill in (PRIVACY-POLICY.md §16).
struct ImprintView: View {
    static let lines: [String] = [
        "AMDAN HOLDINGS LLC",
        "{STREET ADDRESS}",
        "Springfield, MA {ZIP}",
        "United States",
    ]

    var body: some View {
        let es = I18n.shared.spanish
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    T("Imprint").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    ForEach(Self.lines, id: \.self) { D($0).font(.hs(15)).foregroundStyle(HS.text) }
                    D(es ? "Representada por: Samuel Amoah Danquah, {CARGO}" : "Represented by: Samuel Amoah Danquah, {TITLE}").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    D(es ? "Correo: support@holysteps.org (preguntas de privacidad: asunto \"Privacidad\")"
                         : "Email: support@holysteps.org (privacy questions: subject \"Privacy\")").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    D(es ? "Contacto rápido: {TELÉFONO O FORMULARIO}" : "Fast contact: {PHONE OR CONTACT FORM}").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    D(es ? "Registro: Secretaría de la Mancomunidad de Massachusetts, n.º {NÚMERO}"
                         : "Business registration: Massachusetts Secretary of the Commonwealth, ID {NUMBER}").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    D(es ? "Responsable del contenido: Samuel Amoah Danquah, dirección arriba."
                         : "Responsible for content: Samuel Amoah Danquah, address above.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                }
                .padding(20)
            }
        }
        .navigationTitle(tr("Imprint"))
    }
}

/// "Invite a friend": a plain link to HolySteps (referral rewards needed accounts and are paused, contract C15).
struct InviteFriendView: View {
    var body: some View {
        let es = I18n.shared.spanish
        ZStack {
            HSBackground()
            VStack(alignment: .leading, spacing: 14) {
                D(es ? "Invita a alguien" : "Invite a friend").font(.hs(24, .bold)).foregroundStyle(HS.text)
                D(es ? "Comparte HolySteps con alguien que quieras. El enlace no lleva nada sobre ti."
                     : "Share HolySteps with someone you care about. The link carries nothing about you.")
                    .font(.hs(14)).foregroundStyle(HS.textSecondary)
                ShareLink(item: URL(string: AppLinks.site + "/get")!) {
                    D(es ? "Compartir HolySteps" : "Share HolySteps").font(.hs(16, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding(20)
        }
    }
}
