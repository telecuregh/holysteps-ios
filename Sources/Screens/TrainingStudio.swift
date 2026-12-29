import SwiftUI
import WebKit

struct TrainingStudioView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = AccountStore.shared
    @State private var playing: GuidedRoutine?
    @State private var plans = false
    @State private var revision = 0

    private var library: [GuidedRoutine] {
        Coach.routines.filter { r in
            guard r.externalRoute == nil, r.id != "cramp_relief", r.id != "wake_stretch" else { return false }
            if let week = WorkoutSafety.pregnancyWeek { return WorkoutSafety.pregnancySafe(r, week: week) }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            TrainingContent(name: store.name, paid: account.canUse(.walkPlus), library: library,
                            retry: { revision += 1 }) { cmd in
                if cmd == "plans" { plans = true }
                else { playing = library.first { "routine:" + $0.id == cmd } }
            }
            .id(revision)
            .navigationTitle(tr("My training"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Done")) { dismiss() } }
        }
        .onChange(of: account.uid) { _ in dismiss() }
        .fullScreenCover(item: $playing, onDismiss: { revision += 1 }) { RoutinePlayerView(routine: $0) }
        .sheet(isPresented: $plans, onDismiss: { revision += 1 }) { PlansView(feature: .walkPlus) }
    }
}

enum TrainingStartup: Equatable {
    case loading, slow, ready, failed

    mutating func markSlow() {
        if self == .loading { self = .slow }
    }

    mutating func controlsRendered() {
        if self != .failed { self = .ready }
    }

    mutating func navigationFailed(_ error: Error) {
        let error = error as NSError
        // A cancelled request or a link blocked by our navigation policy isn't a startup failure.
        if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain" && error.code == 102 { return }
        if self != .ready { self = .failed }
    }
}

// Each revision owns a fresh web view and its own startup state.
private struct TrainingContent: View {
    let name: String
    let paid: Bool
    let library: [GuidedRoutine]
    let retry: () -> Void
    let open: (String) -> Void
    @State private var startup = TrainingStartup.loading

    var body: some View {
        TrainingPanel(name: name, paid: paid, library: library, open: open, startup: $startup)
            .allowsHitTesting(startup == .ready)
            .accessibilityHidden(startup != .ready)
            .overlay {
                if startup != .ready {
                    ZStack {
                        Color(uiColor: .systemBackground)
                        VStack(spacing: 16) {
                            if startup == .failed {
                                Text(tr("Training could not open."))
                            } else {
                                ProgressView().accessibilityHidden(true)
                                Text(tr("Loading…"))
                            }
                            if startup != .loading {
                                Button(tr("Try again"), action: retry)
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding()
                    }
                }
            }
            .task {
                do { try await Task.sleep(nanoseconds: 8_000_000_000) }
                catch { return }
                startup.markSlow()
            }
    }
}

private struct TrainingPanel: UIViewRepresentable {
    let name: String
    let paid: Bool
    let library: [GuidedRoutine]
    let open: (String) -> Void
    @Binding var startup: TrainingStartup

    // The local document can paint before optional resources finish loading, even offline.
    // Wait for a laid-out control instead of treating navigation completion as readiness.
    private static let readiness = """
    (() => {
        function visible(control) {
            const box = control.getBoundingClientRect();
            if (!box.width || !box.height || box.bottom <= 0 || box.top >= innerHeight ||
                box.right <= 0 || box.left >= innerWidth || control.disabled) return false;
            if (getComputedStyle(control).visibility !== 'visible') return false;
            for (let node = control; node; node = node.parentElement) {
                if (getComputedStyle(node).opacity === '0') return false;
            }
            return true;
        }
        function check() {
            const controls = document.querySelectorAll('button, [role="button"], a[href], input, [onclick], [tabindex="0"]');
            if (Array.from(controls).some(visible)) {
                requestAnimationFrame(() => window.webkit.messageHandlers.training.postMessage('trainingReady'));
            } else {
                setTimeout(check, 250);
            }
        }
        requestAnimationFrame(check);
    })();
    """

    @MainActor final class Handler: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let owner = AccountStore.shared.uid
        var key: String { "fitnessStudioV1." + (owner ?? "local") }
        var open: (String) -> Void
        @Binding var startup: TrainingStartup
        var navigation: WKNavigation?
        init(open: @escaping (String) -> Void, startup: Binding<TrainingStartup>) {
            self.open = open
            _startup = startup
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard let navigation, navigation === self.navigation else { return }
            startup.navigationFailed(error)
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard let navigation, navigation === self.navigation else { return }
            startup.navigationFailed(error)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            startup = .failed
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.scheme == "about" ? .allow : .cancel)
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, owner == AccountStore.shared.uid else { return }
            if message.body as? String == "trainingReady" {
                startup.controlsRendered()
                return
            }
            guard !TeenProfile.isTeen,
                  let json = message.body as? String,
                  let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return }
            if let pair = obj["pair"] as? [String:Any], let id = obj["id"] as? Int,
               let body = try? JSONSerialization.data(withJSONObject:pair), body.count <= 512,
               let url = URL(string:"https://holysteps.org/holysteps/api/workout-pair"), let web = message.webView {
                var request = URLRequest(url:url, timeoutInterval:12)
                request.httpMethod = "POST"
                request.httpShouldHandleCookies = false
                request.setValue("application/json", forHTTPHeaderField:"Content-Type")
                request.httpBody = body
                Task { @MainActor [weak self, weak web] in
                    var value = ""
                    if let (data,response) = try? await URLSession.shared.data(for:request),
                       let http = response as? HTTPURLResponse, [200,400].contains(http.statusCode) {
                        value = data.base64EncodedString()
                    }
                    guard let self, self.owner == AccountStore.shared.uid, !TeenProfile.isTeen else { return }
                    _ = try? await web?.evaluateJavaScript("window.trainingSaved(\(id),'\(value)')")
                }
                return
            }
            if let part = obj["part"] as? Int, (0..<10).contains(part), let id = obj["id"] as? Int {
                let offset = part * 262144
                var value = ""
                if let url = Bundle.main.url(forResource: "hsfood", withExtension: "bin"),
                   let weights = try? Data(contentsOf: url, options: .mappedIfSafe), weights.count == 2467884 {
                    value = weights.subdata(in: offset..<min(weights.count, offset + 262144)).base64EncodedString()
                }
                message.webView?.evaluateJavaScript("window.trainingSaved(\(id),'\(value)')")
                return
            }
            if let bucket = obj["bucket"] as? Int, (0...255).contains(bucket), let id = obj["id"] as? Int {
                let url = Bundle.main.url(forResource: "usda\(bucket)", withExtension: "bin")
                let encoded = url.flatMap { try? Data(contentsOf: $0) }?.base64EncodedString() ?? ""
                message.webView?.evaluateJavaScript("window.trainingSaved(\(id),'\(encoded)')")
                return
            }
            if obj["cmd"] as? String == "scanFood", let web = message.webView {
                var parent = web.window?.rootViewController
                while let presented = parent?.presentedViewController { parent = presented }
                let sheet = QRScanSheet(deniedHint: "Allow the camera in Settings or type the barcode.", linkCodes: false, products: true, onFound: { [weak web, weak parent] value in
                    parent?.dismiss(animated: true)
                    guard (8...14).contains(value.count), value.utf8.allSatisfy({ (48...57).contains($0) }) else { return }
                    web?.evaluateJavaScript("window.foodScanned('\(value)')")
                })
                parent?.present(UIHostingController(rootView: sheet), animated: true)
                return
            }
            if let cmd = obj["cmd"] as? String { open(cmd); return }
            guard let id = obj["id"] as? Int, let raw = obj["raw"] as? String, raw.utf8.count <= 380000 else { return }
            UserDefaults.hs.set(raw, forKey: key)
            let ok = UserDefaults.hs.string(forKey: key) == raw
            message.webView?.evaluateJavaScript("window.trainingSaved(\(id),\(ok))")
        }
    }
    func makeCoordinator() -> Handler { Handler(open: open, startup: $startup) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "training")
        config.userContentController.addUserScript(WKUserScript(source: Self.readiness,
                                                               injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        let items: [[String: Any]] = library.map { r in
            ["id": r.id, "title": r.title, "summary": r.summary, "minutes": r.minutes,
             "equipment": r.equipment, "kind": r.kind.uppercased(),
             "gentle": r.zones.contains { ["low", "recover"].contains($0.lowercased()) }]
        }
        let result = UserDefaults.hs.dictionary(forKey: context.coordinator.key + ".result")
        let body = BodyEnergy.todayAdjust
        let mode = body.rest ? "rest" : (body.multiplier < 1 ? "light" : "normal")
        let data: [String: Any] = ["readinessDay": AppStore.dayKey(), "readiness": mode, "completed": [result].compactMap { $0 }, "library": items, "name": name, "paid": paid,
            "raw": UserDefaults.hs.string(forKey: context.coordinator.key) ?? ""]
        guard let url = Bundle.main.url(forResource: "FitnessStudio", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8),
              JSONSerialization.isValidJSONObject(data),
              let payload = try? JSONSerialization.data(withJSONObject: data),
              let navigation = web.loadHTMLString(html.replacingOccurrences(of: "__BOOT__", with: payload.base64EncodedString()), baseURL: nil) else {
            Task { @MainActor in startup = .failed }
            return web
        }
        context.coordinator.navigation = navigation
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) { context.coordinator.open = open }
    static func dismantleUIView(_ web: WKWebView, coordinator: Handler) {
        web.navigationDelegate = nil
        coordinator.navigation = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName: "training")
        web.stopLoading()
    }
}
