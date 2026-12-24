import SwiftUI
import AVFoundation
import Combine
import CryptoKit
import LiveKit

/// Live Rooms: voice rooms inside your circles, the same rooms as Android. HolySteps' server
/// (holysteps.org/holysteps/api/rooms) hands out a voice pass for its own LiveKit server
/// (wss://holysteps.org/holysteps/live); the room list comes from Firestore (sg/{gid}/liveRooms, written only by
/// the server). Joining is free; hosting needs a plan (the server checks).
struct LiveRoomInfo: Identifiable, Equatable {
    let id: String
    let circleId: String, circleName: String
    let title, kind, status, hostUid, hostName: String
    let cohostUids, speakerUids: [String]
    let openMic: Bool
    let scheduledAt, startedAt: Int64
    let participantCount: Int
    let legacyId: String

    init?(_ d: FSDoc, circle: HabitCircle) {
        let s = d["status"].string
        guard s == "live" || s == "scheduled" else { return nil }
        id = d.id; circleId = circle.id; circleName = circle.name; status = s; legacyId = circle.legacyId
        // A sealed group's room keeps its real title sealed with the group key; the server only has "Live room".
        let sealed = LiveAPI.openTitle(gid: circle.id, kid: Int(d["kid"].int), box: d["box"].string)
        let shown = sealed ?? d["title"].string
        title = shown.isEmpty ? tr("Live room") : String(shown.prefix(80))
        kind = d["kind"].string; hostUid = d["hostUid"].string
        hostName = d["hostName"].string.isEmpty ? tr("Someone") : String(d["hostName"].string.prefix(40))
        cohostUids = d["cohostUids"].array.map(\.string); speakerUids = d["speakerUids"].array.map(\.string)
        openMic = d["openMic"].bool; scheduledAt = d["scheduledAt"].int; startedAt = d["startedAt"].int
        participantCount = Int(d["participantCount"].int)
    }
    var live: Bool { status == "live" }
    func onStage(_ uid: String) -> Bool { uid == hostUid || cohostUids.contains(uid) || speakerUids.contains(uid) }
}

enum LiveAPI {
    struct Pass { let rid, url, token, role, title: String; let openMic: Bool }
    enum Outcome { case ok([String: Any]), rejected(String, String, [String: Any]), offline }

