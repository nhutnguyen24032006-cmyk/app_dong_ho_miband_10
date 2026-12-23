import Foundation

@MainActor
final class MockBandEngine {
    private(set) var deviceInfo = BandDeviceInfo(
        name: "Xiaomi Smart Band 10 (Demo)",
        model: "Xiaomi Smart Band 10",
        firmwareVersion: "2.1.48",
        hardwareVersion: "M2457B1",
        macAddress: "C8:5C:CC:10:24:AB",
        batteryLevel: 84,
        isCharging: false,
        lastSyncDate: Date()
    )

    private(set) var watchfaces: [BandWatchface] = [
        BandWatchface(id: "wf_aurora_01", name: "Cực quang Neon", isActive: true, canRemove: false, sizeBytes: 185_400, isCustom: false, previewColorHex: "#00D2F0"),
        BandWatchface(id: "wf_minimal_02", name: "Tối giản Obsidian", isActive: false, canRemove: false, sizeBytes: 98_200, isCustom: false, previewColorHex: "#1E293B"),
        BandWatchface(id: "wf_sport_03", name: "Năng động Pulse", isActive: false, canRemove: true, sizeBytes: 242_800, isCustom: false, previewColorHex: "#F97316"),
        BandWatchface(id: "wf_photo_04", name: "Biển xanh mùa hè", isActive: false, canRemove: true, sizeBytes: 220_504, isCustom: true, previewColorHex: "#0EA5E9")
    ]

    func activateWatchface(id: String) {
        watchfaces = watchfaces.map { face in
            var copy = face
            copy.isActive = (face.id == id)
            return copy
        }
    }

    func deleteWatchface(id: String) {
        watchfaces.removeAll { $0.id == id && $0.canRemove }
        if !watchfaces.contains(where: { $0.isActive }), let first = watchfaces.first {
            activateWatchface(id: first.id)
        }
    }

    func addAndActivateCustomWatchface(id: String, name: String, sizeBytes: Int) {
        var list = watchfaces.map { face -> BandWatchface in
            var copy = face
            copy.isActive = false
            return copy
        }
        list.insert(
            BandWatchface(
                id: id,
                name: name,
                isActive: true,
                canRemove: true,
                sizeBytes: sizeBytes,
                isCustom: true,
                previewColorHex: "#6366F1"
            ),
            at: 0
        )
        watchfaces = list
    }

    func syncHealthSnapshot() -> HealthSnapshot {
        deviceInfo.lastSyncDate = Date()
        let cal = Calendar.current
        let now = Date()
        let startOfDay = cal.startOfDay(for: now)

        let hourlyPattern = [0, 0, 0, 0, 0, 120, 460, 1180, 920, 640, 810, 1050, 740, 520, 490, 620, 870, 0, 0, 0, 0, 0, 0, 0]
        let hourly = (0..<24).map { h in
            HourlyStepSample(hour: h, steps: hourlyPattern[h])
        }
        let totalSteps = hourly.reduce(0) { $0 + $1.steps }

        let hrValues = [62, 60, 59, 61, 64, 70, 78, 86, 75, 72, 74, 82, 76, 71, 69, 73, 72]
        let hrSamples = hrValues.enumerated().compactMap { idx, bpm -> HeartRateSample? in
            guard let ts = cal.date(byAdding: .hour, value: idx, to: startOfDay) else { return nil }
            return HeartRateSample(timestamp: ts, bpm: bpm)
        }

        let spo2Values = [98, 97, 98, 99, 98, 97, 98, 98, 99]
        let spo2Samples = spo2Values.enumerated().compactMap { idx, val -> SpO2Sample? in
            guard let ts = cal.date(byAdding: .hour, value: idx * 2, to: startOfDay) else { return nil }
            return SpO2Sample(timestamp: ts, percentage: val)
        }

        let sleepStart = cal.date(byAdding: .minute, value: -90, to: startOfDay) ?? startOfDay
        let sleepPlan: [(Int, SleepStageType)] = [
            (25, .light), (45, .deep), (55, .light), (30, .rem),
            (10, .awake), (50, .light), (40, .deep), (55, .light),
            (35, .rem), (15, .awake), (45, .light), (25, .deep),
            (30, .rem), (20, .light)
        ]
        var cursor = sleepStart
        var segments: [SleepSegment] = []
        for (mins, stage) in sleepPlan {
            let next = cursor.addingTimeInterval(TimeInterval(mins * 60))
            segments.append(SleepSegment(start: cursor, end: next, stage: stage))
            cursor = next
        }
        let sleepSession = SleepSession(startTime: sleepStart, endTime: cursor, segments: segments)

        let todaySummary = DailyHealthSummary(
            date: now,
            steps: totalSteps,
            stepGoal: 8000,
            caloriesKcal: 342,
            distanceMeters: 6180,
            standingHours: 9,
            latestHeartRate: 72,
            restingHeartRate: 60,
            latestSpO2: 98,
            stressLevel: 34
        )

        let historyCounts = [7420, 9130, 6280, 10240, 8110, 5690, totalSteps]
        let weekly = historyCounts.enumerated().map { idx, count in
            let dayOffset = idx - 6
            let d = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
            return DailyHealthSummary(
                date: d,
                steps: count,
                stepGoal: 8000,
                caloriesKcal: Int(Double(count) * 0.041),
                distanceMeters: Int(Double(count) * 0.73),
                standingHours: max(5, min(12, count / 900)),
                latestHeartRate: 72,
                restingHeartRate: 60,
                latestSpO2: 98,
                stressLevel: 34
            )
        }

        return HealthSnapshot(
            today: todaySummary,
            hourlySteps: hourly,
            heartRateSamples: hrSamples,
            spo2Samples: spo2Samples,
            latestSleep: sleepSession,
            weeklyHistory: weekly
        )
    }

    func fallbackWeather() -> WeatherReport {
        let cal = Calendar.current
        let now = Date()
        let forecasts = (0..<5).map { offset in
            DailyWeatherForecast(
                date: cal.date(byAdding: .day, value: offset, to: now) ?? now,
                minTempC: 24 + (offset % 2),
                maxTempC: 32 + (offset % 3),
                condition: offset == 2 ? .rain : (offset == 4 ? .cloudy : .partlyCloudy)
            )
        }
        return WeatherReport(
            cityName: "TP. Hồ Chí Minh",
            currentTempC: 31,
            condition: .partlyCloudy,
            humidity: 68,
            aqi: 44,
            updatedAt: now,
            forecasts: forecasts
        )
    }
}
