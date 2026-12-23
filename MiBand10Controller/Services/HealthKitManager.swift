import Foundation
import Combine
import HealthKit

enum HealthKitServiceError: Error, LocalizedError {
    case unavailable
    case authorizationDenied

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Apple Health không khả dụng trên thiết bị này."
        case .authorizationDenied:
            return "Chưa được cấp quyền ghi dữ liệu vào Apple Health."
        }
    }
}

@MainActor
final class HealthKitManager: ObservableObject {
    @Published private(set) var isAvailable: Bool = HKHealthStore.isHealthDataAvailable()
    @Published private(set) var isAuthorized: Bool = false

    private let store = HKHealthStore()

    private var writeTypes: Set<HKSampleType> {
        var set = Set<HKSampleType>()
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { set.insert(steps) }
        if let hr = HKObjectType.quantityType(forIdentifier: .heartRate) { set.insert(hr) }
        if let spo2 = HKObjectType.quantityType(forIdentifier: .oxygenSaturation) { set.insert(spo2) }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { set.insert(energy) }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { set.insert(sleep) }
        return set
    }

    private var readTypes: Set<HKObjectType> {
        Set(writeTypes.map { $0 as HKObjectType })
    }

    func requestAuthorization() async throws {
        guard isAvailable else {
            throw HealthKitServiceError.unavailable
        }
        try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
        isAuthorized = true
    }

    /// Writes today's Mi Band 10 metrics into Apple Health with deduplication metadata keys.
    func syncToHealthKit(snapshot: HealthSnapshot) async throws -> Int {
        guard isAvailable else {
            throw HealthKitServiceError.unavailable
        }
        if !isAuthorized {
            try await requestAuthorization()
        }

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let dayKey = dayFormatter.string(from: snapshot.today.date)
        var samples: [HKSample] = []

        // 1. Step count (daily total)
        if snapshot.today.steps > 0, let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) {
            let start = Calendar.current.startOfDay(for: snapshot.today.date)
            let end = max(start.addingTimeInterval(60), snapshot.today.date)
            let qty = HKQuantity(unit: .count(), doubleValue: Double(snapshot.today.steps))
            samples.append(HKQuantitySample(
                type: stepType,
                quantity: qty,
                start: start,
                end: end,
                metadata: [
                    HKMetadataKeyExternalUUID: "miband10-steps-\(dayKey)",
                    HKMetadataKeyDeviceName: "Xiaomi Smart Band 10"
                ]
            ))
        }

        // 2. Active energy burned (kcal)
        if snapshot.today.caloriesKcal > 0, let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
            let start = Calendar.current.startOfDay(for: snapshot.today.date)
            let end = max(start.addingTimeInterval(60), snapshot.today.date)
            let qty = HKQuantity(unit: .kilocalorie(), doubleValue: Double(snapshot.today.caloriesKcal))
            samples.append(HKQuantitySample(
                type: energyType,
                quantity: qty,
                start: start,
                end: end,
                metadata: [
                    HKMetadataKeyExternalUUID: "miband10-kcal-\(dayKey)",
                    HKMetadataKeyDeviceName: "Xiaomi Smart Band 10"
                ]
            ))
        }

        // 3. Heart rate samples
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let unit = HKUnit.count().unitDivided(by: .minute())
            for sample in snapshot.heartRateSamples {
                let qty = HKQuantity(unit: unit, doubleValue: Double(sample.bpm))
                let tsKey = Int(sample.timestamp.timeIntervalSince1970)
                samples.append(HKQuantitySample(
                    type: hrType,
                    quantity: qty,
                    start: sample.timestamp,
                    end: sample.timestamp,
                    metadata: [
                        HKMetadataKeyExternalUUID: "miband10-hr-\(tsKey)",
                        HKMetadataKeyDeviceName: "Xiaomi Smart Band 10"
                    ]
                ))
            }
        }

        // 4. SpO2 samples (0.0 ... 1.0)
        if let spo2Type = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation) {
            for sample in snapshot.spo2Samples {
                let fraction = Double(sample.percentage) / 100.0
                let qty = HKQuantity(unit: .percent(), doubleValue: fraction)
                let tsKey = Int(sample.timestamp.timeIntervalSince1970)
                samples.append(HKQuantitySample(
                    type: spo2Type,
                    quantity: qty,
                    start: sample.timestamp,
                    end: sample.timestamp,
                    metadata: [
                        HKMetadataKeyExternalUUID: "miband10-spo2-\(tsKey)",
                        HKMetadataKeyDeviceName: "Xiaomi Smart Band 10"
                    ]
                ))
            }
        }

        // 5. Sleep analysis segments (iOS 16+ stages)
        if let sleepSession = snapshot.latestSleep, let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
            for segment in sleepSession.segments {
                let value: Int
                switch segment.stage {
                case .deep: value = HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                case .light: value = HKCategoryValueSleepAnalysis.asleepCore.rawValue
                case .rem: value = HKCategoryValueSleepAnalysis.asleepREM.rawValue
                case .awake: value = HKCategoryValueSleepAnalysis.awake.rawValue
                }
                let key = "miband10-sleep-\(Int(segment.start.timeIntervalSince1970))-\(segment.stage.rawValue)"
                samples.append(HKCategorySample(
                    type: sleepType,
                    value: value,
                    start: segment.start,
                    end: segment.end,
                    metadata: [
                        HKMetadataKeyExternalUUID: key,
                        HKMetadataKeyDeviceName: "Xiaomi Smart Band 10"
                    ]
                ))
            }
        }

        guard !samples.isEmpty else { return 0 }
        try await store.save(samples)
        return samples.count
    }
}