    static func call(_ body: [String: Any]) async -> Outcome {
        for attempt in 0..<2 {
            guard let tok = await AccountStore.shared.token(force: attempt == 1),
                  let url = URL(string: "https://holysteps.org/holysteps/api/rooms") else { return .offline }
            var r = URLRequest(url: url, timeoutInterval: 20)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, resp) = try? await UsageEvents.watch(r, { try await URLSession.shared.data(for: r) }) else { return .offline }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(code) { return .ok(j) }
            if code == 401 && attempt == 0 { continue }
            if code >= 500 && (j["code"] as? String ?? "").isEmpty { return .offline }
            return .rejected(j["code"] as? String ?? "", j["error"] as? String ?? tr("Something went wrong. Try again."), j)
        }
        return .offline
    }

    /// Circles are sealed groups now (CONTRACT 2.1): the server finds the room's group as `sg/{gid}` (members from its
    /// memberUids) and keeps the rooms under `sg/{gid}/liveRooms`. Sending "habit" with a sealed gid was refused as
    /// "You're not in this group" (REVIEW 5, must-fix 1).
    static let groupType = "sg"
    static func roomsParent(_ circle: String) -> String { "sg/\(circle)" }

    /// [legacy]: the old circle a moved one came from (CONTRACT "Review fixes": `lgt`/`lgid`), so the server can also
    /// let in its members while the move is under way.
    static func body(_ action: String, circle: String, rid: String? = nil, legacy: String = "") -> [String: Any] {
        var b: [String: Any] = ["action": action, "gt": groupType, "gid": circle]
        if !legacy.isEmpty { b["lgt"] = "habit"; b["lgid"] = legacy }
        if let rid { b["rid"] = rid }
        return b
    }

    /// A room's title sealed with the group key, as Android and the server's live.ts: PairCrypto.seal(K(kid),
    /// {"title": …}, AAD "sg/{gid}/liveRooms") (the room id isn't known when sealing).
    static func titleContext(_ gid: String) -> String { "sg/\(gid)/liveRooms" }
    static func sealTitle(_ title: String, gid: String) -> (kid: Int, box: String)? {
        guard let newest = SGKeys.get(gid)?.newest else { return nil }
        let k = SGCrypto.groupKey(secret: newest.secret, gid: gid, kid: newest.kid)
        return PairCrypto.seal(k, ["title": title], context: titleContext(gid)).map { (newest.kid, $0) }
    }
    static func openTitle(gid: String, kid: Int, box: String) -> String? {
        guard !box.isEmpty, let s = SGKeys.get(gid)?.secret(kid) else { return nil }
        return PairCrypto.open(SGCrypto.groupKey(secret: s, gid: gid, kid: kid), box, context: titleContext(gid))?["title"] as? String
    }

    /// The voice link may only go to HolySteps' own server.
    static func pass(_ j: [String: Any]) -> Pass? {
        let url = j["url"] as? String ?? "", token = j["token"] as? String ?? "", rid = j["rid"] as? String ?? ""
        guard let u = URL(string: url), u.scheme == "wss", u.host == "holysteps.org", u.path.hasPrefix("/holysteps/live"),
              token.count >= 20, !rid.isEmpty else { return nil }
        return Pass(rid: rid, url: url, token: token, role: j["role"] as? String ?? "listener",
                    title: j["title"] as? String ?? tr("Live room"), openMic: j["openMic"] as? Bool ?? false)
    }

    static func message(_ o: Outcome) -> String {
        switch o {
        case .rejected(_, let m, _): m
        case .offline: tr("Couldn't reach HolySteps. Check your connection and try again.")
        case .ok: ""
        }
    }
}

struct LivePerson: Identifiable {
    let id: String; let name: String; let speaking: Bool; let mic: Bool
    /// Their audio can't be decrypted here (LiveKit reported a decryption failure or a missing key for them).
    var cantDecrypt = false
}

/// LiveKit's per-track encryption state, handed to the room session on the main actor. Never falls back to plaintext:
/// a failure only marks the person.
final class LiveE2EEWatcher: NSObject, RoomDelegate, @unchecked Sendable {
    private let onState: @Sendable (_ identity: String?, _ local: Bool, _ ok: Bool?) -> Void
    init(_ onState: @escaping @Sendable (_ identity: String?, _ local: Bool, _ ok: Bool?) -> Void) { self.onState = onState }

    func room(_ room: Room, trackPublication: TrackPublication, didUpdateE2EEState state: E2EEState) {
        let ok: Bool?
        switch state {
        case .ok, .key_ratcheted: ok = true
        case .decryption_failed, .missing_key, .encryption_failed, .internal_error: ok = false
        default: ok = nil
        }
        let local = room.localParticipant.trackPublications[trackPublication.sid] != nil
        let owner = room.remoteParticipants.values.first { $0.trackPublications[trackPublication.sid] != nil }
        onState(owner?.identity?.stringValue, local, ok)
    }
}

@MainActor
final class LiveRoomSession: ObservableObject {
    static let shared = LiveRoomSession()
    @Published private(set) var inRoom = false
    @Published private(set) var connecting = false
    @Published private(set) var title = ""
    @Published private(set) var people: [LivePerson] = []
    @Published private(set) var micOn = false
    @Published private(set) var canSpeak = false
    @Published private(set) var isHost = false
    @Published private(set) var handUp = false
    @Published var notice: String?
    /// Always true for a room this phone is in: a room without the group's key never opens.
    @Published private(set) var encrypted = false
    private var room: Room?
    private(set) var circleId = "", rid = ""
    private var poll: Timer?
    /// End-to-end encryption (LiveE2EE): the shared key provider, the LiveKit room name and the epoch its key is from.
    private var keyProvider: BaseKeyProvider?
    private var watcher: LiveE2EEWatcher?
    private var lkRoom = ""
    private var keyEpoch = -1
    private var undecryptable = Set<String>()
    private var groupWatch: AnyCancellable?

