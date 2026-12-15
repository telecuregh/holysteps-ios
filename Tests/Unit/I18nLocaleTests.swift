import XCTest
@testable import HolySteps

final class I18nLocaleTests: XCTestCase {
    func testExplicitLocaleResolution() {
        XCTAssertEqual(I18n.resolve(.en, phoneLang: "it-IT"), "en")
        XCTAssertEqual(I18n.resolve(.de, phoneLang: "en-US"), "de")
        XCTAssertEqual(I18n.resolve(.es419, phoneLang: "en-US"), "es")
        XCTAssertEqual(I18n.resolve(.esES, phoneLang: "en-US"), "es-ES")
        XCTAssertEqual(I18n.resolve(.ptBR, phoneLang: "en-US"), "pt-BR")
        XCTAssertEqual(I18n.resolve(.fr, phoneLang: "en-US"), "fr")
        XCTAssertEqual(I18n.resolve(.fil, phoneLang: "en-US"), "fil")
        XCTAssertEqual(I18n.resolve(.it, phoneLang: "en-US"), "it")
    }

    func testAutomaticResolutionUnderstandsRegionsAndFilipinoAlias() {
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "es-MX"), "es")
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "es_ES"), "es-ES")
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "pt-BR"), "pt-BR")
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "tl-PH"), "fil")
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "it-IT"), "it")
        XCTAssertEqual(I18n.resolve(.system, phoneLang: "ja-JP"), "en")
    }

    func testAIReplyRuleCoversEveryTranslatedLocale() {
        XCTAssertEqual(I18n.aiReplyInstruction(for: "en"), "")
        for language in ["de", "es", "es-ES", "pt-BR", "fr", "fil", "it"] {
            let rule = I18n.aiReplyInstruction(for: language)
            XCTAssertTrue(rule.contains("Always reply in that language"), language)
            XCTAssertTrue(rule.contains("Scripture"), language)
        }
        XCTAssertTrue(I18n.aiReplyInstruction(for: "es-ES").contains("Spain"))
        XCTAssertTrue(I18n.aiReplyInstruction(for: "pt-BR").contains("Brazilian Portuguese"))
    }

    @MainActor func testOnlyBundledCertifiedPacksAreOffered() {
        let choices = I18n.shared.availableChoices
        for choice in [I18n.Choice.system, .en, .de, .es419, .esES, .it] {
            XCTAssertTrue(choices.contains(choice), "certified \(choice.rawValue) pack must be offered")
        }
        for choice in [I18n.Choice.ptBR, .fr, .fil] {
            XCTAssertFalse(choices.contains(choice), "uncertified \(choice.rawValue) pack must remain hidden")
        }
        XCTAssertFalse(choices.contains(.es), "legacy Spanish must not appear as a duplicate")
    }

    @MainActor func testFirstRunSuggestionUsesOnlyBundledCertifiedPacks() {
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "de-DE"), .de)
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "es-MX"), .es419)
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "es-ES"), .esES)
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "it-IT"), .it)
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "fr-FR"), .en)
        XCTAssertEqual(I18n.shared.suggestedChoice(phoneLang: "ja-JP"), .en)
    }
}
