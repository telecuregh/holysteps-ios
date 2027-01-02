import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import AVFoundation
import Speech

enum ImportError: LocalizedError {
    case tooLarge, unreadable, locked, noTextInFirstPages
    var errorDescription:String? {
        switch self {
        case .tooLarge: return "Choose a file up to 8 MiB."
        case .locked: return "The PDF is locked. Choose an unlocked copy."
        case .noTextInFirstPages: return "No readable text on the first 50 pages. Check a smaller excerpt or a screenshot."
        case .unreadable: return "No readable text found. Check a screenshot instead."
        }
    }
}
private func readBounded(_ url:URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let file = try FileHandle(forReadingFrom:url)
    defer { try? file.close() }
    let limit = 8 * 1024 * 1024
    let bytes = try file.read(upToCount:limit + 1) ?? Data()
    guard bytes.count <= limit else { throw ImportError.tooLarge }
    return bytes
}
struct FileCheck:View {
    @State private var choose = false
    @State private var source:URL?
    @State private var summary = ""
    @State private var signals:[Inspection.Signal] = []
    @State private var truncated = false
    @EnvironmentObject var book:Journal
    var body:some View {
        Page {
            Panel {
                Text("PDF or plain text").font(.headline)
                Text("Checks up to 12,000 characters from the first 50 PDF pages or a text file for suspicious requests and links. It can’t rule out malware or examine embedded files.").font(.subheadline)
                Button("Choose document") { choose = true }.buttonStyle(.borderedProminent)
            }
            if !summary.isEmpty {
                Panel {
                    Text(summary).font(.headline)
                    if truncated { Text("Partial check. Only the beginning was analyzed.").font(.footnote.bold()) }
                    ForEach(signals,id:\.title) { item in Text(item.title).bold(); Text(item.advice) }
                    Button("Clear") { source = nil; summary = ""; signals = []; truncated = false }
                }
            }
        }.fileImporter(isPresented:$choose,allowedContentTypes:[.pdf,.plainText],allowsMultipleSelection:false) { result in
            if let url = try? result.get().first { source = url }
        }.task(id:source) {
            guard let url = source else { return }
            summary = "Checking document…"; signals = []; truncated = false
            do {
                let (text, partial) = try await Task.detached(priority:.userInitiated) { () -> (String, Bool) in
                    let data = try readBounded(url)
                    var raw = ""
                    var morePages = false
                    if data.starts(with:Data("%PDF-".utf8)) {
                        guard let pdf = PDFDocument(data:data) else { throw ImportError.unreadable }
                        guard !pdf.isLocked else { throw ImportError.locked }
                        morePages = pdf.pageCount > 50
                        for i in 0..<min(50,pdf.pageCount) {
                            raw += (pdf.page(at:i)?.string ?? "") + "\n"
                            if raw.count > 12000 { break }
                        }
                        if morePages && raw.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { throw ImportError.noTextInFirstPages }
                    } else { raw = String(data:data,encoding:.utf8) ?? "" }
                    guard !raw.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw ImportError.unreadable }
                    return (String(raw.prefix(12000)), morePages || raw.count > 12000)
                }.value
                guard !Task.isCancelled, source == url else { return }
                let scan = Inspection(text)
                summary = scan.heading; signals = scan.signals; truncated = partial
                book.checked(partial ? "Document (partial check)" : "Document",scan)
            } catch { if !Task.isCancelled && source == url { summary = error.localizedDescription } }
            if !Task.isCancelled && source == url { source = nil }
        }
    }
}

