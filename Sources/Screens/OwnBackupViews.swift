import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The screens of the person's own backup (OwnBackup.swift, OWN-BACKUP-CONTRACT 2-4): the folder picker, the
/// "a backup is already here" choice, restoring from a file, Settings' Backup screen and the one-time sheet.
enum OwnBackupCopy {
    static let switchTitle = "Back up automatically to this phone and my cloud"
    static let switchDetail = "HolySteps saves a sealed backup file in a folder you choose in Files, on this iPhone or in your cloud. Only your recovery code opens it. Account sync is managed below."
    static let screenTitle = "Backup"
    static let intro = "Your backup is a sealed file, HolySteps-backup.hsb, in a folder you choose. It's updated by itself after changes, at most once an hour, and when you leave the app. Your basic profile and Bible progress sync in encrypted form when signed in."
    static let chooseFolder = "Choose a folder"
    static let changeFolder = "Change folder"
    static let chooseAgain = "Choose folder again"
    static let lostLine = "HolySteps can't reach your backup folder anymore. Choose the folder again."
    static let noFolderLine = "Choose where your backup file goes. You can pick On My iPhone or a cloud folder you use."
    static let folderLine = "Folder: {0}"
    static let restoreFile = "Restore from a file"
    static let restoreFileDetail = "Pick a HolySteps backup file (.hsb) and enter its recovery code. This replaces what HolySteps has on this iPhone with the backup."
    static let serverRestore = "Restore an older backup from the HolySteps server"
    static let codeNote = "Write your recovery code down and keep it away from this phone. It's the only way to open your backup file. We can't recover it for you."
    static let foundTitle = "There's already a HolySteps backup in this folder"
    static let foundBody = "Restore it to this iPhone, or replace it with what's on this iPhone now."
    static let folderFailed = "HolySteps couldn't keep that folder. Try another one."
    static let introTitle = "Keep your own backup"
    static let introBody = "HolySteps no longer keeps backups on its server. Your backup is now a sealed file in a folder you choose, on this iPhone or in your cloud. Only your recovery code opens it."
    static let cloudHint = "To keep a copy in your cloud too, pick a folder in a cloud drive such as iCloud Drive or Google Drive."
    static let phoneOnlyLine = "This folder is On My iPhone, so this copy stays only on this phone."
    static let onMyIPhone = "On My iPhone"
    static let cloudDrive = "A cloud drive"

    /// "iCloud Drive", the cloud drive's own name, "A cloud drive" or "On My iPhone" (nil before a folder is chosen).
    static func place(kind: String?, provider: String?) -> String? {
        switch kind ?? "" {
        case "icloud": return "iCloud Drive"
        case "cloud": return provider ?? cloudDrive
        case "phone": return onMyIPhone
        default: return nil
        }
    }
    static let offLine = "Automatic backup is off. Your backup files stay where they are, and your recovery code still opens them."
}

/// The system's folder picker (Files). The URL it gives is security-scoped: OwnBackup keeps a bookmark to it.
struct FolderPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void
    var onCancel: () -> Void = {}

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        p.allowsMultipleSelection = false
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) { self.onPick = onPick; self.onCancel = onCancel }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let u = urls.first { onPick(u) } else { onCancel() }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}

/// A backup file read from Files, to restore.
struct OwnBackupFile: Identifiable {
    let id = UUID()
    let data: Data
}