    /// The group's current relay key (Kg) and its epoch, or nil when this phone has no key for the group.
    private static func groupKey(_ gid: String) -> (kg: SymmetricKey, epoch: Int)? {
        guard let g = RelayGroups.shared.get(gid), let c = RelayGroups.shared.caps(g) else { return nil }
        return (c.kg, g.epoch)
    }

    func join(_ r: LiveRoomInfo) async {
        await start(LiveAPI.body("join", circle: r.circleId, rid: r.id, legacy: r.legacyId), circle: r.circleId, title: r.title)
    }

    func create(circle: HabitCircle, title: String, openMic: Bool) async {
        if let why = ContentFilter.problem(title) { notice = why; return }
        let t = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        var b = LiveAPI.body("create", circle: circle.id, legacy: circle.legacyId)
        // The server keeps only "Live room"; the real title goes sealed so only the circle can read it.
        guard let sealed = LiveAPI.sealTitle(t, gid: circle.id) else { notice = tr("Couldn't open the room's voice link."); return }
        b["title"] = "Live room"; b["kid"] = sealed.kid; b["box"] = sealed.box
        b["kind"] = "talk"; b["openMic"] = openMic
        await start(b, circle: circle.id, title: t)
    }

    private func start(_ body: [String: Any], circle: String, title shownTitle: String) async {
        guard AdultCommunityAccess.confirmed else { notice = tr(AdultCommunityAccess.message); return }
        // No group key, no room: it would not be end-to-end encrypted, and there is no plaintext fallback.
        guard Self.groupKey(circle) != nil else { notice = tr(Self.noKeyText); return }
        if inRoom { await leave() }
        connecting = true
        defer { connecting = false }
        let o = await LiveAPI.call(body)
        guard case .ok(let j) = o else {
            if case .rejected(let code, _, _) = o, code == "plan" { notice = tr("Hosting live rooms and group walks\ncomes with every plan. Joining is free.") }
            else { notice = LiveAPI.message(o) }
            return
        }
        guard let p = LiveAPI.pass(j) else { notice = tr("Couldn't open the room's voice link."); return }
        guard let name = LiveE2EE.roomName(fromToken: p.token), let gk = Self.groupKey(circle),
              let key = LiveE2EE.roomKey(kg: gk.kg, roomName: name) else { notice = tr(Self.noKeyText); return }
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        // LiveKit's frame encryption with one shared key, default ratchet settings (the same as the web and Android).
        let kp = BaseKeyProvider(isSharedKey: true, sharedKey: key)
        let w = LiveE2EEWatcher { [weak self] identity, local, ok in
            Task { @MainActor in self?.e2eeChanged(identity: identity, local: local, ok: ok) }
        }
        undecryptable = []
        let r = Room(delegate: w)
        do { try await r.connect(url: p.url, token: p.token, roomOptions: RoomOptions(e2eeOptions: E2EEOptions(keyProvider: kp))) }
        catch { notice = tr("Couldn't connect to the room. Check your connection and try again."); return }
        keyProvider = kp; watcher = w; lkRoom = name; keyEpoch = gk.epoch; encrypted = true
        // The room the server actually put us in decides the key (it is the token's room; this only guards a mismatch).
        if let actual = r.name, !actual.isEmpty, actual != name, let k2 = LiveE2EE.roomKey(kg: gk.kg, roomName: actual) {
            lkRoom = actual; kp.setKey(key: k2)
        }
        // A rekey during the room (someone was removed): members who got the new group key switch to the new room key.
        groupWatch = RelayGroups.shared.$groups.sink { [weak self] _ in Task { @MainActor in self?.rekeyIfNeeded() } }
        room = r; circleId = circle; rid = p.rid; title = shownTitle.isEmpty ? p.title : shownTitle
        isHost = p.role == "host" || p.role == "cohost"
        canSpeak = p.role != "listener" || p.openMic
        inRoom = true; micOn = false; handUp = false
        refresh()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }

