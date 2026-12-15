import SwiftUI

private struct LanguageGateCopy {
    let title: String
    let detail: String
    let recommended: String
    let continueLabel: String

    static func forChoice(_ choice: I18n.Choice) -> LanguageGateCopy {
        switch choice {
        case .de:
            return .init(
                title: "Wähle deine Sprache",
                detail: "Einrichtung, Gesundheitsinformationen und Glaubensinhalte werden in dieser Sprache angezeigt. Du kannst sie später im Profil ändern.",
                recommended: "Für dein Gerät empfohlen",
                continueLabel: "Weiter"
            )
        case .es, .es419, .esES:
            return .init(
                title: "Elige tu idioma",
                detail: "La configuración, la orientación de salud y el contenido de fe aparecerán en este idioma. Puedes cambiarlo después en tu perfil.",
                recommended: "Recomendado para tu dispositivo",
                continueLabel: "Continuar"
            )
        case .it:
            return .init(
                title: "Scegli la tua lingua",
                detail: "La configurazione, le indicazioni sulla salute e i contenuti di fede saranno mostrati in questa lingua. Potrai cambiarla in seguito nel profilo.",
                recommended: "Consigliata per il tuo dispositivo",
                continueLabel: "Continua"
            )
        default:
            return .init(
                title: "Choose your language",
                detail: "Setup, wellness guidance, and faith content will use this language. You can change it later in Profile.",
                recommended: "Recommended for your device",
                continueLabel: "Continue"
            )
        }
    }
}

/// The first interactive screen on a fresh install. Nothing is saved until the person confirms the suggestion.
struct FirstRunLanguageView: View {
    let onContinue: (I18n.Choice) -> Void

    private let suggested: I18n.Choice
    private let choices: [I18n.Choice]
    @State private var selected: I18n.Choice

    init(onContinue: @escaping (I18n.Choice) -> Void) {
        let i18n = I18n.shared
        let suggested = i18n.suggestedChoice()
        self.onContinue = onContinue
        self.suggested = suggested
        self.choices = i18n.availableChoices.filter { $0 != .system && $0 != .es }
        _selected = State(initialValue: suggested)
    }

    var body: some View {
        let copy = LanguageGateCopy.forChoice(selected)
        ZStack {
            HSBackground().ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        D("👣").font(.scaled(46)).padding(.top, 36)
                        D("HolySteps").font(.hs(32, .light)).foregroundStyle(HS.text).padding(.top, 8)
                        HarmonyMark().padding(.top, 5)
                        Text(copy.title)
                            .font(.hs(29, .bold))
                            .foregroundStyle(HS.text)
                            .multilineTextAlignment(.center)
                            .padding(.top, 24)
                        Text(copy.detail)
                            .font(.hs(14))
                            .foregroundStyle(HS.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.top, 10)
                            .padding(.bottom, 22)

                        VStack(spacing: 10) {
                            ForEach(choices) { choice in languageRow(choice, copy: copy) }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 18)
                }

                Button { onContinue(selected) } label: {
                    Text(copy.continueLabel)
                        .font(.hs(16, .semibold))
                        .foregroundStyle(HS.onGold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(GoldSatin(shape: Capsule()))
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 14)
                .accessibilityIdentifier("confirmLanguage")
            }
        }
        .appScreen("language")
    }

    private func languageRow(_ choice: I18n.Choice, copy: LanguageGateCopy) -> some View {
        let isSelected = selected == choice
        return Button { withAnimation(.easeOut(duration: 0.18)) { selected = choice } } label: {
            HStack(spacing: 13) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.scaled(22, weight: .semibold))
                    .foregroundStyle(isSelected ? HS.gold : HS.textSubtle)
                Text(choice.label)
                    .font(.hs(16, .semibold))
                    .foregroundStyle(HS.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if choice == suggested {
                    Text(copy.recommended)
                        .font(.hs(10, .semibold))
                        .foregroundStyle(HS.gold)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 116, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(isSelected ? HS.gold.opacity(0.10) : HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isSelected ? HS.gold : HS.cardRim, lineWidth: isSelected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("language-\(choice.rawValue)")
    }
}
