import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct PhotoWatchfaceEditorView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var config = PhotoWatchfaceConfig()
    @State private var templateData: Data?
    @State private var templateFileName: String?
    @State private var showTemplateImporter = false
    @State private var exportedURL: URL?

    @State private var dragStartOffset: CGSize = .zero
    @State private var baseZoomScale: CGFloat = 1.0

    private let colorSwatches = ["#FFFFFF", "#00D2F0", "#2EE09E", "#FFB838", "#FF616B", "#A5B4FC"]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Live Mi Band 10 pill preview (212x520 aspect ratio)
                bandPreviewSection

                // Photo picker button
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label(selectedImage == nil ? "Chọn ảnh từ thư viện iPhone" : "Đổi ảnh khác", systemImage: "photo.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.cyan.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(Theme.cyan)
                }

                // Controls
                VStack(alignment: .leading, spacing: 14) {
                    TextField("Tên mặt đồng hồ", text: $config.title)
                        .textFieldStyle(.roundedBorder)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Kiểu đồng hồ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Kiểu đồng hồ", selection: $config.clockStyle) {
                            ForEach(PhotoClockStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Vị trí hiển thị")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Vị trí", selection: $config.position) {
                            ForEach(PhotoClockPosition.allCases) { pos in
                                Text(pos.displayName).tag(pos)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Màu chữ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            ForEach(colorSwatches, id: \.self) { hex in
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .stroke(config.textColorHex == hex ? Theme.cyan : Color.white.opacity(0.25), lineWidth: config.textColorHex == hex ? 3 : 1)
                                    )
                                    .onTapGesture {
                                        config.textColorHex = hex
                                    }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Tiện ích phụ (Widget)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Widget", selection: $config.widget) {
                            ForEach(PhotoWatchfaceWidget.allCases) { w in
                                Text(w.displayName).tag(w)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.cyan)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Làm tối nền (tăng độ rõ chữ)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int(config.dimOverlay * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.dimOverlay, in: 0...0.75)
                            .tint(Theme.cyan)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Thu phóng ảnh")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1fx", config.zoomScale))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.zoomScale, in: 1.0...3.0)
                            .tint(Theme.mint)
                    }

                    // Optional Template Patch Mode
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Template .bin gốc (tùy chọn)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(templateFileName ?? "Dùng gói MB10WF01 tiêu chuẩn (220.480B RGB565)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(templateFileName == nil ? "Chọn" : "Xóa") {
                            if templateFileName == nil {
                                showTemplateImporter = true
                            } else {
                                templateData = nil
                                templateFileName = nil
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(templateFileName == nil ? Theme.cyan : Theme.coral)
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                // Export / Push buttons
                VStack(spacing: 10) {
                    Button {
                        guard let img = selectedImage else { return }
                        Task {
                            dismiss()
                            await appState.installPhotoWatchface(image: img, config: config, templateData: templateData)
                        }
                    } label: {
                        Label("Đẩy lên Mi Band 10", systemImage: "arrow.up.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(selectedImage == nil ? Color.gray.opacity(0.4) : Theme.cyan, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.black)
                    }
                    .disabled(selectedImage == nil)

                    HStack(spacing: 10) {
                        Button {
                            guard let img = selectedImage else { return }
                            exportedURL = appState.exportPhotoWatchface(image: img, config: config, templateData: templateData)
                        } label: {
                            Label("Xuất file .bin", systemImage: "square.and.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(selectedImage == nil ? .secondary : Theme.mint)
                        }
                        .disabled(selectedImage == nil)

                        if let url = exportedURL {
                            ShareLink(item: url) {
                                Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 12)
                                    .background(Theme.mint.opacity(0.2), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .foregroundStyle(Theme.mint)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Tạo Photo Watchface")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Đóng") { dismiss() }
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let item = newItem else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    selectedImage = uiImage
                    config.offsetX = 0
                    config.offsetY = 0
                    config.zoomScale = 1.0
                    baseZoomScale = 1.0
                }
            }
        }
        .fileImporter(
            isPresented: $showTemplateImporter,
            allowedContentTypes: [UTType(filenameExtension: "bin") ?? .data, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    templateData = data
                    templateFileName = url.lastPathComponent
                }
            }
        }
    }

    private var bandPreviewSection: some View {
        let previewWidth: CGFloat = 159 // 212 * 0.75
        let previewHeight: CGFloat = 390 // 520 * 0.75

        return VStack(spacing: 8) {
            ZStack {
                if let img = selectedImage,
                   let rendered = PhotoWatchfaceBuilder.renderImage(from: img, config: config, includeClockOverlay: true) {
                    Image(uiImage: rendered)
                        .resizable()
                        .scaledToFill()
                        .frame(width: previewWidth, height: previewHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 79, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 79, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.08, green: 0.14, blue: 0.24), .black],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: previewWidth, height: previewHeight)
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "photo")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("Kéo & phóng to\nsau khi chọn ảnh")
                                    .font(.caption)
                                    .multilineTextAlignment(.center)
                                    .foregroundStyle(.secondary)
                            }
                        }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 79, style: .continuous)
                    .stroke(Color.white.opacity(0.28), lineWidth: 6)
            )
            .shadow(color: Theme.cyan.opacity(0.18), radius: 18)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        config.offsetX = dragStartOffset.width + value.translation.width * 0.75
                        config.offsetY = dragStartOffset.height + value.translation.height * 0.75
                    }
                    .onEnded { _ in
                        dragStartOffset = CGSize(width: config.offsetX, height: config.offsetY)
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        config.zoomScale = max(1.0, min(3.0, baseZoomScale * value))
                    }
                    .onEnded { _ in
                        baseZoomScale = config.zoomScale
                    }
            )

            Text("Khung hiển thị AMOLED Xiaomi Smart Band 10 (212 × 520 px)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