    /// Shown when a room would have no group key (and so couldn't be end-to-end encrypted).
    static let noKeyText = "This room can't be end-to-end encrypted on this phone yet. Open the group once and try again."

    private func e2eeChanged(identity: String?, local: Bool, ok: Bool?) {
        guard let ok else { return }
        if local {
            if !ok { notice = tr("Couldn't encrypt your audio, so it isn't being sent.") }
            return
        }
        guard let identity else { return }
        if ok { undecryptable.remove(identity) } else { undecryptable.insert(identity) }
        refresh()
    }

    private func rekeyIfNeeded() {
        guard inRoom, let kp = keyProvider, let gk = Self.groupKey(circleId), gk.epoch != keyEpoch,
              let key = LiveE2EE.roomKey(kg: gk.kg, roomName: lkRoom) else { return }
        kp.setKey(key: key)
        keyEpoch = gk.epoch
    }

    private func refresh() {
        guard let room else { return }
        var list: [LivePerson] = [LivePerson(id: "me", name: tr("You"), speaking: room.localParticipant.isSpeaking, mic: micOn)]
        for p in room.remoteParticipants.values {
            let id = p.identity?.stringValue ?? UUID().uuidString
            list.append(LivePerson(id: id, name: (p.name ?? "").isEmpty ? tr("Someone") : p.name!,
                                   speaking: p.isSpeaking, mic: p.isMicrophoneEnabled(), cantDecrypt: undecryptable.contains(id)))
        }
        people = list
        if room.connectionState == .disconnected && inRoom { Task { await leave(ended: true) } }
    }

    func toggleMic() async {
        guard let room, canSpeak else { return }
        if !micOn {
            let ok = await withCheckedContinuation { continuation in AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) } }
            guard ok else { notice = tr("Allow the microphone in Settings to speak."); return }
        }
        do { try await room.localParticipant.setMicrophone(enabled: !micOn); micOn.toggle() }
        catch { notice = tr("Couldn't turn the mic on. Try again.") }
    }

    func raiseHand() async {
        var b = LiveAPI.body("hand", circle: circleId, rid: rid); b["up"] = !handUp
        if case .ok = await LiveAPI.call(b) { handUp.toggle(); if handUp { notice = tr("Your hand is up. The host will see it.") } }
        else { notice = tr("Couldn't reach HolySteps. Check your connection and try again.") }
    }

    func react(_ e: String) async {
        guard let room, let d = try? JSONSerialization.data(withJSONObject: ["t": "r", "e": e]) else { return }
        try? await room.localParticipant.publish(data: d, options: DataPublishOptions(topic: "hs", reliable: false))
    }

    /// The server's live-room report (liveRoomReports, reviewed in the admin console): about the room, or one person in it.
    func report(circle: String, rid: String, uid: String, reason: String) async {
        var b = LiveAPI.body("report", circle: circle, rid: rid)
        b["uid"] = uid; b["reason"] = reason; b["note"] = ""
        let o = await LiveAPI.call(b)
        if case .ok = o { notice = tr(ContentReports.thanks) } else { notice = LiveAPI.message(o) }
    }

    /// The reasons the server's live-room reports take.
    static let reportReasons: [(id: String, label: String)] = [
        ("harassment", "Bullying or harassment"), ("hate", "Hateful or offensive"), ("sexual", "Sexual content"),
        ("violence", "Violence or threats"), ("self_harm", "Self-harm or suicide"), ("spam", "Spam or a scam"), ("other", "Something else"),
    ]

    func end() async {
        _ = await LiveAPI.call(LiveAPI.body("end", circle: circleId, rid: rid))
        await leave()
    }

    func leave(ended: Bool = false) async {
        poll?.invalidate(); poll = nil
        groupWatch?.cancel(); groupWatch = nil
        await room?.disconnect()
        room = nil; inRoom = false; people = []; micOn = false
        keyProvider = nil; watcher = nil; lkRoom = ""; keyEpoch = -1; undecryptable = []; encrypted = false
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        if ended { notice = tr("The room has ended.") }
    }
}

