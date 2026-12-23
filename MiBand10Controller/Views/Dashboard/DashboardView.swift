import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showConnectionSheet = false
    @State private var selectedMetric: HealthMetricCategory?

    private var today: DailyHealthSummary { appState.healthSnapshot.today }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BandStatusHeaderView {
                    showConnectionSheet = true
                }

                // Hero Activity Ring Card
                Button {
                    selectedMetric = .steps
                } label: {
                    heroActivityCard
                }
                .buttonStyle(.plain)

                // 2-Column Stat Cards Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatCardView(
                        title: "Nhịp tim",
                        value: today.latestHeartRate.map { "\($0)" } ?? "—",
                        unit: "BPM",
                        subtitle: today.restingHeartRate.map { "Nghỉ: \($0) BPM" } ?? "Chưa có dữ liệu",
                        icon: "heart.fill",
                        accent: Theme.coral
                    ) {
                        selectedMetric = .heartRate
                    }

                    StatCardView(
                        title: "SpO2",
                        value: today.latestSpO2.map { "\($0)" } ?? "—",
                        unit: "%",
                        subtitle: (today.latestSpO2 ?? 0) >= 95 ? "Bình thường" : "Cần theo dõi",
                        icon: "drop.fill",
                        accent: Theme.cyan
                    ) {
                        selectedMetric = .spo2
                    }

                    StatCardView(
                        title: "Giấc ngủ",
                        value: appState.healthSnapshot.latestSleep?.formattedDuration ?? "—",
                        unit: "",
                        subtitle: appState.healthSnapshot.latestSleep.map { "Điểm: \($0.sleepScore)/100" } ?? "Chưa ghi nhận",
                        icon: "moon.stars.fill",
                        accent: Theme.indigo
                    ) {
                        selectedMetric = .sleep
                    }

                    StatCardView(
                        title: "Căng thẳng",
                        value: today.stressLevel.map { "\($0)" } ?? "—",
                        unit: "/100",
                        subtitle: stressLabel(today.stressLevel),
                        icon: "waveform.path.ecg",
                        accent: Theme.mint
                    ) {
                        selectedMetric = .heartRate
                    }
                }

                // Apple HealthKit Quick Sync Card
                healthKitSyncCard
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Tổng quan")
        .refreshable {
            await appState.syncAllHealthData()
        }
        .sheet(isPresented: $showConnectionSheet) {
            NavigationStack {
                ConnectionView()
                    .environmentObject(appState)
            }
        }
        .navigationDestination(item: $selectedMetric) { category in
            MetricDetailView(category: category)
                .environmentObject(appState)
        }
    }

    private var heroActivityCard: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Theme.mint.opacity(0.18), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: today.stepProgress)
                    .stroke(
                        AngularGradient(colors: [Theme.cyan, Theme.mint, Theme.cyan], center: .center),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.7, dampingFraction: 0.8), value: today.stepProgress)

                VStack(spacing: 2) {
                    Text("\(Int(today.stepProgress * 100))%")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Mục tiêu")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 112, height: 112)

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bước chân hôm nay")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(today.steps.formatted())
                            .font(.title.weight(.bold))
                            .foregroundStyle(.white)
                        Text("/ \(today.stepGoal.formatted())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("\(today.caloriesKcal)", systemImage: "flame.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.amber)
                        Text("kcal")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Label(String(format: "%.2f", today.distanceKm), systemImage: "figure.walk")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.cyan)
                        Text("km")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Label("\(today.standingHours)", systemImage: "figure.stand")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.mint)
                        Text("giờ")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }

    private var healthKitSyncCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.circle.fill")
                .font(.title2)
                .foregroundStyle(.pink)

            VStack(alignment: .leading, spacing: 2) {
                Text("Đồng bộ Apple Health")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                if let date = appState.lastHealthKitSyncDate {
                    Text("Lần cuối: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Lưu bước chân, nhịp tim, SpO2 & giấc ngủ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button("Đồng bộ") {
                Task { await appState.syncHealthKit() }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.pink.opacity(0.2), in: Capsule())
            .foregroundStyle(.pink)
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }

    private func stressLabel(_ level: Int?) -> String {
        guard let level = level else { return "Chưa đo" }
        switch level {
        case 0...29: return "Thư giãn"
        case 30...59: return "Bình thường"
        case 60...79: return "Hơi cao"
        default: return "Căng thẳng"
        }
    }
}

private struct StatCardView: View {
    let title: String
    let value: String
    let unit: String
    let subtitle: String
    let icon: String
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 30, height: 30)
                        .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(value)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                        if !unit.isEmpty {
                            Text(unit)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(accent.opacity(0.9))
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