/// Picking the folder: keeps it, and writes the first backup there. When the folder already holds a backup file (a
/// new phone, a reinstall, another phone), it asks first: restore it, or replace it with this iPhone's data.
struct OwnBackupFolderFlow: ViewModifier {
    @Binding var picking: Bool
    /// The folder was kept (true) or couldn't be (false); a backup is on its way.
    var onDone: (Bool) -> Void = { _ in }
    @State private var found: (url: URL, file: OwnBackupFile)?
    @State private var restoring: OwnBackupFile?
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $picking) {
                FolderPicker(onPick: { url in picking = false; picked(url) }, onCancel: { picking = false })
                    .ignoresSafeArea()
            }
            .alert(tr(OwnBackupCopy.foundTitle), isPresented: foundShown) {
                Button(tr("Restore it")) { restoreFound() }
                Button(tr("Replace it"), role: .destructive) { replaceFound() }
                Button(tr("Cancel"), role: .cancel) { found = nil }
            } message: { Text(tr(OwnBackupCopy.foundBody)) }
            .alert(tr(OwnBackupCopy.folderFailed), isPresented: $failed) {
                Button(tr("OK"), role: .cancel) {}
            }
            .sheet(item: $restoring) { f in RestoreFileSheet(file: f.data) { restoring = nil } }
    }

    private var foundShown: Binding<Bool> {
        Binding(get: { found != nil }, set: { if !$0 { found = nil } })
    }

    private func picked(_ url: URL) {
        // The folder already in use: nothing to ask.
        let same = OwnBackup.resolveFolder()?.standardizedFileURL.path == url.standardizedFileURL.path
        if !same, let data = OwnBackup.existingFile(in: url) {
            found = (url, OwnBackupFile(data: data))
            return
        }
        keep(url)
    }

    private func keep(_ url: URL) {
        guard OwnBackup.setFolder(url) else { failed = true; onDone(false); return }
        Task { _ = await Backup.backUpNow(); onDone(true) }
    }

    private func restoreFound() {
        guard let f = found else { return }
        found = nil
        // Backups go on to this folder after the restore.
        if OwnBackup.setFolder(f.url) { restoring = f.file } else { failed = true }
    }

    private func replaceFound() {
        guard let f = found else { return }
        found = nil
        keep(f.url)
    }
}

extension View {
    func ownBackupFolderFlow(picking: Binding<Bool>, onDone: @escaping (Bool) -> Void = { _ in }) -> some View {
        modifier(OwnBackupFolderFlow(picking: picking, onDone: onDone))
    }
}

/// "Restore from a file": the recovery code, what was found, then the same restore a server backup gets.
struct RestoreFileSheet: View {
    let file: Data
    var onClose: () -> Void
    @State private var code = Backup.code ?? ICloudCode.read() ?? Backup.previousInstallCode ?? ""
    @State private var busy = false
    @State private var message = ""
    @State private var fetched: Backup.Fetched?

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView { content.padding(20) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { onClose() } } }
        }
        .interactiveDismissDisabled(busy)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            T(OwnBackupCopy.restoreFile).font(.hs(22, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            T(OwnBackupCopy.restoreFileDetail).font(.hs(13)).foregroundStyle(HS.textSecondary)
            if let f = fetched { foundCard(f) } else { codeCard }
            if busy { ProgressView() }
            if !message.isEmpty { D(message).font(.hs(13)).foregroundStyle(HS.readable(0xF43F5E)) }
        }
    }

    private var codeCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("Recovery code").font(.hs(14, .bold)).foregroundStyle(HS.text)
                TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $code)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(.system(.body, design: .monospaced))
                GoldButton(title: busy ? "Opening…" : "Open backup") { openFile() }.disabled(busy)
            }
        }
    }

    private func foundCard(_ f: Backup.Fetched) -> some View {
        let when = (f.createdAt ?? Date()).formatted(date: .abbreviated, time: .shortened)
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                D(tr("Found a backup from \(when)")).font(.hs(14, .bold)).foregroundStyle(HS.text)
                T(f.web != nil ? "This backup is from the HolySteps web app. Its prayers, journal and days are added to this iPhone; nothing here is replaced."
                               : "Restoring replaces what HolySteps has on this iPhone with this backup.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                GoldButton(title: busy ? "Restoring…" : "Restore") { apply(f) }.disabled(busy)
            }
        }
    }

    private func openFile() {
        busy = true; message = ""
        let data = file, input = code
        Task {
            let r = await Task.detached(priority: .userInitiated) { OwnBackup.open(file: data, code: input) }.value
            busy = false
            switch r {
            case .found(let f): fetched = f
            case .failed(let m): message = tr(m)
            }
        }
    }

    private func apply(_ f: Backup.Fetched) {
        busy = true
        Task {
            await Backup.apply(f)
            AppTelemetry.signedIn(method: "restore")
            busy = false
            onClose()
        }
    }
}

