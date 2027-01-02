import SwiftUI
import ImageIO

/// Decode photos only for the exact goal the user picked. The list for Settings needs titles and years only.
struct VisionHome {
    struct Choice: Decodable, Identifiable {
        let id: UUID
        let title: String
        let year: Int
    }
    private struct Index: Decodable {
        let goals: [Row]
    }
    private struct Row: Decodable {
        let choice: Choice
        let featured: VisionGoal?

        init(from decoder: Decoder) throws {
            choice = try Choice(from: decoder)
            if let id = decoder.userInfo[VisionHome.featuredKey] as? UUID, id == choice.id {
                var goal = try VisionGoal(from: decoder)
                if !VisionGoal.metrics.contains(goal.metric) { goal.metric = "Manual" }
                featured = goal
            } else {
                featured = nil
            }
        }
    }
    private static let featuredKey = CodingUserInfoKey(rawValue: "featuredVision")!
    let empty: Bool
    let goal: VisionGoal?
    let choices: [Choice]

    init(data: Data?, featuredID: String, picker: Bool = false) throws {
        let decoder = JSONDecoder()
        if !picker { decoder.userInfo[Self.featuredKey] = UUID(uuidString: featuredID) }
        let rows = try data.map { try decoder.decode(Index.self, from: $0).goals } ?? []
        empty = rows.isEmpty
        let matches = rows.compactMap(\.featured)
        goal = matches.count == 1 ? matches.first : nil
        if picker {
            let entries = rows.map(\.choice)
            let byID = Dictionary(grouping: entries, by: \.id)
            choices = entries.filter { byID[$0.id]?.count == 1 }.sorted { $0.year > $1.year }
        } else {
            choices = []
        }
    }
}

struct VisionMeter {
    let value: Int
    let total: Int
    let unit: String
    let segmented: Bool
}

extension VisionGoal {
    func homeMeter(_ recorded: Int) -> VisionMeter? {
        if route != nil || metric != "Manual" {
            return VisionMeter(value: progress(recorded), total: total, unit: measure, segmented: false)
        }
        if !milestones.isEmpty {
            return VisionMeter(value: progress(0), total: total, unit: total == 1 ? "milestone" : "milestones", segmented: true)
        }
        // A title alone isn't a one-milestone plan. Count only adopted actions.
        if !finished, let guide, !guide.isEmpty {
            return VisionMeter(value: guideChecks.intersection(guide).count, total: guide.count,
                               unit: guide.count == 1 ? "action" : "actions", segmented: true)
        }
        return nil
    }
}

private struct VisionPreview {
    let home: VisionHome
    let image: UIImage?

    init(home: VisionHome) {
        self.home = home
        if let data = home.goal?.photo, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 800
           ] as CFDictionary) {
            image = UIImage(cgImage: thumbnail)
        } else {
            image = nil
        }
    }
}

private struct VisionSource<Content: View>: View {
    struct Request: Equatable {
        let account: String
        let featuredID: String
        let data: Data?
        let picker: Bool
    }

    let featuredID: String
    let picker: Bool
    let content: (VisionPreview?) -> Content
    @SealedStorage("visionBoard.v1") private var data: Data?
    @SealedStorage("accountUid") private var account = ""
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var lock = AppLock.shared
    @State private var result: (Request, VisionPreview)?

    private var request: Request? {
        guard phase == .active, !lock.locked, UIApplication.shared.isProtectedDataAvailable,
              !PhoneProfiles.switching, (UserDefaults.hs as? SealedDefaults)?.isOpen(.fg) == true else { return nil }
        return Request(account: account, featuredID: featuredID, data: data, picker: picker)
    }

    var body: some View {
        let current = request
        content(result?.0 == current ? result?.1 : nil)
            .task(id: current) {
                guard let current else { result = nil; return }
                guard result?.0 != current else { return }
                let preview = await Task.detached(priority: .utility) { () -> VisionPreview? in
                    guard let home = try? VisionHome(data: current.data, featuredID: current.featuredID,
                                                     picker: current.picker) else { return nil }
                    return VisionPreview(home: home)
                }.value
                guard !Task.isCancelled, current == request else { return }
                result = preview.map { (current, $0) }
            }
    }
}

private let homeGold = Color(hex: 0xFFDA94)
private let homeForest = Color(hex: 0x14201D)

struct VisionHomeCard: View {
    let featuredGoalId: String
    var body: some View {
        VisionSource(featuredID: featuredGoalId, picker: false) { preview in
            VisionBoardLauncher(featuredGoalId: featuredGoalId) {
                VisionBanner(preview: preview)
            }
        }
        .padding(.horizontal, 16)
    }
}

private struct VisionBanner: View {
    let preview: VisionPreview?
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var log = ActivityLog.shared
    @ObservedObject private var coach = CoachLog.shared
    private var goal: VisionGoal? { preview?.home.goal }

    private var meter: VisionMeter? {
        guard let goal else { return nil }
        if goal.metric == "Manual" || goal.route != nil { return goal.homeMeter(0) }
        let counts = VisionBook.counts(goal.year, store: store, steps: steps, log: log, coach: coach)
        return goal.homeMeter(counts[goal.metric] ?? 0)
    }