@MainActor
final class LiveListModel: ObservableObject {
    static let shared = LiveListModel()
    @Published private(set) var rooms: [LiveRoomInfo] = []
    @Published private(set) var loading = true

    func load() async {
        let circles = CirclesModel.shared
        if circles.circles.isEmpty { await circles.load() }
        var all: [LiveRoomInfo] = []
        await withTaskGroup(of: [LiveRoomInfo].self) { g in
            for c in circles.circles {
                g.addTask { ((try? await Firestore.query("liveRooms", parent: LiveAPI.roomsParent(c.id), limit: 20)) ?? []).compactMap { LiveRoomInfo($0, circle: c) } }
            }
            for await r in g { all += r }
        }
        rooms = all.sorted { ($0.live ? 0 : 1, $0.scheduledAt) < ($1.live ? 0 : 1, $1.scheduledAt) }
        loading = false
    }
}

struct LiveRoomsView: View {
    /// Faith wording (Fitness › Habit Circles passes Faith in Fitness; elsewhere the whole-app mode).
    var faith = ContentMode.isFaith
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var list = LiveListModel.shared
    @ObservedObject private var session = LiveRoomSession.shared
    @ObservedObject private var circles = CirclesModel.shared
    @State private var hosting = false
    @State private var showRoom = false
    @State private var adultGate = false
    @ObservedObject private var blocks = BlockList.shared

