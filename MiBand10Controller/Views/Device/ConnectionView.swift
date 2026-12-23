import SwiftUI

struct ConnectionView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var authKeyInput: String = ""
    @State private var deviceIdInput: String = ""
    @State private var showKeyGuide = false

    private var draftCredentials: AuthCredentials {
        AuthCredentials(authKeyHex: authKeyInput, deviceId: deviceIdInput)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Demo mode toggle
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Chế độ giả lập (Demo Band 10)", isOn: Binding(
                        get: { appState.isDemoMode },
                        set: { appState.setDemoMode($0) }
                    ))
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.amber)

                    Text("Cho phép thử nghiệm biểu đồ sức khỏe, đổi mặt đồng hồ, Photo Watchface và báo thức mà chưa cần đồng hồ thật.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))

                // Auth Key & Device ID Form
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Khóa xác thực (Auth Key)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Image(systemName: draftCredentials.isValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(draftCredentials.isValid ? Theme.mint : Theme.amber)
                    }

                    TextField("32 ký tự hex (ví dụ: 1a2b3c...)", text: $authKeyInput)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))

                    TextField("Device ID (tùy chọn)", text: $deviceIdInput)
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(10)
                        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))

                    HStack {
                        Button("Lưu vào Keychain") {
                            appState.saveCredentials(draftCredentials)
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.cyan.opacity(0.2), in: Capsule())
                        .foregroundStyle(Theme.cyan)
                        .disabled(!draftCredentials.isValid)

                        Spacer()

                        Button("Hướng dẫn lấy key") {
                            withAnimation { showKeyGuide.toggle() }
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.mint)
                    }

                    if showKeyGuide {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Cách lấy Auth Key 1 lần:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("1. Ghép đôi Xiaomi Smart Band 10 với app Mi Fitness trên điện thoại và đăng nhập tài khoản Xiaomi.")
                            Text("2. Trên máy tính, chạy công cụ Xiaomi Cloud Tokens Extractor để đăng nhập cùng tài khoản Xiaomi.")
                            Text("3. Tìm thiết bị Band 10 và sao chép chuỗi TOKEN (32 ký tự hex).")
                            Text("4. Gỡ hoặc tắt chạy nền Mi Fitness để tránh tranh kết nối Bluetooth, sau đó dán key vào ô trên.")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))

                // BLE Scanner Section
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Quét Bluetooth (0xFE95)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()

                        if case .scanning = appState.bleManager.connectionState {
                            Button("Dừng") {
                                appState.bleManager.stopScanning()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.coral)
                        } else {
                            Button("Quét thiết bị") {
                                appState.saveCredentials(draftCredentials)
                                appState.bleManager.startScanning()
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Theme.mint.opacity(0.2), in: Capsule())
                            .foregroundStyle(Theme.mint)
                        }
                    }

                    Text("Trạng thái: \(appState.bleManager.connectionState.displayText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if appState.bleManager.connectionState.isConnected {
                        Button("Ngắt kết nối hiện tại", role: .destructive) {
                            appState.bleManager.disconnect()
                        }
                        .font(.caption.weight(.semibold))
                    }

                    if appState.bleManager.discoveredBands.isEmpty {
                        Text("Chưa phát hiện thiết bị Xiaomi Smart Band nào ở gần.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(appState.bleManager.discoveredBands) { band in
                            HStack(spacing: 12) {
                                Image(systemName: "applewatch.radiowaves.left.and.right")
                                    .foregroundStyle(Theme.cyan)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(band.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                    Text("RSSI: \(band.rssi) dBm" + (band.macAddressHint.map { " · \($0)" } ?? ""))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Kết nối") {
                                    appState.saveCredentials(draftCredentials)
                                    appState.connectToBand(band)
                                }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Theme.cyan, in: Capsule())
                                .foregroundStyle(.black)
                            }
                            .padding(10)
                            .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardBorder, lineWidth: 1))
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Kết nối đồng hồ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Xong") { dismiss() }
            }
        }
        .onAppear {
            authKeyInput = appState.credentials.authKeyHex
            deviceIdInput = appState.credentials.deviceId
        }
    }
}
