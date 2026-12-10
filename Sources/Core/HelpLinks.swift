import Foundation

/// Where to get help (Profile › Help › Get help): the help center on the website and an email to support, the same
/// address the website, the Terms and the server's messages use. HolySteps has no phone line, so nothing here offers a
/// call or a number. The email is filled in with the app's version and the kind of iPhone only: no account, name,
/// username or anything the person logged.
enum HelpLinks {
    static let supportEmail = "support@holysteps.org"
    static let helpCenter = URL(string: "https://holysteps.org/support")!

    /// The kind of phone in words when it's known ("iPhone 15 Pro"), else its model identifier ("iPhone16,1").
    static func phoneType(machine: String) -> String { AppTelemetry.friendlyName(machine) ?? machine }

    /// mailto:support@holysteps.org with a subject, and two blank lines to write in above the version and phone.
    static func emailURL(appVersion: String, phone: String, spanish: Bool) -> URL {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = supportEmail
        let subject = spanish ? "Ayuda con HolySteps" : "HolySteps help"
        let footer = (spanish ? "Versión de la app: " : "App version: ") + appVersion + "\n" + (spanish ? "Teléfono: " : "Phone: ") + phone
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: "\n\n\n" + footer)]
        return c.url ?? URL(string: "mailto:" + supportEmail)!
    }

    /// This phone's email to support.
    static var email: URL {
        emailURL(appVersion: AppTelemetry.versionMark, phone: phoneType(machine: AppTelemetry.machine), spanish: I18n.shared.spanish)
    }
}
