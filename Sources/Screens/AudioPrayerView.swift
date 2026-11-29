import SwiftUI
import AVFoundation

// MARK: - Data

struct AudioPrayerSession: Identifiable {
    let id: String
    let title: String
    let durationSeconds: Int
    let category: String
    let script: String

    var durationLabel: String {
        let m = durationSeconds / 60
        let s = durationSeconds % 60
        return s == 0 ? "\(m) min" : "\(m):\(String(format: "%02d", s))"
    }
}

/// The Sanctuary sessions Grace recorded (Android's LEGACY_AUDIO_SESSIONS; her recordings are the packs "j_<id>").
let audioPrayerSessions: [AudioPrayerSession] = {
    struct Item: Decodable { let id, title, category, script: String; let durationSeconds: Int }
    guard let data = Bundle.main.resourceData("sanctuary.json"), let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
    return items.map { AudioPrayerSession(id: $0.id, title: $0.title, durationSeconds: $0.durationSeconds, category: $0.category, script: $0.script) }
}()


// MARK: - Screen

struct AudioPrayerView: View {
    @State private var activeSession: AudioPrayerSession?
    @State private var completed: Set<String> = {
        let raw = UserDefaults.standard.stringArray(forKey: "audioPrayerCompleted") ?? []
        return Set(raw)
    }()
    @State private var selectedCategory = "All"

    private let categories = ["All", "Morning", "Midday", "Evening", "Sleep", "Crisis", "Strength", "Relationships"]

    private var filtered: [AudioPrayerSession] {
        selectedCategory == "All" ? audioPrayerSessions
            : audioPrayerSessions.filter { $0.category == selectedCategory }
    }

