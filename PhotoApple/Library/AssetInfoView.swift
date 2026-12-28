@preconcurrency import AVFoundation
@preconcurrency import Photos
import Foundation
import ImageIO
import SwiftUI
import UIKit

struct InfoRow: Identifiable {
    let id = UUID()
    let title: String
    let value: String
}

/// 照片 / 视频详细信息面板：读取系统相册资源与 EXIF 元数据，全部在设备端完成。
/// 以预览页内联卡片方式展示，不再使用 modal sheet。
struct AssetInfoView: View {
    let asset: PHAsset
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [InfoRow] = []
    @State private var isLoading = true
    @State private var contentHeight: CGFloat = 280

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(asset.mediaType == .video ? "视频信息" : "照片信息")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button("完成") { close() }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                    .frame(height: 36)
                    .padding(.horizontal, 4)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("info-close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 6)

            Rectangle()
                .fill(EditorPalette.hairline)
                .frame(height: 0.5)

            if isLoading {
                ProgressView("正在读取信息…")
                    .tint(EditorPalette.yellow)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else if rows.isEmpty {
                ContentUnavailableView("暂无可用信息", systemImage: "info.circle")
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(row.title)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .frame(width: 72, alignment: .leading)
                                Text(row.value)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .multilineTextAlignment(.leading)
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 11)
                            .padding(.horizontal, 16)

                            if index < rows.count - 1 {
                                Rectangle()
                                    .fill(EditorPalette.softHairline)
                                    .frame(height: 0.5)
                                    .padding(.leading, 16)
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        guard height > 0, abs(height - contentHeight) > 0.5 else { return }
                        contentHeight = height
                    }
                }
                // 高度贴合实际行数，超过上限才在面板内部滚动，避免固定 430pt 面板底部/顶部出现大片空白。
                .frame(height: min(max(contentHeight, 60), 430))
                .clipped()
            }
        }
        .frame(maxWidth: .infinity)
        .background(EditorPalette.dock)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
        .preferredColorScheme(.dark)
        .task { await load() }
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    // MARK: - Loading

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        var items: [InfoRow] = []
        let isVideo = asset.mediaType == .video

        items.append(InfoRow(title: "类型", value: typeDescription))
        items.append(InfoRow(title: "尺寸", value: "\(asset.pixelWidth) × \(asset.pixelHeight) 像素"))
        if let date = asset.creationDate {
            items.append(InfoRow(title: "拍摄时间", value: Self.dateFormatter.string(from: date)))
        }
        if let modified = asset.modificationDate {
            items.append(InfoRow(title: "修改时间", value: Self.dateFormatter.string(from: modified)))
        }
        items.append(InfoRow(title: "收藏", value: asset.isFavorite ? "是" : "否"))

        if isVideo {
            items.append(InfoRow(title: "时长", value: Self.durationText(asset.duration)))
            items.append(contentsOf: await videoDetails())
        } else {
            items.append(contentsOf: await photoDetails())
        }

        if let location = asset.location {
            let coordinate = location.coordinate
            items.append(InfoRow(
                title: "位置",
                value: String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
            ))
        }

        rows = items
    }

    private var typeDescription: String {
        var parts: [String] = [asset.mediaType == .video ? "视频" : "照片"]
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.photoLive) { parts.append("实况照片") }
        if subtypes.contains(.photoHDR) { parts.append("HDR") }
        if subtypes.contains(.photoPanorama) { parts.append("全景") }
        if subtypes.contains(.photoScreenshot) { parts.append("截屏") }
        if subtypes.contains(.videoHighFrameRate) { parts.append("高帧率") }
        if subtypes.contains(.videoTimelapse) { parts.append("延时摄影") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Photo EXIF

    private func photoDetails() async -> [InfoRow] {
        let data: Data? = await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { @Sendable data, _, _, info in
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    continuation.resume(returning: nil)
                    return
                }
                if let degraded = info?[PHImageResultIsDegradedKey] as? Bool, degraded {
                    return
                }
                continuation.resume(returning: data)
            }
        }
        guard let data else { return [] }

        var result: [InfoRow] = []
        result.append(InfoRow(title: "文件大小", value: Self.byteFormatter.string(fromByteCount: Int64(data.count))))

        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return result }
        if let typeRef = CGImageSourceGetType(source) {
            result.append(InfoRow(title: "格式", value: Self.formatName(typeRef as String)))
        }

        guard let propsRef = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) else { return result }
        let properties = propsRef as NSDictionary
        let exif: NSDictionary = (properties[kCGImagePropertyExifDictionary as String] as? NSDictionary) ?? NSDictionary()
        let tiff: NSDictionary = (properties[kCGImagePropertyTIFFDictionary as String] as? NSDictionary) ?? NSDictionary()

        let make = (tiff[kCGImagePropertyTIFFMake as String] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let model = (tiff[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let cameraText = [make, model].filter { !$0.isEmpty }.joined(separator: " ")
        if !cameraText.isEmpty {
            result.append(InfoRow(title: "相机", value: cameraText))
        }

        if let lens = exif[kCGImagePropertyExifLensModel as String] as? String, !lens.isEmpty {
            result.append(InfoRow(title: "镜头", value: lens))
        }

        if let focalNumber = exif[kCGImagePropertyExifFocalLength as String] as? NSNumber {
            let focal = focalNumber.doubleValue
            if focal > 0 {
                var text = String(format: "%.1f mm", focal)
                if let eq = (exif[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? NSNumber)?.intValue, eq > 0 {
                    text += "（等效 \(eq) mm）"
                }
                result.append(InfoRow(title: "焦距", value: text))
            }
        }

        if let aperture = (exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue, aperture > 0 {
            result.append(InfoRow(title: "光圈", value: String(format: "f/%.1f", aperture)))
        }

        if let exposure = (exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue, exposure > 0 {
            let text: String
            if exposure >= 1 {
                text = String(format: "%.1f s", exposure)
            } else {
                text = String(format: "1/%.0f s", 1.0 / exposure)
            }
            result.append(InfoRow(title: "快门", value: text))
        }

        if let isoValues = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber], let first = isoValues.first {
            result.append(InfoRow(title: "ISO", value: "\(first.intValue)"))
        } else if let iso = exif[kCGImagePropertyExifISOSpeedRatings as String] as? NSNumber {
            result.append(InfoRow(title: "ISO", value: "\(iso.intValue)"))
        }

        if let bias = (exif[kCGImagePropertyExifExposureBiasValue as String] as? NSNumber)?.doubleValue {
            result.append(InfoRow(title: "曝光补偿", value: String(format: "%+.2f EV", bias)))
        }

        if let exifDate = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String, !exifDate.isEmpty {
            result.append(InfoRow(title: "EXIF 时间", value: exifDate))
        }

        return result
    }

    // MARK: - Video metadata

    private func videoDetails() async -> [InfoRow] {
        let box: AVAssetBox = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                continuation.resume(returning: AVAssetBox(asset: avAsset))
            }
        }
        guard let avAsset = box.asset else { return [] }

        var result: [InfoRow] = []
        if let urlAsset = avAsset as? AVURLAsset,
           let attributes = try? FileManager.default.attributesOfItem(atPath: urlAsset.url.path),
           let size = attributes[.size] as? NSNumber {
            result.append(InfoRow(title: "文件大小", value: Self.byteFormatter.string(fromByteCount: size.int64Value)))
        }

        if let tracks = try? await avAsset.loadTracks(withMediaType: .video), let track = tracks.first {
            if let naturalSize = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let width = abs(naturalSize.width * transform.a + naturalSize.height * transform.c)
                let height = abs(naturalSize.width * transform.b + naturalSize.height * transform.d)
                if width > 0, height > 0 {
                    result.append(InfoRow(
                        title: "画面",
                        value: "\(Int(width.rounded())) × \(Int(height.rounded()))"
                    ))
                }
            }
            if let fps = try? await track.load(.nominalFrameRate), fps > 0 {
                result.append(InfoRow(title: "帧率", value: String(format: "%.0f fps", fps)))
            }
        }
        return result
    }

    // MARK: - Formatting

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static func durationText(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private static func formatName(_ identifier: String) -> String {
        let lowered = identifier.lowercased()
        if lowered.contains("heic") || lowered.contains("heif") {
            return "HEIF"
        }
        if lowered.contains("jpeg") || lowered.contains("jpg") {
            return "JPEG"
        }
        if lowered.contains("png") {
            return "PNG"
        }
        if lowered.contains("dng") {
            return "DNG (ProRAW)"
        }
        if lowered.contains("tiff") {
            return "TIFF"
        }
        return identifier
    }
}