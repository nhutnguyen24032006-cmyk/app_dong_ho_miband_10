import SwiftUI
import Charts

struct MetricDetailView: View {
    @EnvironmentObject private var appState: AppState
    let category: HealthMetricCategory

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch category {
                case .steps:
                    stepsDetailContent
                case .heartRate:
                    heartRateDetailContent
                case .spo2:
                    spo2DetailContent
                case .sleep:
                    sleepDetailContent
                }
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Steps

    private var stepsDetailContent: some View {
        VStack(spacing: 16) {
            chartCard(title: "Bước chân theo giờ (Hôm nay)") {
                Chart(appState.healthSnapshot.hourlySteps) { sample in
                    BarMark(
                        x: .value("Giờ", sample.hour),
                        y: .value("Bước", sample.steps)
                    )
                    .foregroundStyle(Theme.mint.gradient)
                    .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                        AxisValueLabel {
                            if let h = value.as(Int.self) {
                                Text("\(h)h")
                            }
                        }
                    }
                }
                .frame(height: 210)
            }

            chartCard(title: "Xu hướng 7 ngày gần đây") {
                Chart(appState.healthSnapshot.weeklyHistory) { day in
                    BarMark(
                        x: .value("Ngày", day.date, unit: .day),
                        y: .value("Bước", day.steps)
                    )
                    .foregroundStyle(day.steps >= day.stepGoal ? Theme.cyan.gradient : Theme.indigo.gradient)
                    .cornerRadius(5)

                    RuleMark(y: .value("Mục tiêu", day.stepGoal))
                        .foregroundStyle(Theme.amber.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                    }
                }
                .frame(height: 210)
            }
        }
    }

    // MARK: - Heart Rate

    private var heartRateDetailContent: some View {
        let samples = appState.healthSnapshot.heartRateSamples
        let minHR = samples.map(\.bpm).min() ?? 0
        let maxHR = samples.map(\.bpm).max() ?? 0
        let avgHR = samples.isEmpty ? 0 : samples.reduce(0) { $0 + $1.bpm } / samples.count

        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                summaryChip(label: "Thấp nhất", value: "\(minHR) BPM", color: Theme.cyan)
                summaryChip(label: "Trung bình", value: "\(avgHR) BPM", color: Theme.mint)
                summaryChip(label: "Cao nhất", value: "\(maxHR) BPM", color: Theme.coral)
            }

            chartCard(title: "Biểu đồ nhịp tim trong ngày") {
                Chart(samples) { sample in
                    AreaMark(
                        x: .value("Thời gian", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .foregroundStyle(Theme.coral.opacity(0.22).gradient)

                    LineMark(
                        x: .value("Thời gian", sample.timestamp),
                        y: .value("BPM", sample.bpm)
                    )
                    .foregroundStyle(Theme.coral)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.catmullRom)
                }
                .chartYScale(domain: 45...120)
                .frame(height: 240)
            }
        }
    }

    // MARK: - SpO2

    private var spo2DetailContent: some View {
        let samples = appState.healthSnapshot.spo2Samples
        return VStack(spacing: 16) {
            chartCard(title: "Nồng độ oxy trong máu (SpO2)") {
                Chart(samples) { sample in
                    LineMark(
                        x: .value("Thời gian", sample.timestamp),
                        y: .value("SpO2", sample.percentage)
                    )
                    .foregroundStyle(Theme.cyan)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    PointMark(
                        x: .value("Thời gian", sample.timestamp),
                        y: .value("SpO2", sample.percentage)
                    )
                    .foregroundStyle(sample.percentage >= 95 ? Theme.mint : Theme.coral)
                    .symbolSize(48)
                }
                .chartYScale(domain: 90...100)
                .frame(height: 240)
            }

            Text("Chỉ số SpO2 từ 95% đến 100% được xem là trong ngưỡng bình thường. Kết quả từ vòng đeo chỉ mang tính tham khảo.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    // MARK: - Sleep

    private var sleepDetailContent: some View {
        VStack(spacing: 16) {
            if let sleep = appState.healthSnapshot.latestSleep {
                HStack(spacing: 12) {
                    summaryChip(label: "Tổng ngủ", value: sleep.formattedDuration, color: Theme.indigo)
                    summaryChip(label: "Điểm số", value: "\(sleep.sleepScore)/100", color: Theme.mint)
                }

                chartCard(title: "Phân tích giai đoạn giấc ngủ") {
                    Chart(sleep.segments) { segment in
                        BarMark(
                            xStart: .value("Bắt đầu", segment.start),
                            xEnd: .value("Kết thúc", segment.end),
                            y: .value("Giai đoạn", segment.stage.displayName)
                        )
                        .foregroundStyle(color(for: segment.stage))
                        .cornerRadius(4)
                    }
                    .frame(height: 210)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    summaryChip(label: "Ngủ sâu", value: "\(sleep.deepMinutes) phút", color: Theme.indigo)
                    summaryChip(label: "Ngủ nông", value: "\(sleep.lightMinutes) phút", color: Theme.cyan)
                    summaryChip(label: "REM", value: "\(sleep.remMinutes) phút", color: Theme.mint)
                    summaryChip(label: "Thức giấc", value: "\(sleep.awakeMinutes) phút", color: Theme.amber)
                }
            } else {
                ContentUnavailableView(
                    "Chưa có dữ liệu giấc ngủ",
                    systemImage: "moon.zzz",
                    description: Text("Hãy đồng bộ với Xiaomi Smart Band 10 sau khi ngủ qua đêm.")
                )
            }
        }
    }

    // MARK: - Helpers

    private func chartCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }

    private func summaryChip(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(color.opacity(0.25), lineWidth: 1)
        )
    }

    private func color(for stage: SleepStageType) -> Color {
        switch stage {
        case .deep: return Theme.indigo
        case .light: return Theme.cyan
        case .rem: return Theme.mint
        case .awake: return Theme.amber
        }
    }
}
