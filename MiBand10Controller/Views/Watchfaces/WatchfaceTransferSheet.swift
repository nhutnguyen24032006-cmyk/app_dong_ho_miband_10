import SwiftUI

struct WatchfaceTransferSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private var phase: WatchfaceTransferPhase {
        appState.transferPhase
    }

    private var accentColor: Color {
        switch phase {
        case .completed: return Theme.mint
        case .failed: return Theme.coral
        default: return Theme.cyan
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Capsule()
                .fill(Color.white.opacity(0.2))
                .frame(width: 44, height: 5)
                .padding(.top, 12)

            Text("Đang đồng bộ mặt đồng hồ")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            ZStack {
                Circle()
                    .stroke(accentColor.opacity(0.2), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: phase.progress)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.2), value: phase.progress)

                if case .completed = phase {
                    Image(systemName: "checkmark")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(Theme.mint)
                } else if case .failed = phase {
                    Image(systemName: "xmark")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(Theme.coral)
                } else {
                    Text("\(Int(phase.progress * 100))%")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 150, height: 150)

            VStack(spacing: 6) {
                Text(phase.statusText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if phase.isActive {
                    Text("Vui lòng giữ đồng hồ gần iPhone và không thoát ứng dụng.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal)

            Spacer()

            if phase.isActive {
                Button(role: .destructive) {
                    appState.cancelWatchfaceTransfer()
                } label: {
                    Text("Hủy truyền")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.coral.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.coral)
                }
            } else {
                Button {
                    appState.transferPhase = .idle
                    dismiss()
                } label: {
                    Text("Hoàn tất")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(.black)
                }
            }
        }
        .padding(24)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}
