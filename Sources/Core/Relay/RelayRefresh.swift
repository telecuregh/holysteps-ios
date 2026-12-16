import Foundation
import BackgroundTasks
import UserNotifications

/// Picks up new end-to-end encrypted items for the groups this phone is in: when the app opens, every 30 seconds while
/// it is open (so a member waiting to join gets the group quickly), and in the background when iOS allows it
/// (BGAppRefreshTask; iOS decides when). There is no push (owner decision 5): new items raise a local notification
/// with generic text, never in Teen Mode or a Kids Profile (the relay doesn't run there at all).
@MainActor
final class RelaySync {
    static let shared = RelaySync()
    private var loop: Task<Void, Never>?
    private var running = false

    /// One pass over every group. Returns how many new items came from other members.
    @discardableResult
    func syncAll() async -> Int {
        guard !running, !KidsMode.active, !TeenProfile.isTeen else { return 0 }
        running = true
        defer { running = false }
        let groups = await RelayGroups.shared.syncAll(force: true)
        return groups + (await RelayDocs.shared.syncAll())
    }

    /// While the app is on screen.
    func startForeground() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncAll()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    func stopForeground() { loop?.cancel(); loop = nil }
}

enum RelayRefresh {
    static let taskId = "com.holysteps.app.relay"
    /// Off by default: the notification shows only "New in your group", never who wrote or what.
    static let previewKey = "relay.notifyPreview"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task { @MainActor in
                let n = await RelaySync.shared.syncAll()
                if n > 0 { notify(count: n) }
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        guard !TeenProfile.isTeen, !KidsMode.active else { return }
        let r = BGAppRefreshTaskRequest(identifier: taskId)
        r.earliestBeginDate = Date().addingTimeInterval(20 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// A local notification with generic text (contract 7): no name, no content.
    @MainActor static func notify(count: Int) {
        guard !TeenProfile.isTeen, !KidsMode.active else { return }
        let n = UNMutableNotificationContent()
        n.title = tr("HolySteps")
        n.body = count == 1 ? tr("New in your group") : tr("New in your groups")
        n.sound = .default
        n.userInfo = ["route": "tab:3"]
        n.threadIdentifier = "relay"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "relay.new", content: n, trigger: nil))
    }
}
