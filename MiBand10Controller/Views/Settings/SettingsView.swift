import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showConnectionSheet = false
    @State private var showResetAlert = false

    var body: some View {
        List {
            // Apple HealthKit
            Section("Apple Health (HealthKit)") {
                HStack {
                    Label("Trạng thái", systemImage: "heart.circle.fill")
                        .foregroundStyle(.pink)
                    Spacer()
                    Text(appState.healthKitManager.isAvailable ? (appState.healthKitManager.isAuthorized ? "Đã cấp quyền" : "Chưa cấp quyền") : "Không khả dụng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Tự động đồng bộ sau khi lấy dữ liệu", isOn: Binding(
                    get: { appState.preferences.autoSyncHealthKit },
                    set: { newVal in
                        var copy = appState.preferences
                        copy.autoSyncHealthKit = newVal
                        Task { await appState.saveAndSyncPreferences(copy) }
                    }
                ))
                .tint(.pink)

                Button("Đồng bộ Apple Health ngay") {
                    Task { await appState.syncHealthKit() }
                }
                .foregroundStyle(Theme.cyan)
            }
            .listRowBackground(Theme.cardBackground)

            // Keychain & Device Auth
            Section("Bảo mật & Auth Key") {
                HStack {
                    Text("Auth Key")
                    Spacer()
                    Text(appState.credentials.maskedKey)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Button("Quản lý kết nối & Auth Key") {
                    showConnectionSheet = true
                }
                .foregroundStyle(Theme.cyan)

                Button("Xóa Auth Key khỏi Keychain", role: .destructive) {
                    showResetAlert = true
                }
            }
            .listRowBackground(Theme.cardBackground)

            // BLE Diagnostics
            Section("Chẩn đoán giao thức BLE") {
                NavigationLink {
                    BLEPacketInspectorView()
                        .environmentObject(appState)
                } label: {
                    HStack {
                        Label("BLE Packet Inspector", systemImage: "terminal.fill")
                            .foregroundStyle(Theme.mint)
                        Spacer()
                        Text("\(appState.bleManager.logs.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listRowBackground(Theme.cardBackground)

            // Protocol & Device Info
            Section("Thông tin Xiaomi Smart Band 10") {
                infoRow("Màn hình", "1.72\" AMOLED (212 × 520 px)")
                infoRow("BLE Service", "0xFE95 (Protobuf v2)")
                infoRow("Characteristics", "0x0051 (Notify) / 0x0052 (Write)")
                infoRow("Mã hóa phiên", "ECDH P-256 + HKDF + AES-128-CCM")
                infoRow("Firmware", appState.deviceInfo.firmwareVersion)
                infoRow("Địa chỉ MAC", appState.deviceInfo.macAddress)
            }
            .listRowBackground(Theme.cardBackground)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Cài đặt")
        .sheet(isPresented: $showConnectionSheet) {
            NavigationStack {
                ConnectionView()
                    .environmentObject(appState)
            }
        }
        .alert("Xóa Auth Key?", isPresented: $showResetAlert) {
            Button("Hủy", role: .cancel) {}
            Button("Xóa", role: .destructive) {
                appState.resetCredentials()
            }
        } message: {
            Text("Bạn sẽ cần nhập lại Auth Key 32 ký tự hex để kết nối lại với Xiaomi Smart Band 10.")
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.white)
            Spacer()
            Text(value)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct BLEPacketInspectorView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List {
            if appState.bleManager.logs.isEmpty {
                ContentUnavailableView(
                    "Chưa có gói tin BLE",
                    systemImage: "waveform",
                    description: Text("Các khung TX/RX mã hóa và thông tin bắt tay sẽ hiển thị tại đây.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(appState.bleManager.logs) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.direction.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badgeColor(entry.direction).opacity(0.2), in: Capsule())
                                .foregroundStyle(badgeColor(entry.direction))
                            Text(entry.summary)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        if !entry.hexPayload.isEmpty {
                            Text(entry.hexPayload)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        UIPasteboard.general.string = "\(entry.direction.rawValue) | \(entry.summary) | \(entry.hexPayload)"
                        appState.showToast("Đã sao chép dòng log BLE.")
                    }
                    .listRowBackground(Theme.cardBackground)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("BLE Packet Inspector")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Xóa log") {
                    appState.bleManager.clearLogs()
                }
                .foregroundStyle(Theme.coral)
            }
        }
    }

    private func badgeColor(_ direction: BLELogEntry.Direction) -> Color {
        switch direction {
        case .tx: return Theme.cyan
        case .rx: return Theme.mint
        case .info: return Theme.amber
        case .error: return Theme.coral
        }
    }
}
