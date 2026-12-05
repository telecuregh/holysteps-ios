import SwiftUI

/// Android's BibleStudies: 61 studies read by Grace, bundled as bible_studies.json (the same file Android ships).
/// Contested subjects are in three parts ("What Scripture says", "How Christians understand it", "Questions for
/// you") spoken inside each script, so the schema is unchanged. Each plays in the Sanctuary player from Grace's pack
/// "j_<id>". Who Is Jesus? and Prayer, shared by every tradition, are free; the rest come with the Faith plan.
enum BibleStudies {
    struct Study: Identifiable { let id, title, subtitle, group: String; let minutes: Int; let script: String }
    static let free: Set<String> = ["study_who_is_jesus", "study_prayer"]
    static let groups = ["Knowing God", "Salvation and new life", "Growing as a believer", "Heart and character",
                         "Hard seasons", "Relationships", "Life and purpose", "The church and the future", "Great Bible people"]
    static let all: [Study] = {
        guard let d = Bundle.main.resourceData("bible_studies.json"),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let arr = o["studies"] as? [[String: Any]] else { return [] }
        return arr.compactMap { s in
            guard let id = s["id"] as? String, let t = s["title"] as? String, let sc = s["script"] as? String else { return nil }
            return Study(id: id, title: t, subtitle: s["subtitle"] as? String ?? "", group: s["group"] as? String ?? "", minutes: s["minutes"] as? Int ?? 6, script: sc)
        }
    }()
    @MainActor static func locked(_ s: Study) -> Bool { !free.contains(s.id) && !AccountStore.shared.canUse(.sanctuaryFull) }
    static func session(_ s: Study) -> AudioPrayerSession {
        AudioPrayerSession(id: s.id, title: s.title, durationSeconds: s.minutes * 60, category: "Bible study", script: s.script)
    }
}

struct BibleStudiesView: View {
    @State private var group = BibleStudies.groups[0]
    @State private var playing: BibleStudies.Study?
    @State private var paywall = false
    @State private var done: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "bibleStudiesDone") ?? [])

    private func open(_ s: BibleStudies.Study) { if BibleStudies.locked(s) { paywall = true } else { playing = s } }

    var body: some View {
        ZStack {
            HSBackground()
            if let s = playing {
                AudioPlayerView(session: BibleStudies.session(s), isCompleted: done.contains(s.id),
                                onComplete: { done.insert(s.id); UserDefaults.standard.set(Array(done), forKey: "bibleStudiesDone"); ActivityLog.shared.add(.prayerAudio) },
                                onClose: { playing = nil })
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        T("📖 Bible studies").font(.hs(26)).foregroundStyle(HS.text).padding(.top, 8)
                        D(tr("\(BibleStudies.all.count) studies, read by Grace. King James Version.") + " " + tr("Questions to think about and a prayer in every study."))
                            .font(.hs(13)).foregroundStyle(HS.textMuted)
                        GlassCard(warm: true) {
                            VStack(alignment: .leading, spacing: 8) {
                                T("START HERE · FREE").font(.hs(11, .semibold)).foregroundStyle(HS.gold)
                                ForEach(BibleStudies.all.filter { BibleStudies.free.contains($0.id) }) { s in
                                    Button { open(s) } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                T(s.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                                D(tr(s.subtitle) + " · \(s.minutes) min").font(.hs(12)).foregroundStyle(HS.textMuted)
                                            }
                                            Spacer(); GoldPlayBadge(size: 30)
                                        }
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(BibleStudies.groups, id: \.self) { g in
                                    Button { group = g } label: {
                                        T(g).font(.hs(13, .medium)).foregroundStyle(group == g ? HS.onGold : HS.textMuted)
                                            .padding(.horizontal, 14).padding(.vertical, 7)
                                            .background(Capsule().fill(group == g ? HS.goldFill : AnyShapeStyle(HS.cardFill)))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        ForEach(BibleStudies.all.filter { $0.group == group }) { s in
                            Button { open(s) } label: {
                                GlassCard(padding: 14) {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            T(s.title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                            T(s.subtitle).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2)
                                            D("\(s.minutes) min").font(.hs(11)).foregroundStyle(HS.textSubtle)
                                        }
                                        Spacer(minLength: 6)
                                        if done.contains(s.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(HS.gold) }
                                        else if BibleStudies.locked(s) { D(Feature.sanctuaryFull.lockLabel).font(.hs(10, .semibold)).foregroundStyle(HS.textMuted) } else { GoldPlayBadge(size: 30) }
                                    }
                                }
                            }.buttonStyle(.plain)
                            // No .lockedLook here: that disables hit-testing on the whole row, which would silently
                            // swallow the tap instead of letting open() show the paywall — the row already shows
                            // its own lock icon/plan tag when BibleStudies.locked(s).
                        }
                        T("Scripture is from the King James Version, read word for word. Write your answers to each study's questions in your Faith Journal.")
                            .font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                    .padding(.horizontal, 20).padding(.bottom, 40)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $paywall) { PlansView(feature: .sanctuaryFull) }
    }
}
