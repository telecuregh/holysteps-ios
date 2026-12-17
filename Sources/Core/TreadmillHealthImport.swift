import Foundation
import HealthKit

/// "From an app": the treadmill maker's own app (Peloton, iFit, Kinomap, Zwift, Apple Fitness, Samsung Health ...) writes the
/// workout to Apple Health; HolySteps reads it, read-only, and keeps the chosen one in its own walk history. Walking and running
/// workouts of the last 30 days that are indoor (or not marked as outdoor). Distance, heart rate and calories are read only when the
/// workout has them. Permission is asked when the person taps Choose a workout (after the app's own Health explainer). Nothing is
/// written to Apple Health and nothing leaves the phone. Steps are not added to the day's total: Health already counts whatever
/// the source wrote.
@MainActor
final class TreadmillHealthImport: ObservableObject {
    static let shared = TreadmillHealthImport()

    @Published private(set) var workouts: [ImportableWorkout] = []
    @Published private(set) var loading = false
    /// A load finished (even with nothing in it), so the screen can say "no workouts found" instead of nothing.
    @Published private(set) var loaded = false

    private let health = HKHealthStore()
    private static let importedKey = "treadmillImportedWorkouts"

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
    }

    static var importedIds: Set<String> { Set(UserDefaults.hs.stringArray(forKey: importedKey) ?? []) }

    /// Tap of "Choose a workout": explain, ask (iPhone shows its sheet only once per kind), then read.
    func open() async {
        guard available, !loading else { return }
        guard await AppleHealthIntro.shared.confirm() else { return }
        loading = true; defer { loading = false }
        do { try await health.requestAuthorization(toShare: [], read: readTypes) } catch { loaded = true; return }
        workouts = await recent()
        loaded = true
    }

    private func recent() async -> [ImportableWorkout] {
        let since = Calendar.current.date(byAdding: .day, value: -WorkoutImport.maxAgeDays, to: Date()) ?? Date()
        let all: [HKWorkout] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: .workoutType(), predicate: HKQuery.predicateForSamples(withStart: since, end: Date()),
                                  limit: 100, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, s, _ in
                cont.resume(returning: s as? [HKWorkout] ?? [])
            }
            health.execute(q)
        }
        let mine = Bundle.main.bundleIdentifier ?? ""
        let candidates: [ImportableWorkout] = all.compactMap { w in
            guard w.workoutActivityType == .walking || w.workoutActivityType == .running else { return nil }
            // Marked outdoor: it is a street walk, not a treadmill one.
            let indoor = (w.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue
            if indoor == false { return nil }
            // HolySteps' own saves are not written to Health, but never offer a workout this app wrote.
            if w.sourceRevision.source.bundleIdentifier == mine { return nil }
            let dist = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
            let hr = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            return ImportableWorkout(id: w.uuid.uuidString, start: w.startDate, end: w.endDate, distanceM: dist, avgHr: hr.map { Int($0.rounded()) },
                                     kcal: kcal, indoor: indoor == true, source: w.sourceRevision.source.name)
        }
        let saved = WalkStore.shared.walks.map { (start: $0.start, end: $0.end) }
        return WorkoutImport.choices(candidates, savedIds: Self.importedIds, saved: saved)
    }

    /// Keeps the chosen workout as an indoor walk in the walk history. It will not be offered again.
    @discardableResult
    func add(_ w: ImportableWorkout) -> WalkRecord {
        let strideM = WalkBody.current.strideM
        let dist = w.distanceM ?? 0
        let active = w.durationSec
        let avg = active > 0 ? dist / Double(active) * 3.6 : 0
        var bands = [0, 0, 0, 0, 0]
        bands[TreadmillMath.bandIndex(kmh: avg)] = active
        let kcal = w.kcal ?? WalkEnergy.activeKcal(met: WalkEnergy.met(kmh: avg, treadmill: true), kg: WalkBody.current.kg, seconds: Double(active))
        let r = WalkRecord(id: UUID().uuidString, start: w.start, end: w.end, outdoor: false, planId: "free", activeSec: active, stillSec: 0,
                           distanceM: Int(dist.rounded()), steps: TreadmillMath.estimatedSteps(distanceM: dist, strideM: strideM), bandSec: bands,
                           avgKmh: avg, kcal: Int(kcal.rounded()), route: [], prayer: nil, autoPause: true)
        WalkStore.shared.add(r)
        ActivityLog.shared.add(.walk)
        var ids = UserDefaults.hs.stringArray(forKey: Self.importedKey) ?? []
        ids.append(w.id)
        UserDefaults.hs.set(Array(ids.suffix(500)), forKey: Self.importedKey)
        workouts.removeAll { $0.id == w.id }
        FeatureUse.shared.use("Treadmill")
        return r
    }
}
