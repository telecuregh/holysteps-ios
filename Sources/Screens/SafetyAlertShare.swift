import SwiftUI
import MessageUI
import CoreLocation

/// Walk Safety alerts through the person's own Messages app (owner decision 5: no push). After an SOS the walker's
/// Messages opens with the alert and a map link already written; they pick who gets it and tap Send. Nothing goes
/// through HolySteps' server. Without Messages (an iPad, no SIM) the share sheet opens instead.
@MainActor
enum SafetyAlertShare {
    /// Pure (tested): the message text.
    nonisolated static func text(kind: String, name: String, lat: Double?, lng: Double?, spanish: Bool) -> String {
        let who = name.isEmpty ? (spanish ? "Yo" : "Me") : name
        var t: String
        switch kind {
        case "SOS": t = spanish ? "SOS de \(who): necesito ayuda." : "SOS from \(who): I need help."
        case "OVERDUE": t = spanish ? "\(who) no ha confirmado que está bien." : "\(who) hasn't checked in."
        default: t = spanish ? "Alerta de \(who)." : "Alert from \(who)."
        }
        if let lat, let lng {
            t += (spanish ? " Dónde estoy: " : " Where I am: ") + String(format: "https://maps.apple.com/?ll=%.5f,%.5f", lat, lng)
        }
        return t
    }

    static func present(kind: String, name: String, location: CLLocation?) {
        let body = text(kind: kind, name: name, lat: location?.coordinate.latitude, lng: location?.coordinate.longitude, spanish: I18n.shared.spanish)
        guard let top = topController() else { return }
        if MFMessageComposeViewController.canSendText() {
            let vc = MFMessageComposeViewController()
            vc.body = body
            vc.messageComposeDelegate = Delegate.shared
            top.present(vc, animated: true)
        } else {
            let share = UIActivityViewController(activityItems: [body], applicationActivities: nil)
            if let popover = share.popoverPresentationController {
                popover.sourceView = top.view
                let bounds = top.view.bounds
                popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
                popover.permittedArrowDirections = []
            }
            top.present(share, animated: true)
        }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController { top = p }
        return top
    }

    final class Delegate: NSObject, MFMessageComposeViewControllerDelegate {
        static let shared = Delegate()
        func messageComposeViewController(_ c: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            c.dismiss(animated: true)
        }
    }
}
