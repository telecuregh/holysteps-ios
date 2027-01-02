import Foundation
import SwiftUI

/// Each sentence and its button are one decision. A hidden metric is never repeated in the greeting.
enum HomeHeroAction: Equatable {
    case walk(remaining: Int?), checkIn, faith, mind, windDown

    static func choose(today: LivingHome.Today, target: Int, hour: Int, metrics: Set<HomeMetric>) -> Self {
        if !(5..<20).contains(hour) { return .windDown }
        let gentle = today.sabbath || today.bodyRest || today.flareOrPain || today.takeItEasy ||
            today.lowCheckIn || (today.energy ?? 5) <= 2 || target <= 0
        if metrics.contains(.fitness), !gentle, !today.workedOutToday, today.stepsToday < target {
            return .walk(remaining: today.stepsToday > 0 ? target - today.stepsToday : nil)
        }
        if !gentle, metrics.contains(.faith), !today.prayedToday || !today.faith {
            return today.faith ? .faith : .mind
        }
        return .checkIn
    }

    var prompt: String {
        switch self {
        case .walk(let remaining):
            guard let remaining else { return tr("Begin with a short walk.") }
            if remaining == 1 { return tr("One step to your goal.") }
            return tr("{0} steps to your goal.").replacingOccurrences(of: "{0}", with: remaining.formatted())
        case .checkIn: return tr("How are you feeling today?")
        case .faith: return tr("Take a moment for prayer.")
        case .mind: return tr("Take a moment for yourself.")
        case .windDown: return tr("Take a moment to rest.")
        }
    }

    var title: String {
        switch self {
        case .walk: "Start a walk"
        case .checkIn: "Check in"
        case .faith: "Pray"
        case .mind: "Daily Reflection"
        case .windDown: "Wind down"
        }
    }
}

struct HomeHero: View {
    let clock: Date
    let hour: Int
    let name: String
    let safeTop: CGFloat
    let action: HomeHeroAction
    let unread: Bool
    let perform: () -> Void
    let scan: () -> Void
    let search: () -> Void
    let notifications: () -> Void

    private var greeting: Text {
        let format = hour < 5 || hour >= 21 ? "Good night, {0}" :
            hour < 12 ? "Good morning, {0}" : hour < 17 ? "Good afternoon, {0}" : "Good evening, {0}"
        let parts = tr(format).components(separatedBy: "{0}")
        guard parts.count == 2 else { return D(tr(format)) }
        return D(parts[0]) + D(name).font(.accent(29)).foregroundColor(Color(hex: 0xFFDA92)) + D(parts[1])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Image("brand_logo").resizable().scaledToFit().frame(width: 27, height: 27)
                    .clipShape(Circle()).padding(.trailing, 7).accessibilityHidden(true)
                D("HolySteps").font(.custom("Fraunces-SemiBold", size: 20))
                    .lineLimit(1).minimumScaleFactor(0.68)
                Spacer(minLength: 0)
                control("qrcode.viewfinder", label: "Scan a QR code", action: scan)
                control("magnifyingglass", label: "Search", action: search)
                control("bell", label: unread ? "Notifications, new" : "Notifications", action: notifications, badge: unread)
            }
            .padding(.top, safeTop).padding(.trailing, 11)
            D(clock.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(I18n.shared.locale)).uppercased(with: I18n.shared.locale))
                .font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(Color(hex: 0xF3E2C3)).padding(.top, 10)
            greeting.font(.custom("Fraunces-SemiBold", size: 28))
                .minimumScaleFactor(0.82).padding(.top, 5).padding(.trailing, 24)
                .accessibilityAddTraits(.isHeader)
            D(action.prompt).font(.hs(15)).padding(.top, 6).padding(.trailing, 52)
            Button(action: perform) {
                HStack(spacing: 13) {
                    T(action.title).font(.hs(15, .bold))
                    Image(systemName: "arrow.forward").font(.scaled(16, weight: .semibold))
                }
                .padding(.horizontal, 19).padding(.vertical, 8).frame(minHeight: 45)
                .foregroundStyle(Color(hex: 0x30200B))
                .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0xFFE6AB), Color(hex: 0xEDC174)],
                                                           startPoint: .leading, endPoint: .trailing)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).accessibilityIdentifier("home-primary")
            .padding(.top, 13).padding(.trailing, 20)
        }
        .foregroundStyle(.white)
        .padding(.leading, 21).padding(.bottom, 15)
        .background { backdrop }
    }

    private var backdrop: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let shade = Color(hex: 0x101915)
            let width = max(size.width * 0.76, size.height * 768 / 1376)
            let height = width * 1376 / 768
            ZStack(alignment: .topLeading) {
                shade
                Image("welcome_path").resizable().scaledToFill().frame(width: width, height: height)
                    .offset(x: size.width * 0.805 - width / 2, y: (size.height - height) * 0.325)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                LinearGradient(stops: [.init(color: shade, location: 0.425),
                                       .init(color: shade.opacity(0.83), location: 0.54),
                                       .init(color: shade.opacity(0.46), location: 0.66),
                                       .init(color: shade.opacity(0.04), location: 0.80)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(stops: [.init(color: Color.black.opacity(0.6), location: 0),
                                       .init(color: .clear, location: 0.45),
                                       .init(color: .black.opacity(0.2), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: size.width, height: size.height).clipped()
        }.accessibilityHidden(true).allowsHitTesting(false)
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void, badge: Bool = false) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.scaled(16))
                .frame(width: 36, height: 36)
                .background(Circle().fill(.black.opacity(0.43)))
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(Color(hex: 0xFFD991)).frame(width: 8, height: 8).padding(4) }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(tr(label))
    }
}