    var body: some View {
        ZStack {
            HSBackground()
            if let session = activeSession {
                AudioPlayerView(
                    session: session,
                    isCompleted: completed.contains(session.id),
                    onComplete: {
                        completed.insert(session.id)
                        UserDefaults.standard.set(Array(completed), forKey: "audioPrayerCompleted")
                        ActivityLog.shared.add(.prayerAudio)
                    },
                    onClose: { activeSession = nil }
                )
            } else {
                listView
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
    }

    private var listView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Header
                VStack(alignment: .leading, spacing: 4) {
                    T("Guided Prayer").font(.hs(28, .semibold)).foregroundStyle(HS.text)
                    T("Spoken guidance for morning, evening, sleep and hard moments")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 58).padding(.bottom, 16)

                // Category chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { cat in
                            Button(cat) { selectedCategory = cat }
                                .font(.hs(13, .medium))
                                .foregroundStyle(selectedCategory == cat ? HS.onGold : HS.textMuted)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(
                                    Capsule().fill(selectedCategory == cat ? HS.goldButton : HS.cardFill)
                                )
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 16)

                // Session cards
                VStack(spacing: 12) {
                    ForEach(filtered) { session in
                        AudioSessionCard(
                            session: session,
                            isCompleted: completed.contains(session.id),
                            onTap: { activeSession = session }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
    }
}

// MARK: - Session card

private struct AudioSessionCard: View {
    let session: AudioPrayerSession
    let isCompleted: Bool
    let onTap: () -> Void

    private var catColor: Color {
        switch session.category {
        case "Morning": return HS.gold
        case "Evening": return Color(hex: 0x8B5CF6)
        case "Sleep": return Color(hex: 0x3B82F6)
        default: return HS.cycle
        }
    }
    private var catEmoji: String {
        switch session.category {
        case "Morning": return "☀️"
        case "Evening": return "🌙"
        case "Sleep": return "💤"
        default: return "🌊"
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                // Emoji badge
                T(catEmoji).font(.system(size: 28))
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(catColor.opacity(0.15)))

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        T(session.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        if isCompleted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(HS.goldButton).font(.system(size: 16))
                        }
                    }
                    HStack(spacing: 6) {
                        T(session.category).font(.hs(12, .medium)).foregroundStyle(catColor)
                        T("·").font(.hs(12)).foregroundStyle(HS.textMuted)
                        T(session.durationLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Player

private struct AudioPlayerView: View {
    let session: AudioPrayerSession
    let isCompleted: Bool
    let onComplete: () -> Void
    let onClose: () -> Void

    @State private var isPlaying = false
    @State private var elapsed = 0
    @State private var finished = false
    @StateObject private var tts = GraceSessionReader()

    private var progress: Double { Double(elapsed) / Double(session.durationSeconds) }
    private var elapsedLabel: String { "\(elapsed / 60):\(String(format: "%02d", elapsed % 60))" }
    private var totalLabel: String { "\(session.durationSeconds / 60):00" }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 0) {
                // Close
                HStack {
                    Spacer()
                    Button(action: {
                        tts.stop()
                        onClose()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(HS.textMuted)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 58)

                Spacer()

                // Pulse circle
                ZStack {
                    Circle().fill(HS.goldButton.opacity(0.15))
                        .frame(width: isPlaying ? 160 : 140, height: isPlaying ? 160 : 140)
                        .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: isPlaying)
                    Circle().fill(HS.goldButton.opacity(0.3))
                        .frame(width: isPlaying ? 130 : 120, height: isPlaying ? 130 : 120)
                        .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true).delay(0.3), value: isPlaying)
                    Circle().fill(HS.goldButton)
                        .frame(width: 100, height: 100)
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 32)).foregroundStyle(HS.onGold)
                }
                .onTapGesture { togglePlay() }
                .padding(.bottom, 32)

                // Title
                T(session.title).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                    .padding(.bottom, 4)
                T(session.category).font(.hs(14)).foregroundStyle(HS.goldButton)
                    .padding(.bottom, 32)

                // Progress bar
                VStack(spacing: 6) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(HS.goldButton)
                        .background(HS.cardFill, in: Capsule())
                    HStack {
                        T(elapsedLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                        Spacer()
                        T(totalLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
                .padding(.horizontal, 32)

                Spacer()

                // Script preview (first 2 lines)
                let preview = session.script.components(separatedBy: "\n").prefix(2).joined(separator: " ")
                T(preview).font(.hs(13)).foregroundStyle(HS.textMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 32).padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { tts.stop() }
        .onChange(of: tts.failed) { _, failed in if failed { isPlaying = false } }
        .alert(tr("Grace's recording couldn't be loaded. Check your connection and try again."), isPresented: Binding(get: { tts.failed }, set: { if !$0 { tts.failed = false } })) { Button(tr("OK")) {} }
        .onChange(of: tts.didFinish) { _, done in
            if done && !finished {
                finished = true
                isPlaying = false
                if !isCompleted { onComplete() }
            }
        }
        // Timer for progress bar (runs alongside TTS)
        .task(id: isPlaying) {
            guard isPlaying else { return }
            while isPlaying && elapsed < session.durationSeconds {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if isPlaying { elapsed = min(elapsed + 1, session.durationSeconds) }
            }
        }
    }

    private func togglePlay() {
        if isPlaying {
            tts.pause()
            isPlaying = false
        } else {
            if finished || elapsed == 0 {
                elapsed = 0
                finished = false
                tts.speak(id: session.id, script: session.script)
            } else {
                tts.resume()
            }
            isPlaying = true
        }
    }
}

// MARK: - Grace reads the session (never the phone's own voice)

/// Plays a Sanctuary session line by line from Grace's recordings. Lines are cut the way Android's narrationItems
/// cuts them (sentences, joined until at least 40 characters), so each one matches a recording.
@MainActor
final class GraceSessionReader: ObservableObject {
    @Published var didFinish = false
    @Published var failed = false
    enum Item { case say(String), pause(Int) }
    private var items: [Item] = []
    private var index = 0
    private var packId = ""
    private var task: Task<Void, Never>?
    /// The admin console's recording of this session, when one replaces Grace's lines.
    private var recording: AVPlayer?
    private var endObserver: NSObjectProtocol?

    private static let sentenceEnd = try! NSRegularExpression(pattern: #"(?<=[.!?\u2026\u201D"])\s+(?=[A-Z\u201C"(])"#)

    static func items(_ script: String) -> [Item] {
        var out: [Item] = []
        for seg in Sermon.parse(script) {
            switch seg {
            case .pause(let n): out.append(.pause(n))
            case .speech(let text):
                let ns = text as NSString
                var parts: [String] = []
                var last = 0
                for m in sentenceEnd.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
                    last = m.range.location + m.range.length
                }
                parts.append(ns.substring(from: last))
                var buffer = ""
                for p in parts.map({ $0.trimmingCharacters(in: .whitespaces) }) where !p.isEmpty {
                    buffer = buffer.isEmpty ? p : buffer + " " + p
                    if (buffer as NSString).length >= 40 { out.append(.say(buffer)); buffer = "" }
                }
                if !buffer.isEmpty { out.append(.say(buffer)) }
            }
        }
        return out
    }

    func speak(id: String, script: String) {
        stop()
        didFinish = false; failed = false
        items = Self.items(script); index = 0; packId = "j_" + id
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        if let url = VoiceReplacements.url(for: id) {
            let player = AVPlayer(url: url)
            recording = player
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.didFinish = true }
            }
            player.play()
            return
        }
        run()
    }

    private func run() {
        task = Task { [weak self] in
            guard let self else { return }
            while self.index < self.items.count {
                if Task.isCancelled { return }
                switch self.items[self.index] {
                case .say(let text):
                    let ok = await GraceVoice.say(text, pack: self.packId)
                    if Task.isCancelled { return }
                    // Nothing could be played at all (offline and not downloaded yet): say so instead of sitting silent.
                    if !ok && self.index == 0 { self.failed = true; self.task = nil; return }
                case .pause(let n):
                    try? await Task.sleep(nanoseconds: UInt64(max(1, n)) * 1_000_000_000)
                    if Task.isCancelled { return }
                }
                self.index += 1
            }
            self.task = nil
            self.didFinish = true
        }
    }

    /// Pausing stops the current line; resuming starts that line again.
    func pause() { recording?.pause(); task?.cancel(); task = nil; GraceVoice.stop() }
    func resume() {
        if let r = recording { r.play(); return }
        if task == nil, index < items.count { run() }
    }
    func stop() {
        recording?.pause(); recording = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        task?.cancel(); task = nil; GraceVoice.stop(); index = 0
    }
}
