import SwiftUI
import UniformTypeIdentifiers

struct WatchfacesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showPhotoEditor = false
    @State private var showFileImporter = false
    @State private var facePendingDelete: BandWatchface?

    private let allowedWatchfaceTypes: [UTType] = {
        var types: [UTType] = [.data]
        if let faceType = UTType(filenameExtension: "face") {
            types.append(faceType)
        }
        if let binType = UTType(filenameExtension: "bin") {
            types.append(binType)
        }
        return types
    }()

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Quick Actions: Photo Watchface + Import .face / .bin
                HStack(spacing: 12) {
                    Button {
                        showPhotoEditor = true
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(Theme.cyan)
                            Text("Tạo từ ảnh iPhone")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("212×520 px")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Theme.cyan.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        showFileImporter = true
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.badge.arrow.up")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(Theme.mint)
                            Text("Nạp file .face/.bin")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Từ ứng dụng Tệp")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Theme.mint.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Section 2: Installed on Mi Band 10
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Đang cài trên Mi Band 10")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            Task { await appState.refreshWatchfaces() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline)
                                .foregroundStyle(Theme.cyan)
                        }
                    }

                    if appState.watchfaces.isEmpty {
                        Text("Chưa tải được danh sách mặt đồng hồ. Hãy kết nối đồng hồ hoặc bật chế độ Demo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(appState.watchfaces) { face in
                                    installedFaceCard(face)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // Section 3: Local Saved Watchface Library
                VStack(alignment: .leading, spacing: 12) {
                    Text("Thư viện cục bộ đã lưu")
                        .font(.headline)
                        .foregroundStyle(.white)

                    if appState.savedWatchfaceFiles.isEmpty {
                        Text("Các mặt đồng hồ tạo từ ảnh hoặc nhập từ tệp sẽ được lưu ở đây để nạp lại nhanh.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        VStack(spacing: 10) {
                            ForEach(appState.savedWatchfaceFiles) { item in
                                savedFileRow(item)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Mặt đồng hồ")
        .sheet(isPresented: $showPhotoEditor) {
            NavigationStack {
                PhotoWatchfaceEditorView()
                    .environmentObject(appState)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: allowedWatchfaceTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await appState.installWatchfaceFile(url: url) }
                }
            case .failure(let error):
                appState.showToast("Lỗi chọn file: \(error.localizedDescription)")
            }
        }
        .confirmationDialog(
            "Xóa mặt đồng hồ khỏi Mi Band 10?",
            isPresented: Binding(
                get: { facePendingDelete != nil },
                set: { if !$0 { facePendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let face = facePendingDelete {
                Button("Xóa \"\(face.name)\"", role: .destructive) {
                    Task { await appState.deleteWatchface(face) }
                    facePendingDelete = nil
                }
            }
            Button("Hủy", role: .cancel) {
                facePendingDelete = nil
            }
        }
    }

    private func installedFaceCard(_ face: BandWatchface) -> some View {
        let baseColor = Color(hex: face.previewColorHex ?? "#00D2F0")
        return VStack(spacing: 10) {
            // Pill AMOLED preview (212:520 aspect ratio)
            ZStack {
                RoundedRectangle(cornerRadius: 44, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [baseColor.opacity(0.95), Color.black],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 88, height: 216)
                    .overlay(
                        RoundedRectangle(cornerRadius: 44, style: .continuous)
                            .stroke(face.isActive ? Theme.mint : Color.white.opacity(0.18), lineWidth: face.isActive ? 2.5 : 1)
                    )

                VStack(spacing: 2) {
                    Text("10")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text("09")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("T4 23/12")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.top, 4)
                }

                if face.isActive {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.mint)
                                .padding(6)
                        }
                        Spacer()
                    }
                    .frame(width: 88, height: 216)
                }
            }

            VStack(spacing: 2) {
                Text(face.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let size = face.sizeBytes {
                    Text(String(format: "%.0f KB", Double(size) / 1024.0))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 112)

            HStack(spacing: 6) {
                Button {
                    Task { await appState.switchWatchface(to: face) }
                } label: {
                    Text(face.isActive ? "Đang dùng" : "Áp dụng")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(face.isActive ? Theme.mint.opacity(0.2) : Theme.cyan.opacity(0.2), in: Capsule())
                        .foregroundStyle(face.isActive ? Theme.mint : Theme.cyan)
                }
                .disabled(face.isActive)

                if face.canRemove {
                    Button {
                        facePendingDelete = face
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption2)
                            .foregroundStyle(Theme.coral)
                            .padding(6)
                            .background(Theme.coral.opacity(0.16), in: Circle())
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }

    private func savedFileRow(_ item: SavedWatchfaceFile) -> some View {
        let fileURL = appState.storageService.urlForSavedWatchface(fileName: item.fileName)
        return HStack(spacing: 12) {
            Image(systemName: item.isPhotoGenerated ? "photo.fill" : "doc.zipper")
                .font(.title3)
                .foregroundStyle(item.isPhotoGenerated ? Theme.cyan : Theme.mint)
                .frame(width: 40, height: 40)
                .background((item.isPhotoGenerated ? Theme.cyan : Theme.mint).opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(String(format: "%.1f KB", Double(item.sizeBytes) / 1024.0)) · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            ShareLink(item: fileURL) {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }

            Button("Nạp") {
                Task { await appState.installSavedWatchface(item) }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.cyan.opacity(0.2), in: Capsule())
            .foregroundStyle(Theme.cyan)

            Button {
                appState.deleteSavedWatchface(item)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(Theme.coral)
                    .padding(6)
            }
        }
        .padding(12)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.cardBorder, lineWidth: 1)
        )
    }
}