/// Settings → Plan & account → Backup: the switch, "Back up now", the last backup, the folder, "Restore from a file".
struct OwnBackupView: View {
    @ObservedObject private var runner = BackupRunner.shared
    @State private var includePrivate = false
    @State private var on = OwnBackup.isOn
    @State private var code = Backup.code
    @State private var folder = OwnBackup.folderName
    @State private var lost = OwnBackup.accessLost
    @State private var place = OwnBackup.place
    @State private var provider = OwnBackup.providerName
    @State private var picking = false
    @State private var importing = false
    @State private var restoring: OwnBackupFile?
    @State private var message = ""

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView { content.padding(20) }
        }
        .navigationTitle(tr(OwnBackupCopy.screenTitle))
        .navigationBarTitleDisplayMode(.inline)
        .ownBackupFolderFlow(picking: $picking) { _ in refresh() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in imported(result) }
        .sheet(item: $restoring, onDismiss: refresh) { f in RestoreFileSheet(file: f.data) { restoring = nil } }
        .onAppear(perform: refresh)
        .onChange(of: runner.running) { _, _ in refresh() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            T(OwnBackupCopy.screenTitle).font(.hs(24)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            T(OwnBackupCopy.intro).font(.hs(13)).foregroundStyle(HS.textSecondary)
            switchCard
            if !on, let problem = runner.error { D(tr(problem)).font(.hs(12)).foregroundStyle(HS.textSecondary) }
            if on { folderCard }
            if let c = code { codeCard(c) }
            restoreCard
            if !message.isEmpty { D(message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
        }
    }

    private var switchCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(get: { on }, set: { setOn($0) })) {
                    T(OwnBackupCopy.switchTitle).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                }
                .tint(HS.goldButton)
                .accessibilityIdentifier("own-backup-switch")
                if on, let code, let owner = Backup.privateOwner(code) {
                    Toggle(isOn: Binding(get: { includePrivate }, set: { value in
                        guard Backup.privateOwner(code) == owner else { return }
                        includePrivate = value
                        UserDefaults.hs.set(value ? owner : nil, forKey: "accountPrivateBackupOwner")
                        if value { Task { await Backup.backUpNow() } }
                    })) { T("Include private data in account backup") }
                    .disabled(runner.running)
                    .onAppear { includePrivate = Backup.includesPrivate(code) }
                    T("Includes encrypted health and journal records. Keep your recovery code. Turning this off leaves earlier copies in place.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                T(on ? OwnBackupCopy.switchDetail : OwnBackupCopy.offLine).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var folderCard: some View {
        GlassCard(glow: lost ? HS.readable(0xF59E0B) : nil) {
            VStack(alignment: .leading, spacing: 8) {
                if lost {
                    T(OwnBackupCopy.lostLine).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                } else if let f = folder {
                    D(tr("Folder: \(f)")).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                    placeLines
                } else {
                    T(OwnBackupCopy.noFolderLine).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    T(OwnBackupCopy.cloudHint).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                D(BackupRunner.statusLine(running: runner.running, lastAt: runner.lastAt)).font(.hs(12)).foregroundStyle(HS.textSecondary)
                if let e = runner.error, !runner.running, !lost { D(tr(e)).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                folderButtons
            }
        }
    }

    /// Where the folder is, and for On My iPhone that this copy stays on this phone (with the cloud hint).
    @ViewBuilder private var placeLines: some View {
        if let p = OwnBackupCopy.place(kind: place, provider: provider) {
            D(tr("Where: \(tr(p))")).font(.hs(12)).foregroundStyle(HS.textSecondary)
        }
        if place == "phone" {
            T(OwnBackupCopy.phoneOnlyLine).font(.hs(12)).foregroundStyle(HS.textMuted)
            T(OwnBackupCopy.cloudHint).font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }

    @ViewBuilder private var folderButtons: some View {
        if folder == nil || lost {
            GoldButton(title: lost ? OwnBackupCopy.chooseAgain : OwnBackupCopy.chooseFolder) { picking = true }
        } else {
            HStack {
                GoldButton(title: runner.running ? "Backing up…" : "Back up now") { backUpNow() }.disabled(runner.running)
                Button(tr(OwnBackupCopy.changeFolder)) { picking = true }.buttonStyle(.bordered)
            }
        }
    }

    private func codeCard(_ c: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Your recovery code").font(.hs(14, .bold)).foregroundStyle(HS.text)
                D(Backup.grouped(c)).font(.system(.title3, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                T(OwnBackupCopy.codeNote).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var restoreCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(tr(OwnBackupCopy.restoreFile)) { importing = true }.buttonStyle(.bordered)
                .accessibilityIdentifier("own-backup-restore-file")
            // Backups an older version kept on the server, until they're deleted (not in Teen Mode, which never had one).
            if !TeenProfile.isTeen {
                NavigationLink { BackupView() } label: { T(OwnBackupCopy.serverRestore).font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
            }
        }
    }

    private func refresh() {
        on = OwnBackup.isOn; code = Backup.code; folder = OwnBackup.folderName; lost = OwnBackup.accessLost
        place = OwnBackup.place; provider = OwnBackup.providerName
        runner.reload()
    }

    private func setOn(_ value: Bool) {
        on = value
        if value {
            OwnBackup.prepareCode()
            code = Backup.code
            if !OwnBackup.hasFolder || OwnBackup.accessLost { picking = true } else { backUpNow() }
        } else {
            Task { await OwnBackup.turnOff(); refresh() }
        }
    }

    private func backUpNow() {
        message = ""
        Task {
            let ok = await Backup.backUpNow()
            refresh()
            if ok { message = tr("Backed up.") }
        }
    }

    private func imported(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), OwnBackup.parse(data) != nil else {
            message = tr("That isn't a HolySteps backup file.")
            return
        }
        restoring = OwnBackupFile(data: data)
    }
}

/// The one-time sheet after the update (OwnBackupIntro): the switch, on by default, and the folder.
struct OwnBackupIntroSheet: View {
    var onDone: () -> Void
    @State private var on = true
    @State private var picking = false
    @State private var saved = OwnBackup.hasFolder && !OwnBackup.accessLost
    @State private var code = Backup.code

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView { content.padding(20) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { finish() } } }
        }
        .interactiveDismissDisabled()
        .ownBackupFolderFlow(picking: $picking) { ok in saved = ok && OwnBackup.hasFolder; code = Backup.code }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            T(OwnBackupCopy.introTitle).font(.hs(22, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            T(OwnBackupCopy.introBody).font(.hs(14)).foregroundStyle(HS.textSecondary)
            Toggle(isOn: $on) { T(OwnBackupCopy.switchTitle).font(.hs(14, .semibold)).foregroundStyle(HS.text) }
                .tint(HS.goldButton)
            if saved, let c = code {
                D(Backup.grouped(c)).font(.system(.title3, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                T(OwnBackupCopy.codeNote).font(.hs(12)).foregroundStyle(HS.textMuted)
                GoldButton(title: "Done") { finish() }
            } else if on {
                T(OwnBackupCopy.cloudHint).font(.hs(12)).foregroundStyle(HS.textMuted)
                GoldButton(title: OwnBackupCopy.chooseFolder) { OwnBackup.prepareCode(); code = Backup.code; picking = true }
                Button(tr("Not now")) { finish() }.buttonStyle(.bordered).frame(maxWidth: .infinity)
            } else {
                GoldButton(title: "Continue") { Task { await OwnBackup.turnOff() }; finish() }
            }
        }
    }

    private func finish() {
        OwnBackupIntro.markSeen()
        // The older "no longer moves with iCloud" notice says the same thing: one sheet is enough.
        if DeviceBackupNotice.state == "due" { DeviceBackupNotice.markSeen() }
        onDone()
    }
}

/// Shows OwnBackupIntroSheet once to someone who used HolySteps before this version (never in UI tests).
struct OwnBackupIntroPrompt: ViewModifier {
    @State private var show = false

    func body(content: Content) -> some View {
        content
            .task {
                guard OwnBackupIntro.shows(), !KidsMode.active, !EscrowRetirePrompt.shownThisLaunch else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard OwnBackupIntro.shows(), !EscrowRetirePrompt.shownThisLaunch else { return }
                show = true
            }
            .sheet(isPresented: $show) { OwnBackupIntroSheet { show = false } }
    }
}

extension View {
    func ownBackupIntro() -> some View { modifier(OwnBackupIntroPrompt()) }
}
