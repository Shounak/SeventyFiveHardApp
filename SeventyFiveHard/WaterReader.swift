import Foundation
import HealthKit
import Observation

@Observable
final class WaterReader {
    static let goalFlOz: Double = 128

    private(set) var authStatus: AuthStatus = .unknown
    private var latestReading: (day: Date, ounces: Double)?
    private var refreshGeneration = 0

    enum AuthStatus { case unknown, denied, authorized, unavailable }

    private let store = HKHealthStore()
    private var observerQuery: HKObserverQuery?

    private var waterType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: .dietaryWater)
    }

    func ounces(for day: Date) -> Double {
        guard let latestReading, latestReading.day == day else { return 0 }
        return latestReading.ounces
    }

    func requestAuthorizationAndStartObserving() async {
        guard authStatus == .unknown else { return }
        guard HKHealthStore.isHealthDataAvailable(), let waterType else {
            authStatus = .unavailable
            return
        }
        do {
            try await store.requestAuthorization(toShare: [], read: [waterType])
            authStatus = .authorized
            startObserving(type: waterType)
        } catch {
            authStatus = .denied
        }
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        let today = Calendar.current.startOfDay(for: Date())
        refreshGeneration += 1
        let generation = refreshGeneration
        let ounces = await ouncesOn(date: today) ?? 0
        guard generation == refreshGeneration, !Task.isCancelled else { return }
        latestReading = (today, ounces)
    }

    private func startObserving(type: HKQuantityType) {
        if let existing = observerQuery {
            store.stop(existing)
        }
        let q = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, _, _ in
            Task { await self?.refresh() }
        }
        observerQuery = q
        store.execute(q)
    }

    /// Nil means there is no readable total, including denied access or a failed query.
    /// HealthKit deliberately doesn't distinguish denied read access from missing samples.
    func ouncesOn(date: Date) async -> Double? {
        guard let waterType, authStatus == .authorized else { return nil }
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? date
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let unit = HKUnit.fluidOunceUS()
        return await withCheckedContinuation { continuation in
            let q = HKStatisticsQuery(
                quantityType: waterType,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, stats, error in
                continuation.resume(returning: error == nil ? stats?.sumQuantity()?.doubleValue(for: unit) : nil)
            }
            store.execute(q)
        }
    }
}
