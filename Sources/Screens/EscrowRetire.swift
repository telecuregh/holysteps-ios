import SwiftUI

/// Recovery email is ending (Recovery.swift, Dec 9 2026): someone who had it sees their recovery code once, confirms
/// they saved it, and only then HolySteps deletes its copy. Shown once after launch (it can be put off with "Later";
/// Backup & restore and Account keep the card until it's done). The server deletes any copy left after 60 days.
struct EscrowRetireSheet: View {
    var onDone: () -> Void
    @State private var code = Backup.code ?? ""
    @State private var saved = false
    @State private var busy = false
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Save your recovery code").font(.hs(22, .bold)).foregroundStyle(HS.text)
                    T("HolySteps is ending recovery email so that nobody but you can open your backup, not even us. We'll delete the copy of your recovery code we kept for your email.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    T("From now on, only this code opens your backup. Write it down or save it in your password manager before you continue.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    GlassCard(warm: true) {
                        VStack(spacing: 10) {
                            D(Backup.grouped(code)).font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .foregroundStyle(HS.text).textSelection(.enabled).multilineTextAlignment(.center)
                                .accessibilityIdentifier("escrow-code")
                            Button(copied ? tr("Copied") : tr("Copy code")) {
                                UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: Backup.grouped(code)]],
                                                              options: [.expirationDate: Date().addingTimeInterval(300), .localOnly: true])
                                copied = true
                            }.buttonStyle(.bordered)
                        }.frame(maxWidth: .infinity)
                    }
                    Toggle(isOn: $saved) {
                        T("I saved my recovery code somewhere safe").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    }.toggleStyle(.switch).tint(HS.gold).accessibilityIdentifier("escrow-saved")
                    if let error { D(error).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                    GoldButton(title: busy ? "Deleting HolySteps' copy…" : "Done: delete HolySteps' copy") { finish() }
                        .disabled(!saved || busy).opacity(saved ? 1 : 0.5)
                    Button(tr("Later")) { onDone() }.buttonStyle(.bordered).frame(maxWidth: .infinity)
                    T("If you don't do this, HolySteps deletes its copy within 60 days anyway. Your backup keeps working with your code.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
        .onAppear {
            // The code was shown on this phone: the one condition for the server's copy to go.
            if !code.isEmpty { UserDefaults.standard.set(Double(Date().timeIntervalSince1970 * 1000), forKey: Recovery.codeShownKey) }
        }
    }

    private func finish() {
        busy = true; error = nil
        Task {
            if let e = await Recovery.retireEscrow() { error = tr(e) } else { onDone() }
            busy = false
        }
    }
}

/// The card in Backup & restore and Account while the old recovery email is still on this phone.
struct EscrowRetireCard: View {
    @State private var open = false
    var onChange: () -> Void = {}

    var body: some View {
        if Recovery.needsRetire, Backup.code != nil {
            GlassCard(glow: HS.readable(0xF59E0B)) {
                VStack(alignment: .leading, spacing: 8) {
                    T("Recovery email is ending").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    T("Save your recovery code, then we'll delete the copy HolySteps kept. After that only your code can open your backup.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    GoldButton(title: "Show my recovery code") { open = true }
                }
            }
            .sheet(isPresented: $open, onDismiss: onChange) { EscrowRetireSheet { open = false } }
        }
    }
}

/// Shows EscrowRetireSheet once per launch to someone who still has a recovery email on this phone.
struct EscrowRetirePrompt: ViewModifier {
    @State private var show = false
    private static var shownThisLaunch = false

    func body(content: Content) -> some View {
        content
            .task {
                guard !Self.shownThisLaunch, Recovery.needsRetire, Backup.code != nil else { return }
                Self.shownThisLaunch = true
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                show = true
            }
            .sheet(isPresented: $show) { EscrowRetireSheet { show = false } }
    }
}

extension View {
    func escrowRetirePrompt() -> some View { modifier(EscrowRetirePrompt()) }
}