    private var stock: String {
        switch goal?.category {
        case "Family": return "vision_1.jpg"
        case "Travel": return "vision_2.jpg"
        case "Career", "Business", "Education": return "vision_3.jpg"
        case "Finances": return "vision_4.jpg"
        case "Health", "Wellness": return "vision_5.jpg"
        default: return goal == nil ? "vision_sun.jpg" : "vision_5.jpg"
        }
    }

    private func caption(_ meter: VisionMeter?) -> String {
        if let meter { return "\(meter.value.formatted()) \(tr("of")) \(meter.total.formatted()) \(tr(meter.unit))" }
        if let goal { return tr(goal.finished ? "Achieved" : "View goal") }
        return tr("Keep your goals in sight")
    }

    var body: some View {
        let heading = goal?.title ?? tr(preview?.home.empty == true ? "Set your first goal" : "Open my board")
        let meter = self.meter
        let outline = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Label(tr("Vision Board"), systemImage: "square.grid.2x2")
                .font(.hs(14, .semibold)).foregroundStyle(homeGold)
            Text(verbatim: heading)
                .font(.custom("Fraunces-SemiBold", size: 22)).foregroundStyle(Color(hex: 0xFFFBF2))
                .lineLimit(2).padding(.top, 8)
            Text(verbatim: caption(meter)).font(.hs(13)).foregroundStyle(.white).padding(.top, 5)
            if let meter {
                VisionBar(meter: meter).frame(height: 5).padding(.top, 11)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .padding(.leading, 18).padding(.vertical, 16)
        .padding(.trailing, 98)
        .frame(maxWidth: .infinity, minHeight: 135, alignment: .leading)
        .background {
            GeometryReader { bounds in
                let photo = preview?.image.map { Image(uiImage: $0) } ?? Image(stock)
                ZStack(alignment: .trailing) {
                    homeForest
                    photo.resizable().scaledToFill().frame(width: bounds.size.width * 0.68, height: bounds.size.height)
                        .clipped().accessibilityHidden(true)
                    LinearGradient(colors: [homeForest, homeForest.opacity(0.91), homeForest.opacity(0.68), homeForest.opacity(0.10)],
                                   startPoint: .leading, endPoint: .trailing)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "arrow.forward").font(.hs(16, .medium)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(.black.opacity(0.48), in: Circle()).padding(14)
                .accessibilityHidden(true)
        }
        .clipShape(outline)
        .overlay(outline.strokeBorder(homeGold.opacity(0.23), lineWidth: 1))
        .contentShape(outline)
        .accessibilityElement(children: .combine)
    }
}

private struct VisionBar: View {
    let meter: VisionMeter
    var body: some View {
        GeometryReader { bounds in
            let track = Color.white.opacity(0.29)
            let width = bounds.size.width * 0.66
            if meter.segmented && meter.total <= 12 {
                HStack(spacing: 4) {
                    ForEach(0..<meter.total, id: \.self) { i in
                        Capsule().fill(i < meter.value ? homeGold : track)
                    }
                }.frame(width: width)
            } else {
                let fraction = min(1, max(0, CGFloat(meter.value) / CGFloat(meter.total)))
                Capsule().fill(track).frame(width: width).overlay(alignment: .leading) {
                    Capsule().fill(homeGold).frame(width: width * fraction)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct VisionFeaturedGoalPicker: View {
    @Binding var selected: String
    @State private var choosing = false

    var body: some View {
        VisionSource(featuredID: "", picker: true) { preview in
            let choices = preview?.home.choices ?? []
            let choice = choices.first { $0.id == UUID(uuidString: selected) }
            return VStack(spacing: 0) {
                Toggle(isOn: Binding(get: { choice != nil }, set: { enabled in
                    if enabled { choosing = true } else { selected = "" }
                })) {
                    HStack(spacing: 10) {
                        Image(systemName: "photo").frame(width: 19).foregroundStyle(HS.gold)
                        VStack(alignment: .leading, spacing: 3) {
                            T("Show featured goal").font(.hs(14, .medium)).foregroundStyle(HS.text)
                            T(preview?.home.empty == true ? "Add a goal to your board first." : "Include its title, photo and milestones.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 8)
                    }
                }.tint(HS.goldButton).frame(minHeight: 56).disabled(choices.isEmpty)
                if let choice, choices.count > 1 {
                    Button { choosing = true } label: {
                        HStack {
                            Text(verbatim: "\(choice.year) · \(choice.title)").lineLimit(2)
                            Spacer()
                            Image(systemName: "chevron.down")
                        }
                        .frame(minHeight: 48).contentShape(Rectangle()).font(.hs(15)).foregroundStyle(HS.gold)
                    }.buttonStyle(.plain).accessibilityHint(tr("Choose a goal"))
                }
            }
            .confirmationDialog(tr("Choose a goal"), isPresented: $choosing, titleVisibility: .visible) {
                ForEach(choices) { item in
                    Button { selected = item.id.uuidString } label: { Text(verbatim: "\(item.year) · \(item.title)") }
                }
                Button(tr("Cancel"), role: .cancel) {}
            }
        }
    }
}
