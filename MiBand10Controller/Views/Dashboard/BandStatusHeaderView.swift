import SwiftUI

struct BandStatusHeaderView: View {
    @EnvironmentObject private var appState: AppState
    let onTapConnection: () -> Void

    private var statusColor: Color {
        if appState.isDemoMode { return Theme.amber }
        switch appState.bleManager.connectionState {
        case .connected: return Theme.mint
        case .connecting, .authenticating, .scanning: return Theme.cyan
        case .disconnected: return .gray
        case .error: return Theme.coral
        }
    }

    private var statusLabel: String {
        if appState.isDemoMode {
            return "Demo Band 10"
        }
        return appState.bleManager.connectionState.displayText
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTapConnection) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(statusColor.opacity(0.16))
                            .frame(width: 44, height: 44)
                        Image(systemName: "applewatch")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(statusColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(appState.deviceInfo.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 7, height: 7)
                            Text(statusLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if appState.deviceInfo.batteryLevel > 0 {
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Label("\(appState.deviceInfo.batteryLevel)%", systemImage: appState.deviceInfo.isCharging ? "battery.100.bolt" : "battery.75")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Theme.mint)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                Task { await appState.syncAllHealthData() }
            } label: {
                if appState.isSyncing {
                    ProgressView()
                        .tint(Theme.cyan)
                        .frame(width: 36, height: 36)
                        .background(Theme.cyan.opacity(0.15), in: Circle())
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.cyan)
                        .frame(width: 36, height: 36)
                        .background(Theme.cyan.opacity(0.15), in: Circle())
                }
            }
            .disabled(appState.isSyncing)
            .accessibilityLabel("Đồng bộ ngay")
        }
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }
}
