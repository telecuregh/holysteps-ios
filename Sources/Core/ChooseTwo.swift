import Foundation

/// Choose 2: any two of Faith, Fitness, Cycle and Wellness in one App Store subscription ($6.00 a month or $39.99 a year).
/// The pair is bound two ways, both matching the server (src/chooseTwo.ts, src/localOnly/subVerifyCore.ts):
///   1. Before the App Store sheet opens, POST /holysteps/api/plans/choose-two {"plans":[a,b]} records the pair for a
///      signed-in person (it needs a bearer token). This phone keeps no HolySteps account, so there is normally no token and
///      this step is skipped; if a token exists the call must succeed or the purchase doesn't start.
///   2. After the purchase, the signed transaction goes to POST /holysteps/api/v2/sub/apple with {"jws", "pair"}
///      (EntPass.body), and the server binds exactly those two plans.
enum ChooseTwo {
    static let url = URL(string: AppLinks.site + "/holysteps/api/plans/choose-two")!
    static let monthlyItem = "choose2_monthly", yearlyItem = "choose2_yearly"
    static let monthlyPrice = 6.00, yearlyPrice = 39.99

    /// Pure (tested): exactly two different known plans, in the catalog order the server uses.
    static func validPair(_ plans: Set<Plan>) -> [String]? {
        guard plans.count == 2 else { return nil }
        return Plan.allCases.filter { plans.contains($0) }.map(\.rawValue)
    }

    /// Pure (tested): the request body.
    static func body(_ pair: [String]) -> [String: Any] { ["plans": pair] }

    enum Reservation: Equatable { case recorded, noAccount, refused(String) }

    /// Pure (tested): what a server answer means. 200 with ok = recorded; anything else stops the purchase.
    static func reservation(code: Int, json: [String: Any]?) -> Reservation {
        if code == 200, json?["ok"] as? Bool == true { return .recorded }
        let message = (json?["error"] as? String) ?? tr("Couldn't save those two plans. Try again in a moment.")
        return .refused(message)
    }

    /// Records the pair before the purchase. No sign-in on this phone: nothing to record, the pair travels with the
    /// signed transaction instead. With a sign-in the server must say ok.
    static func reserve(_ pair: [String]) async -> Reservation {
        guard let token = await AccountStore.shared.token() else { return .noAccount }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body(pair))
        guard let (data, resp) = try? await URLSession(configuration: .ephemeral).data(for: r) else {
            return .refused(tr("Couldn't save those two plans. Try again in a moment."))
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return reservation(code: code, json: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }
}
