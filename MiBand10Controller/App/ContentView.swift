import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                NavigationStack {
                    DashboardView()
                }
                .tabItem {
                    Label("Tổng quan", systemImage: "heart.text.square.fill")
                }
                .tag(0)

                NavigationStack {
                    WatchfacesView()
                }
                .tabItem {
                    Label("Mặt đồng hồ", systemImage: "applewatch.watchface")
                }
                .tag(1)

                NavigationStack {
                    DeviceControlView()
                }
                .tabItem {
                    Label("Thiết bị", systemImage: "slider.horizontal.3")
                }
                .tag(2)

                NavigationStack {
                    SettingsView()
                }
                .tabItem {
                    Label("Cài đặt", systemImage: "gearshape.fill")
                }
                .tag(3)
            }
            .tint(Theme.cyan)

            if let toast = appState.statusToast {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(white: 0.16).opacity(0.96), in: Capsule())
                    .overlay(Capsule().stroke(Theme.cyan.opacity(0.4), lineWidth: 1))
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: appState.statusToast)
            }
        }
        .sheet(isPresented: $appState.isShowingTransferSheet) {
            WatchfaceTransferSheet()
                .environmentObject(appState)
                .interactiveDismissDisabled(appState.transferPhase.isActive)
        }
    }
}

enum Theme {
    static let background = Color(red: 0.05, green: 0.06, blue: 0.09)
    static let cardBackground = Color(red: 0.10, green: 0.12, blue: 0.16)
    static let cardBorder = Color.white.opacity(0.08)
    static let cyan = Color(red: 0.00, green: 0.82, blue: 0.94)
    static let mint = Color(red: 0.18, green: 0.88, blue: 0.62)
    static let coral = Color(red: 1.00, green: 0.38, blue: 0.42)
    static let indigo = Color(red: 0.45, green: 0.48, blue: 1.00)
    static let amber = Color(red: 1.00, green: 0.72, blue: 0.22)
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