    var body: some View { TeenGuard(screen: "LiveRoomsView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        VStack(spacing: 10) {
            if !AdultCommunityAccess.confirmed {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        T("Live voice is for adults").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T(AdultCommunityAccess.message).font(.hs(12)).foregroundStyle(HS.textMuted)
                        Button(tr("Confirm I'm 18 or older")) { adultGate = true }.buttonStyle(.bordered).tint(HS.gold)
                    }
                }.padding(.horizontal, 20)
            }
            if let n = session.notice { D(n).font(.hs(12)).foregroundStyle(HS.gold).padding(.horizontal, 20).onTapGesture { session.notice = nil } }
            if session.inRoom {
                Button { showRoom = true } label: {
                    GlassCard(glow: Color(hex: 0xF43F5E)) {
                        HStack { Circle().fill(Color(hex: 0xF43F5E)).frame(width: 8, height: 8); D(session.title).font(.hs(15, .semibold)).foregroundStyle(HS.text); Spacer(); T("Open").foregroundStyle(HS.peach) }
                    }
                }.buttonStyle(.plain).padding(.horizontal, 20)
            }
            if list.loading { ProgressView().tint(HS.gold).padding(20) }
            ForEach(list.rooms.filter { !blocks.isBlocked($0.hostUid) }) { r in
                GlassCard(glow: r.live ? Color(hex: 0xF43F5E) : nil) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            if r.live {
                                Circle().fill(Color(hex: 0xF43F5E)).frame(width: 8, height: 8)
                                T("LIVE").font(.hs(11, .semibold)).tracking(1.2).foregroundStyle(HS.ink(0xF43F5E))
                            } else {
                                D(Date(timeIntervalSince1970: Double(r.scheduledAt) / 1000).formatted(.dateTime.weekday().hour().minute().locale(I18n.shared.locale)))
                                    .font(.hs(11, .semibold)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                            if r.live && r.participantCount > 0 { D(tr("{0} listening").replacingOccurrences(of: "{0}", with: "\(r.participantCount)")).font(.hs(11)).foregroundStyle(HS.textMuted) }
                            if r.hostUid != AccountStore.shared.uid {
                                Menu {
                                    Menu(tr("Report this room")) {
                                        ForEach(LiveRoomSession.reportReasons, id: \.id) { why in
                                            Button(tr(why.label)) { Task { await session.report(circle: r.circleId, rid: r.id, uid: r.hostUid, reason: why.id) } }
                                        }
                                    }
                                    Button(tr("Block the host"), role: .destructive) { blocks.block(r.hostUid, name: r.hostName) }
                                } label: { Image(systemName: "ellipsis").foregroundStyle(HS.textMuted).frame(width: 28, height: 28) }
                                .accessibilityLabel(tr("More"))
                            }
                        }
                        D(r.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        D(r.circleName + " · " + r.hostName).font(.hs(12)).foregroundStyle(HS.textSecondary)
                        if r.live {
                            GoldButton(title: "Join now") { Task { await session.join(r); if session.inRoom { showRoom = true } } }
                                .disabled(session.connecting || !AdultCommunityAccess.confirmed)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            if !list.loading && list.rooms.isEmpty {
                T(circles.circles.isEmpty ? "Live rooms happen inside your circles. Join or start a circle first." : "No rooms right now in your circles.")
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.horizontal, 30)
            }
            if !circles.circles.isEmpty {
                Button { if AdultCommunityAccess.confirmed { hosting = true } else { adultGate = true } } label: {
                    GlassCard {
                        HStack(spacing: 12) {
                            IconBadge(symbol: "mic", size: 32, tint: 0x9D7FEA)
                            VStack(alignment: .leading, spacing: 2) {
                                T("Start a live room").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                T(faith ? "Pray and talk together in one of your circles" : "Talk and walk together in one of your circles").font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                        }
                    }
                }.buttonStyle(.plain).padding(.horizontal, 20)
            }
        }
        .task {
            await list.load()
            if AdultCommunityAccess.confirmed { await ProfileSync.run(store: store, force: true) }
        }
        .refreshable { await list.load() }
        .sheet(isPresented: $hosting) { HostRoomSheet { showRoom = session.inRoom } }
        .fullScreenCover(isPresented: $showRoom) { LiveRoomScreen() }
        .sheet(isPresented: $adultGate) { AdultCommunityAgeSheet().environmentObject(store) }
    }
}

private struct HostRoomSheet: View {
    var started: () -> Void
    @ObservedObject private var circles = CirclesModel.shared
    @ObservedObject private var session = LiveRoomSession.shared
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var circleId = ""
    @State private var openMic = false

    var body: some View {
        HSSheet(title: "Start a live room") {
            VStack(alignment: .leading, spacing: 12) {
                TextField(tr("Room name"), text: $title).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                Picker(tr("Circle"), selection: $circleId) { ForEach(circles.circles) { Text($0.name).tag($0.id) } }
                Toggle(isOn: $openMic) { T("Everyone can speak").font(.hs(14)) }.tint(HS.gold)
                GoldButton(title: "Go live") {
                    guard let c = circles.circles.first(where: { $0.id == circleId }) else { return }
                    Task { await session.create(circle: c, title: title, openMic: openMic); dismiss(); started() }
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).count < 2 || circleId.isEmpty || session.connecting)
                if let n = session.notice { D(n).font(.hs(12)).foregroundStyle(HS.gold) }
            }.padding(24)
        }
        .onAppear { circleId = circles.circles.first?.id ?? "" }
    }
}

struct LiveRoomScreen: View {
    @ObservedObject private var s = LiveRoomSession.shared
    @ObservedObject private var blocks = BlockList.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View { TeenGuard(screen: "LiveRoomScreen") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 16) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.scaled(18)).foregroundStyle(HS.text).frame(width: 44, height: 44) }
                        .accessibilityLabel(tr("Close"))
                    Spacer()
                    D(s.title).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    Menu {
                        Menu(tr("Report this room")) {
                            ForEach(LiveRoomSession.reportReasons, id: \.id) { why in
                                Button(tr(why.label)) { Task { await s.report(circle: s.circleId, rid: s.rid, uid: "", reason: why.id) } }
                            }
                        }
                    } label: { Image(systemName: "ellipsis").font(.scaled(18)).foregroundStyle(HS.text).frame(width: 44, height: 44) }
                    .accessibilityLabel(tr("More"))
                }
                .padding(.top, 50)
                if s.encrypted {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").font(.scaled(10)).accessibilityHidden(true)
                        T("End-to-end encrypted").font(.hs(11, .semibold))
                    }
                    .foregroundStyle(HS.textMuted)
                    .accessibilityElement(children: .combine)
                }
                if let n = s.notice { D(n).font(.hs(12)).foregroundStyle(HS.gold).onTapGesture { s.notice = nil } }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 16) {
                        ForEach(s.people.filter { !blocks.isBlocked($0.id) }) { p in
                            VStack(spacing: 6) {
                                Circle().fill(HS.goldButton.opacity(0.35)).frame(width: 64, height: 64)
                                    .overlay(Text(String(p.name.prefix(1))).font(.hs(24, .semibold)).foregroundStyle(HS.text))
                                    .overlay(Circle().strokeBorder(p.speaking ? HS.gold : .clear, lineWidth: 3))
                                HStack(spacing: 3) {
                                    if !p.mic { Image(systemName: "mic.slash.fill").font(.scaled(10)).foregroundStyle(HS.textMuted) }
                                    D(p.name).font(.hs(12)).foregroundStyle(HS.text).lineLimit(1)
                                }
                                if p.cantDecrypt {
                                    T("Can't decrypt audio from this person").font(.hs(10)).foregroundStyle(HS.gold)
                                        .multilineTextAlignment(.center).lineLimit(3)
                                }
                            }
                            // Long-press someone to report what they said, or block them (hidden here and in room lists).
                            .contextMenu {
                                if p.id != "me" {
                                    Menu(tr("Report")) {
                                        ForEach(LiveRoomSession.reportReasons, id: \.id) { why in
                                            Button(tr(why.label)) { Task { await s.report(circle: s.circleId, rid: s.rid, uid: p.id, reason: why.id) } }
                                        }
                                    }
                                    Button(tr("Block this person"), role: .destructive) { blocks.block(p.id, name: p.name) }
                                }
                            }
                        }
                    }.padding(.horizontal, 20)
                }
                HStack(spacing: 10) {
                    ForEach(["🙏", "❤️", "🙌", "👏", "🔥"], id: \.self) { e in Button(e) { Task { await s.react(e) } }.font(.scaled(26)) }
                }
                HStack(spacing: 12) {
                    if s.canSpeak {
                        Button { Task { await s.toggleMic() } } label: {
                            Label(tr(s.micOn ? "Mute" : "Unmute"), systemImage: s.micOn ? "mic.fill" : "mic.slash.fill").font(.hs(15, .semibold))
                                .foregroundStyle(HS.onGold).padding(.horizontal, 18).padding(.vertical, 12).background(GoldSatin(shape: Capsule()))
                        }
                    } else {
                        Button { Task { await s.raiseHand() } } label: {
                            Label(tr(s.handUp ? "Lower hand" : "Raise hand"), systemImage: "hand.raised").font(.hs(15, .semibold))
                                .foregroundStyle(HS.text).padding(.horizontal, 18).padding(.vertical, 12).background(Capsule().fill(HS.overlay(0.08)))
                        }
                    }
                    Button { Task { if s.isHost { await s.end() } else { await s.leave() }; dismiss() } } label: {
                        T(s.isHost ? "End room" : "Leave").font(.hs(15, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 12).background(Capsule().fill(Color(hex: 0xF43F5E)))
                    }
                }
                .padding(.bottom, 30)
            }
        }
        .onChange(of: s.inRoom) { on in if !on { dismiss() } }
    }
}