struct PrivacyReportView:View {
    @State private var choose = false
    @State private var apps = [String:Set<String>]()
    @State private var note = ""
    @State private var loadID = UUID()
    var body:some View {
        Panel {
            Label("App Privacy Report",systemImage:"chart.bar.doc.horizontal").font(.headline)
            Text("Open iPhone Settings → Privacy & Security → App Privacy Report. Turn it on to see apps and contacted domains. Export a report to Files to review it here.").font(.subheadline)
            Button("Read a saved report") { choose = true }.buttonStyle(.bordered)
            Text("A connection alone can’t show which data was sent or sold.").font(.footnote).foregroundStyle(.secondary)
        }.fileImporter(isPresented:$choose,allowedContentTypes:[.data],allowsMultipleSelection:false) { result in
            guard let url = try? result.get().first else { return }
            apps = [:]
            let request = UUID()
            loadID = request
            note = "Reading on this iPhone…"
            Task {
                do {
                    let values = try await Task.detached(priority:.userInitiated) { () -> [String:Set<String>] in
                        let data = try readBounded(url)
                        var grouped = [String:Set<String>]()
                        for line in data.split(separator:10).prefix(40000) {
                            guard let record = try? JSONSerialization.jsonObject(with:Data(line)) as? [String:Any],
                                  let app = record["bundleID"] as? String ?? record["bundleIdentifier"] as? String,
                                  let domain = record["domain"] as? String, !domain.isEmpty, domain.count <= 253, app.count <= 255 else { continue }
                            grouped[app,default:[]].insert(domain.lowercased())
                        }
                        return grouped
                    }.value
                    guard request == loadID else { return }
                    apps = values
                    note = values.isEmpty ? "No app and domain pairs found in this file." : "\(values.count) apps · Up to 40,000 records"
                } catch { if request == loadID { note = error.localizedDescription } }
            }
        }
        if !note.isEmpty {
            Text(note).font(.subheadline)
            Button("Clear report") { loadID = UUID(); apps = [:]; note = "" }
        }
        if !apps.isEmpty {
            ForEach(apps.keys.sorted(),id:\.self) { app in
                Panel {
                    let names = apps[app,default:[]].sorted()
                    DisclosureGroup("\(app) · \(names.count)") {
                        Text(verbatim:names.joined(separator:"\n")).font(.footnote.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
        }
    }
}

struct BrokerView:View {
    struct Broker:Decodable,Identifiable {
        let id:String, name:String, hosts:[String]?, notice:String?
        var noticeURL:URL? {
            guard let text = notice, let url = URL(string:text),
                  url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil else { return nil }
            return url
        }
    }
    static let all:[Broker] = {
        guard let file = Bundle.main.url(forResource:"brokers-2026",withExtension:"json"),
              let data = try? Data(contentsOf:file),let values = try? JSONDecoder().decode([Broker].self,from:data) else { return [] }
        return values
    }()
    static let linked = all.filter { $0.noticeURL != nil }.count
    @State private var query = ""
    @AppStorage("requestedBrokers") private var requested = ""
    var body:some View {
        let saved = Set(requested.split(separator:"|").map(String.init))
        let matches = Self.all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || ($0.hosts ?? []).contains { $0.localizedCaseInsensitiveContains(query) } }
        Page {
            Panel {
                Text("Removal tracker").font(.headline)
                Text("This directory lists privacy offices. It doesn’t establish that a company holds your information. Submit requests on the provider’s site.").font(.subheadline)
                Text("\(Self.all.count) companies · \(Self.linked) listed HTTPS notices. Links may change.").font(.footnote)
                TextField("Company or website",text:$query).textFieldStyle(.roundedBorder)
                Text("\(saved.count) marked requested · \(matches.count) results").font(.footnote)
            }
            if matches.isEmpty { EmptyNote(Self.all.isEmpty ? "Directory unavailable" : "No matching companies",icon:"magnifyingglass") }
            LazyVStack(spacing:10) {
                ForEach(matches.sorted { saved.contains($0.id) && !saved.contains($1.id) }) { broker in
                    Panel {
                        Text(broker.name).font(.headline)
                        if let site = broker.noticeURL, let host = site.host {
                            Link("Privacy options · \(host)",destination:site).font(.subheadline)
                        } else {
                            Text("No privacy notice listed. Check the company’s official website.").font(.footnote)
                        }
                        Toggle("I sent a request",isOn:Binding(get:{ saved.contains(broker.id) },set:{ active in
                            var next = saved
                            if active { next.insert(broker.id) } else { next.remove(broker.id) }
                            requested = next.sorted().joined(separator:"|")
                        })).font(.subheadline)
                        if saved.contains(broker.id) { Text("Awaiting verification. Check the listing independently.").font(.caption) }
                    }
                }
            }
        }
    }
}

@MainActor final class VoiceSession:ObservableObject {
    @Published var text = ""
    @Published var status = ""
    @Published var active = false
    private let engine = AVAudioEngine()
    private var task:SFSpeechRecognitionTask?
    private var request:SFSpeechAudioBufferRecognitionRequest?
    private var timer:Task<Void,Never>?
    private var token = UUID()
    private let service = SFSpeechRecognizer(locale:Locale(identifier:"en-US"))
    private var tapped = false
    func start() async {
        guard !active else { return }
        guard let service, service.supportsOnDeviceRecognition, service.isAvailable else { status = "Offline English speech recognition is unavailable. Type the request in SMS & links."; return }
        let id = UUID()
        token = id
        let authorized = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning:$0 == .authorized) }
        }
        guard authorized, token == id else { status = "Speech recognition is off.";return }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic, token == id else { status = "Microphone access is off.";return }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record,mode:.measurement)
            try audio.setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0,format.channelCount > 0 else { stop();status = "No microphone available.";return }
            let capture = SFSpeechAudioBufferRecognitionRequest()
            request = capture
            capture.requiresOnDeviceRecognition = true
            capture.shouldReportPartialResults = true
            input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in capture.append(buffer) }
            tapped = true
            engine.prepare()
            try engine.start()
            text = ""; status = "Listening · up to 30 seconds"; active = true
            task = service.recognitionTask(with:capture) { [weak self] result,error in
                let words = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true || error != nil
                Task { @MainActor in
                    guard let self, self.token == id else { return }
                    if let words { self.text = words }
                    if finished { self.stop() }
                }
            }
            timer = Task { [weak self] in
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
                self?.stop()
            }
        } catch { stop();status = "Couldn’t start the microphone. End any current call and retry." }
    }
    func stop() {
        token = UUID()
        timer?.cancel();timer = nil
        let releaseAudio = tapped || request != nil || engine.isRunning
        if engine.isRunning { engine.stop() }
        if tapped { engine.inputNode.removeTap(onBus:0);tapped = false }
        request?.endAudio();request = nil
        task?.cancel();task = nil
        if releaseAudio { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
        active = false;status = text.isEmpty ? "Stopped" : "Stopped · Check the words below"
    }
}
struct VoiceView:View {
    @StateObject private var voice = VoiceSession()
    @Environment(\.scenePhase) var phase
    @State var starting = false
    @EnvironmentObject var book:Journal
    var body:some View {
        Page {
            Panel {
                Label("Voice check",systemImage:"waveform").font(.title2.bold())
                Text("Repeat a suspicious request in English. This checks the words on this iPhone. It cannot authenticate a voice or listen to a phone call.").font(.subheadline)
                if !voice.status.isEmpty { Text(voice.status).font(.footnote) }
                Button {
                    if voice.active { voice.stop() } else { starting = true;Task { await voice.start();starting = false } }
                } label:{
                    Label(voice.active ? "Stop" : "Start voice check",systemImage:voice.active ? "stop.fill" : "mic").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).disabled(starting)
            }
            if !voice.text.isEmpty {
                Panel {
                    Text(voice.text)
                    let result = Inspection(voice.text)
                    Text(result.heading).font(.headline)
                    Text(result.summary)
                    if !voice.active {
                        Button("Clear") { voice.text = "";voice.status = "" }
                    }
                }
            }
            RowLink(.sms);AppSettings()
        }.onDisappear { voice.stop() }
         .onChange(of:phase) { _,next in if next == .background || (voice.active && next != .active) { voice.stop() } }
         .onChange(of:voice.active) { _,active in if !active && !voice.text.isEmpty { book.checked("Voice check",Inspection(voice.text)) } }
    }
}
