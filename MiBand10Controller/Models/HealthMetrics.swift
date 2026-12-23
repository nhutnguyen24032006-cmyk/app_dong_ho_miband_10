import Foundation

struct DailyHealthSummary: Codable, Identifiable, Equatable {
    var id: Date { Calendar.current.startOfDay(for: date) }
    var date: Date
    var steps: Int
    var stepGoal: Int
    var caloriesKcal: Int
    var distanceMeters: Int
    var standingHours: Int
    var latestHeartRate: Int?
    var restingHeartRate: Int?
    var latestSpO2: Int?
    var stressLevel: Int?

    var stepProgress: Double {
        guard stepGoal > 0 else { return 0 }
        return min(Double(steps) / Double(stepGoal), 1.0)
    }

    var distanceKm: Double {
        Double(distanceMeters) / 1000.0
    }
}

struct HeartRateSample: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let bpm: Int

    init(id: UUID = UUID(), timestamp: Date, bpm: Int) {
        self.id = id
        self.timestamp = timestamp
        self.bpm = bpm
    }
}

struct SpO2Sample: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let percentage: Int

    init(id: UUID = UUID(), timestamp: Date, percentage: Int) {
        self.id = id
        self.timestamp = timestamp
        self.percentage = percentage
    }
}

struct HourlyStepSample: Codable, Identifiable, Equatable {
    let id: UUID
    let hour: Int
    let steps: Int

    init(id: UUID = UUID(), hour: Int, steps: Int) {
        self.id = id
        self.hour = hour
        self.steps = steps
    }
}

enum SleepStageType: String, Codable, CaseIterable, Equatable {
    case deep
    case light
    case rem
    case awake

    var displayName: String {
        switch self {
        case .deep: return "Ngủ sâu"
        case .light: return "Ngủ nông"
        case .rem: return "REM"
        case .awake: return "Thức giấc"
        }
    }
}

struct SleepSegment: Codable, Identifiable, Equatable {
    let id: UUID
    let start: Date
    let end: Date
    let stage: SleepStageType

    init(id: UUID = UUID(), start: Date, end: Date, stage: SleepStageType) {
        self.id = id
        self.start = start
        self.end = end
        self.stage = stage
    }

    var durationMinutes: Int {
        max(0, Int(end.timeIntervalSince(start) / 60))
    }
}

struct SleepSession: Codable, Identifiable, Equatable {
    let id: UUID
    let startTime: Date
    let endTime: Date
    let segments: [SleepSegment]

    init(id: UUID = UUID(), startTime: Date, endTime: Date, segments: [SleepSegment]) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.segments = segments
    }

    var deepMinutes: Int {
        segments.filter { $0.stage == .deep }.reduce(0) { $0 + $1.durationMinutes }
    }

    var lightMinutes: Int {
        segments.filter { $0.stage == .light }.reduce(0) { $0 + $1.durationMinutes }
    }

    var remMinutes: Int {
        segments.filter { $0.stage == .rem }.reduce(0) { $0 + $1.durationMinutes }
    }

    var awakeMinutes: Int {
        segments.filter { $0.stage == .awake }.reduce(0) { $0 + $1.durationMinutes }
    }

    var totalMinutes: Int {
        deepMinutes + lightMinutes + remMinutes
    }

    var formattedDuration: String {
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        return "\(h)g \(m)p"
    }

    var sleepScore: Int {
        guard totalMinutes > 0 else { return 0 }
        let durationScore = min(Double(totalMinutes) / 480.0, 1.0) * 55.0
        let deepRatio = Double(deepMinutes) / Double(totalMinutes)
        let remRatio = Double(remMinutes) / Double(totalMinutes)
        let deepScore = min(deepRatio / 0.22, 1.0) * 25.0
        let remScore = min(remRatio / 0.20, 1.0) * 20.0
        let awakePenalty = Double(min(awakeMinutes, 40)) * 0.25
        return max(0, min(100, Int((durationScore + deepScore + remScore - awakePenalty).rounded())))
    }
}

struct HealthSnapshot: Codable, Equatable {
    var today: DailyHealthSummary
    var hourlySteps: [HourlyStepSample]
    var heartRateSamples: [HeartRateSample]
    var spo2Samples: [SpO2Sample]
    var latestSleep: SleepSession?
    var weeklyHistory: [DailyHealthSummary]

    static let empty = HealthSnapshot(
        today: DailyHealthSummary(
            date: Date(),
            steps: 0,
            stepGoal: 8000,
            caloriesKcal: 0,
            distanceMeters: 0,
            standingHours: 0,
            latestHeartRate: nil,
            restingHeartRate: nil,
            latestSpO2: nil,
            stressLevel: nil
        ),
        hourlySteps: [],
        heartRateSamples: [],
        spo2Samples: [],
        latestSleep: nil,
        weeklyHistory: []
    )
}
