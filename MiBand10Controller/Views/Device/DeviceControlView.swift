import SwiftUI

struct DeviceControlView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showConnectionSheet = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                BandStatusHeaderView {
                    showConnectionSheet = true
                }

                // Quick Actions
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    quickActionButton(
                        title: appState.isFindingBand ? "Đang rung..." : "Tìm đồng hồ",
                        icon: "dot.radiowaves.left.and.right",
                        color: Theme.amber
                    ) {
                        Task { await appState.triggerFindBand() }
                    }

                    quickActionButton(
                        title: "Đồng bộ giờ",
                        icon: "clock.arrow.circlepath",
                        color: Theme.cyan
                    ) {
                        Task { await appState.syncTimeNow() }
                    }

                    quickActionButton(
                        title: "Thời tiết",
                        icon: "cloud.sun.fill",
                        color: Theme.mint
                    ) {
                        Task { await appState.syncWeatherNow() }
                    }
                }

                // Weather Summary Card
                if let weather = appState.weatherReport {
                    weatherCard(weather)
                }

                // Alarms Link
                NavigationLink {
                    AlarmsView()
                        .environmentObject(appState)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "alarm.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.coral)
                            .frame(width: 38, height: 38)
                            .background(Theme.coral.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Báo thức trên đồng hồ")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            let activeCount = appState.alarms.filter(\.isEnabled).count
                            Text("\(activeCount) báo thức đang bật")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)

                // Device Preferences Card
                VStack(alignment: .leading, spacing: 14) {
                    Text("Cài đặt hiển thị & sức khỏe")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)

                    Toggle("Nâng cổ tay sáng màn hình", isOn: prefBinding(\.liftToWake))
                    Divider().overlay(Theme.cardBorder)
                    Toggle("Đồng hồ 24 giờ", isOn: prefBinding(\.use24HourClock))
                    Divider().overlay(Theme.cardBorder)
                    Toggle("Chế độ Không làm phiền (DND)", isOn: prefBinding(\.dndEnabled))
                    if appState.preferences.dndEnabled {
                        HStack {
                            Text("Khung giờ DND")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Stepper("\(appState.preferences.dndStartHour)h → \(appState.preferences.dndEndHour)h", value: prefBinding(\.dndStartHour), in: 0...23)
                                .font(.caption.monospacedDigit())
                        }
                    }
                    Divider().overlay(Theme.cardBorder)
                    Toggle("Đo SpO2 khi ngủ", isOn: prefBinding(\.sleepSpO2Enabled))
                    Divider().overlay(Theme.cardBorder)
                    HStack {
                        Text("Đo nhịp tim định kỳ")
                        Spacer()
                        Picker("Chu kỳ", selection: prefBinding(\.continuousHRIntervalMinutes)) {
                            Text("1 phút").tag(1)
                            Text("5 phút").tag(5)
                            Text("10 phút").tag(10)
                            Text("30 phút").tag(30)
                        }
                        .tint(Theme.cyan)
                    }
                    Divider().overlay(Theme.cardBorder)
                    HStack {
                        Text("Cường độ rung")
                        Spacer()
                        Picker("Rung", selection: prefBinding(\.vibrationStrength)) {
                            Text("Nhẹ").tag(1)
                            Text("Vừa").tag(2)
                            Text("Mạnh").tag(3)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }
                }
                .font(.subheadline)
                .tint(Theme.cyan)
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))

                // Notifications Card
                VStack(alignment: .leading, spacing: 14) {
                    Text("Thông báo & cảnh báo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)

                    Toggle("Cuộc gọi đến", isOn: prefBinding(\.callAlerts))
                    Divider().overlay(Theme.cardBorder)
                    Toggle("Tin nhắn SMS", isOn: prefBinding(\.messageAlerts))
                    Divider().overlay(Theme.cardBorder)
                    Toggle("Ứng dụng khác", isOn: prefBinding(\.appAlerts))

                    Text("Lưu ý iOS: Việc hiển thị nội dung thông báo hệ thống trên đồng hồ hoạt động thông qua giao thức Apple Notification Center Service (ANCS) sau khi ghép đôi Bluetooth hệ thống.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .tint(Theme.mint)
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Thiết bị")
        .sheet(isPresented: $showConnectionSheet) {
            NavigationStack {
                ConnectionView()
                    .environmentObject(appState)
            }
        }
    }

    private func prefBinding<T>(_ keyPath: WritableKeyPath<DevicePreferences, T>) -> Binding<T> {
        Binding(
            get: { appState.preferences[keyPath: keyPath] },
            set: { newValue in
                var copy = appState.preferences
                copy[keyPath: keyPath] = newValue
                Task { await appState.saveAndSyncPreferences(copy) }
            }
        )
    }

    private func quickActionButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 42, height: 42)
                    .background(color.opacity(0.16), in: Circle())
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func weatherCard(_ weather: WeatherReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weather.cityName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("\(weather.condition.displayName) · Độ ẩm \(weather.humidity)%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: weather.condition.symbolName)
                        .font(.title2)
                        .foregroundStyle(Theme.amber)
                    Text("\(weather.currentTempC)°C")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                }
            }

            HStack(spacing: 8) {
                ForEach(weather.forecasts.prefix(5)) { day in
                    VStack(spacing: 4) {
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Image(systemName: day.condition.symbolName)
                            .font(.caption)
                            .foregroundStyle(Theme.cyan)
                        Text("\(day.maxTempC)°/\(day.minTempC)°")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
    }
}
