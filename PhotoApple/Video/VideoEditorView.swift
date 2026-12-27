@preconcurrency import AVFoundation
@preconcurrency import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 视频 LOG 还原 / LUT / 调色 / 裁剪 全屏工作台。所有控制都内联在页面底部，不使用弹窗。
struct VideoEditorView: View {
    let asset: PHAsset

    @State private var model: VideoEditorModel
    @State private var showsImporter = false
    @Environment(\.dismiss) private var dismiss

    init(asset: PHAsset) {
        self.asset = asset
        _model = State(initialValue: VideoEditorModel(asset: asset))
    }

    private static var cubeTypes: [UTType] {
        if let cube = UTType(filenameExtension: "cube") {
            return [cube, .plainText, .data]
        }
        return [.plainText, .data]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 8) {
                topBar
                previewArea
                bottomStudio
            }

            if model.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .preferredColorScheme(.dark)
        .task(id: asset.localIdentifier) {
            await model.load()
            #if DEBUG
            await applyScreenshotEnvironmentIfNeeded()
            #endif
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                if Task.isCancelled { break }
                model.tick()
            }
        }
        .task(id: model.savedMessage) {
            guard model.savedMessage != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            model.savedMessage = nil
        }
        .onDisappear {
            model.pausePlayback()
        }
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: Self.cubeTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    model.importLUT(from: url)
                }
            case .failure(let error):
                model.errorMessage = "选择 LUT 文件失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 6) {
            GlassIconButton(systemName: "xmark", size: 42) {
                model.pausePlayback()
                dismiss()
            }
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("video-close")

            GlassIconButton(systemName: "arrow.uturn.backward", size: 42) {
                model.undo()
            }
            .opacity(model.canUndo ? 1 : 0.35)
            .disabled(!model.canUndo)
            .accessibilityLabel("撤销")
            .accessibilityIdentifier("video-undo")

            GlassIconButton(systemName: "arrow.uturn.forward", size: 42) {
                model.redo()
            }
            .opacity(model.canRedo ? 1 : 0.35)
            .disabled(!model.canRedo)
            .accessibilityLabel("重做")
            .accessibilityIdentifier("video-redo")

            Spacer(minLength: 2)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.toggleCompare()
                }
            } label: {
                Text(model.showsOriginal ? "原片" : "对比")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(model.showsOriginal ? Color.black : Color.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(
                model.showsOriginal ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                in: .capsule
            )
            .disabled(!model.recipe.hasColorEdits)
            .opacity(model.recipe.hasColorEdits ? 1 : 0.45)
            .accessibilityLabel("对比原片")
            .accessibilityIdentifier("video-compare")

            Button {
                Task { await model.exportAndSave() }
            } label: {
                HStack(spacing: 5) {
                    if model.isExporting {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.black)
                    } else {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .bold))
                    }
                    Text(model.isExporting ? "导出中" : "导出")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(.yellow).interactive(), in: .capsule)
            .disabled(model.isLoading || model.isExporting || model.errorMessage != nil && model.player == nil)
            .accessibilityLabel(model.isExporting ? "正在导出视频" : "导出视频到相册")
            .accessibilityIdentifier("video-export")
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.11), Color(white: 0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            if let player = model.player {
                PlayerLayerView(player: player)
                    .clipShape(.rect(cornerRadius: 20))
            } else if model.isLoading {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                    Text("无法加载视频预览")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            // 顶部状态与内联提示
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    if model.showsOriginal {
                        statusBadge("原片", tint: .white)
                    } else if let profile = model.recipe.logProfile {
                        statusBadge("\(profile.shortTitle) → Rec.709", tint: .yellow)
                    }
                    if !model.showsOriginal, let item = model.selectedLUTItem {
                        statusBadge("LUT · \(item.title)", tint: .yellow)
                    }
                    if model.recipe.isMuted {
                        statusBadge("静音", tint: .white)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                if let error = model.errorMessage {
                    EditorNoticeBanner(
                        text: error,
                        symbol: "exclamationmark.triangle.fill",
                        tint: .orange,
                        actionTitle: "知道了"
                    ) {
                        model.errorMessage = nil
                    }
                    .padding(.horizontal, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if let saved = model.savedMessage {
                    EditorNoticeBanner(
                        text: saved,
                        symbol: "checkmark.circle.fill",
                        tint: .green,
                        actionTitle: nil,
                        onAction: nil
                    )
                    .padding(.horizontal, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                } else if let status = model.statusMessage {
                    Text(status)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .animation(.snappy(duration: 0.2), value: model.errorMessage)
            .animation(.snappy(duration: 0.2), value: model.savedMessage)
            .animation(.easeInOut(duration: 0.18), value: model.statusMessage)

            // 底部播放控制与时间轴
            VStack(spacing: 8) {
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Button {
                        model.togglePlayback()
                    } label: {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.yellow).interactive(), in: .circle)
                    .accessibilityLabel(model.isPlaying ? "暂停视频" : "播放视频")
                    .accessibilityIdentifier("video-play")

                    Text("\(formatTime(model.currentTime)) / \(formatTime(model.trimEnd))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .monospacedDigit()

                    Spacer(minLength: 0)

                    if model.isTrimmed {
                        Text("裁剪 \(formatTime(model.trimmedDuration))")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.yellow)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .glassEffect(.regular, in: .capsule)
                    }
                }
                .padding(.horizontal, 12)

                timelineBar
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 10)
        .contentShape(.rect)
    }

    private func statusBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(.black.opacity(0.45), in: .capsule)
            .overlay(Capsule().stroke(tint.opacity(0.35), lineWidth: 0.7))
    }

    private var timelineBar: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(model.duration, 0.01)
            let startRatio = min(max(model.recipe.trimStart / total, 0), 1)
            let endRatio = min(max(model.trimEnd / total, 0), 1)
            let playRatio = min(max(model.currentTime / total, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.18))
                    .frame(height: 5)
                Capsule()
                    .fill(Color.yellow.opacity(0.45))
                    .frame(width: max((endRatio - startRatio) * width, 2), height: 5)
                    .offset(x: startRatio * width)
                RoundedRectangle(cornerRadius: 2)
                    .fill(.white)
                    .frame(width: 2.5, height: 13)
                    .offset(x: max(min(playRatio * width - 1, width - 2), 0))
            }
            .frame(height: 16, alignment: .center)
        }
        .frame(height: 16)
    }

    // MARK: - Bottom studio

    private var bottomStudio: some View {
        VStack(spacing: 8) {
            tabBar

            Group {
                switch model.activeTab {
                case .log:
                    logPanel
                case .lut:
                    lutPanel
                case .grade:
                    gradePanel
                case .trim:
                    trimPanel
                }
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .transition(.opacity)
            .disabled(model.isExporting)
            .opacity(model.isExporting ? 0.6 : 1)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(VideoEditorTab.allCases) { tab in
                let isSelected = model.activeTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.activeTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 15, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .glassEffect(
                    isSelected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                    in: .rect(cornerRadius: 14)
                )
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("video-tab-\(tab.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - LOG panel

    private var logPanel: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Label("LOG 还原", systemImage: "waveform.path.ecg.rectangle")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                if let profile = model.recipe.logProfile {
                    Text("\(profile.gamut) → Rec.709")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.yellow.opacity(0.95))
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(.yellow.opacity(0.14), in: .capsule)
                }
                Spacer(minLength: 0)
                if model.recipe.hasLogConversion || model.recipe.hasLUT {
                    Button {
                        model.resetLUTAndLog()
                    } label: {
                        Text("重置")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.yellow)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .accessibilityLabel("重置 LOG 与 LUT")
                }
            }
            .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    logChip(title: "关闭", subtitle: "普通视频", selected: model.recipe.logProfile == nil, identifier: "video-log-chip-none") {
                        model.selectLogProfile(nil)
                    }
                    ForEach(LogProfile.allCases) { profile in
                        logChip(
                            title: profile.shortTitle,
                            subtitle: profile.gamut,
                            selected: model.recipe.logProfile == profile,
                            identifier: "video-log-chip-\(profile.rawValue)"
                        ) {
                            model.selectLogProfile(profile)
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            if let profile = model.recipe.logProfile {
                Text("\(profile.title) · \(profile.deviceHint)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                HStack(spacing: 6) {
                    ForEach(LOGTool.allCases) { tool in
                        let selected = model.selectedLOGTool == tool
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectedLOGTool = tool
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tool.symbol)
                                    .font(.system(size: 10, weight: .semibold))
                                Text(tool.shortTitle)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                Text(tool.displayValue(tool.value(in: model.recipe)))
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .opacity(0.8)
                            }
                            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.86))
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            selected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .capsule
                        )
                        .accessibilityLabel("LOG \(tool.title)")
                    }
                }
                .padding(.horizontal, 2)

                logSliderRow
            } else {
                Text("选择相机 Log 曲线，先将灰平画面还原为 Rec.709，再叠加 LUT 与主调色")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                    .frame(height: 30)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.recipe.logProfile)
    }

    private func logChip(title: String, subtitle: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .opacity(0.72)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.86))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: 11)
        )
        .accessibilityLabel("LOG \(title)")
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var logSliderRow: some View {
        HStack(spacing: 8) {
            Text(model.selectedLOGTool.shortTitle)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: 34, alignment: .leading)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { model.selectedLOGValue },
                    set: { model.setLOGTool($0) }
                ),
                in: model.selectedLOGTool.range,
                onEditingChanged: { editing in
                    if editing {
                        model.beginInteractiveEdit()
                    } else {
                        model.endInteractiveEdit()
                    }
                }
            )
            .tint(.yellow)
            .controlSize(.small)
            .accessibilityLabel("LOG \(model.selectedLOGTool.title)")
            .accessibilityIdentifier("video-log-slider")

            Text(model.selectedLOGTool.displayValue(model.selectedLOGValue))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)

            Button {
                model.resetLOGTool()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) <= 0.0001)
            .accessibilityLabel("重置 LOG \(model.selectedLOGTool.title)")
        }
        .padding(.horizontal, 2)
    }

    // MARK: - LUT panel

    private var lutPanel: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Label("创意 LUT", systemImage: "cube.transparent")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                if let item = model.selectedLUTItem {
                    Text(item.title)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.yellow)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    showsImporter = true
                } label: {
                    Label("导入 .cube", systemImage: "plus")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .accessibilityIdentifier("video-lut-import")
                .accessibilityLabel("导入 LUT")
            }
            .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    lutThumbnail(
                        id: nil,
                        title: "原片",
                        image: model.sourceImage.map { previewSquare($0, side: 120) },
                        isSelected: model.recipe.lutID == nil,
                        isImported: false,
                        identifier: "video-lut-thumb-none"
                    )
                    ForEach(model.lutItems) { item in
                        lutThumbnail(
                            id: item.id,
                            title: item.title,
                            image: model.lutThumbnails[item.id],
                            isSelected: model.recipe.lutID == item.id,
                            isImported: item.importedID != nil,
                            identifier: "video-lut-thumb-\(item.id)"
                        )
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }

            if model.recipe.lutID != nil, let item = model.selectedLUTItem {
                HStack(spacing: 8) {
                    Text("强度")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 30, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { model.recipe.lutIntensity },
                            set: { model.setLUTIntensity($0) }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            if editing {
                                model.beginInteractiveEdit()
                            } else {
                                model.endInteractiveEdit()
                            }
                        }
                    )
                    .tint(.yellow)
                    .controlSize(.small)
                    .accessibilityLabel("LUT 强度")
                    .accessibilityIdentifier("video-lut-intensity")

                    Text("\(Int((model.recipe.lutIntensity * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .monospacedDigit()
                        .frame(width: 38, alignment: .trailing)

                    if let importedID = item.importedID {
                        Button {
                            model.deleteImportedLUT(importedID)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red.opacity(0.9))
                                .frame(width: 26, height: 26)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除导入的 LUT")
                        .accessibilityIdentifier("video-lut-delete-imported")
                    }
                }
                .padding(.horizontal, 2)
            } else {
                Text("点选 LUT 即可实时预览，选中后可调强度；支持导入标准 .cube 文件")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.52))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                    .frame(height: 30)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.recipe.lutID)
    }

    private func previewSquare(_ image: UIImage, side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = max(side / max(image.size.width, 1), side / max(image.size.height, 1))
            let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let origin = CGPoint(x: (side - drawSize.width) / 2, y: (side - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    private func lutThumbnail(
        id: String?,
        title: String,
        image: UIImage?,
        isSelected: Bool,
        isImported: Bool,
        identifier: String
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                model.selectLUT(id)
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 13)
                            .stroke(Color.yellow, lineWidth: 2.5)
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(.rect(cornerRadius: 13))
                .overlay(alignment: .topLeading) {
                    if isImported {
                        Text("导入")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.88), in: .capsule)
                            .padding(3)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.yellow)
                            .background(Circle().fill(.black.opacity(0.55)).padding(2))
                            .padding(3)
                    }
                }

                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.82))
                    .lineLimit(1)
                    .frame(maxWidth: 66)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Grade panel

    private var gradePanel: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(VideoGradeTool.allCases) { tool in
                        let selected = model.selectedGradeTool == tool
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectedGradeTool = tool
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: tool.symbol)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(tool.shortTitle)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.86))
                            .frame(width: 56, height: 46)
                            .contentShape(.rect(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            selected ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                            in: .rect(cornerRadius: 13)
                        )
                        .accessibilityLabel(tool.title)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }

            HStack(spacing: 8) {
                Text(model.selectedGradeTool.title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 44, alignment: .leading)
                    .lineLimit(1)

                Slider(
                    value: Binding(
                        get: { model.selectedGradeValue },
                        set: { model.setGradeValue(model.selectedGradeTool, $0) }
                    ),
                    in: model.selectedGradeTool.range,
                    onEditingChanged: { editing in
                        if editing {
                            model.beginInteractiveEdit()
                        } else {
                            model.endInteractiveEdit()
                        }
                    }
                )
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel(model.selectedGradeTool.title)
                .accessibilityIdentifier("video-grade-slider")

                Text(model.selectedGradeTool.displayValue(model.selectedGradeValue))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)

                Button {
                    model.resetGradeTool()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .opacity(abs(model.selectedGradeValue - model.selectedGradeTool.neutralValue) > 0.0001 ? 1 : 0.3)
                .disabled(abs(model.selectedGradeValue - model.selectedGradeTool.neutralValue) <= 0.0001)
                .accessibilityLabel("重置\(model.selectedGradeTool.title)")
            }
            .padding(.horizontal, 2)

            Text("主调色位于 LOG 还原之后、创意 LUT 之前；参数与照片编辑器保持一致")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
        }
    }

    // MARK: - Trim panel

    private var trimPanel: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Label("裁剪范围", systemImage: "scissors")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                Spacer(minLength: 0)
                Text("\(formatTime(model.recipe.trimStart)) – \(formatTime(model.trimEnd))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.yellow.opacity(0.95))
                    .monospacedDigit()
            }
            .padding(.horizontal, 2)

            HStack(spacing: 8) {
                Text("起点")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(width: 30, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { model.recipe.trimStart },
                        set: { model.setTrimStart($0) }
                    ),
                    in: 0...max(model.duration - 0.3, 0.01),
                    onEditingChanged: { editing in
                        if editing {
                            model.beginInteractiveEdit()
                        } else {
                            model.endInteractiveEdit()
                        }
                    }
                )
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel("裁剪起点")
                .accessibilityIdentifier("video-trim-start")
                Text(formatTime(model.recipe.trimStart))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.82))
                    .monospacedDigit()
                    .frame(width: 50, alignment: .trailing)
            }
            .padding(.horizontal, 2)

            HStack(spacing: 8) {
                Text("终点")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(width: 30, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { model.trimEnd },
                        set: { model.setTrimEnd($0) }
                    ),
                    in: (model.recipe.trimStart + 0.3)...max(model.duration, model.recipe.trimStart + 0.31),
                    onEditingChanged: { editing in
                        if editing {
                            model.beginInteractiveEdit()
                        } else {
                            model.endInteractiveEdit()
                        }
                    }
                )
                .tint(.yellow)
                .controlSize(.small)
                .accessibilityLabel("裁剪终点")
                .accessibilityIdentifier("video-trim-end")
                Text(formatTime(model.trimEnd))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.82))
                    .monospacedDigit()
                    .frame(width: 50, alignment: .trailing)
            }
            .padding(.horizontal, 2)

            HStack(spacing: 8) {
                Button {
                    model.toggleMute()
                } label: {
                    Label(model.recipe.isMuted ? "已静音" : "保留原声", systemImage: model.recipe.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(model.recipe.isMuted ? Color.black : Color.white.opacity(0.88))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(
                    model.recipe.isMuted ? .regular.tint(.yellow).interactive() : .regular.interactive(),
                    in: .capsule
                )
                .accessibilityLabel(model.recipe.isMuted ? "取消静音" : "静音导出")
                .accessibilityIdentifier("video-mute")

                Button {
                    model.resetTrim()
                } label: {
                    Label("重置裁剪", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(model.isTrimmed ? Color.white.opacity(0.9) : Color.white.opacity(0.35))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .disabled(!model.isTrimmed)
                .accessibilityLabel("重置裁剪")

                Spacer(minLength: 0)

                Text("成片 \(formatTime(model.trimmedDuration))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.74))
                    .monospacedDigit()
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - Helpers

    private func formatTime(_ seconds: Double) -> String {
        let value = max(seconds, 0)
        let minutes = Int(value) / 60
        let secs = Int(value) % 60
        let tenths = Int((value - floor(value)) * 10)
        return String(format: "%d:%02d.%d", minutes, secs, tenths)
    }

    #if DEBUG
    private func applyScreenshotEnvironmentIfNeeded() async {
        let env = ProcessInfo.processInfo.environment
        guard env["PHOTOAPPLE_SCREENSHOT_MODE"] == "1" else { return }
        try? await Task.sleep(for: .milliseconds(500))

        if let raw = env["PHOTOAPPLE_VIDEO_LOG_PROFILE"], let profile = LogProfile(rawValue: raw) {
            model.selectLogProfile(profile)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_LOG_EXPOSURE"], let value = Double(raw) {
            model.setLOGValue(.exposure, value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_LOG_TEMPERATURE"], let value = Double(raw) {
            model.setLOGValue(.temperature, value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_LOG_TOOL"], let tool = LOGTool(rawValue: raw) {
            model.selectedLOGTool = tool
        }
        if let raw = env["PHOTOAPPLE_VIDEO_LUT"], !raw.isEmpty, raw != "none" {
            model.selectLUT(raw)
            if let intensity = env["PHOTOAPPLE_VIDEO_LUT_INTENSITY"], let value = Double(intensity) {
                model.setLUTIntensity(value)
            }
        }
        if let raw = env["PHOTOAPPLE_VIDEO_GRADE_TOOL"], let tool = VideoGradeTool(rawValue: raw) {
            model.selectedGradeTool = tool
        }
        if let raw = env["PHOTOAPPLE_VIDEO_EXPOSURE"], let value = Double(raw) {
            model.setGradeValue(.exposure, value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_CONTRAST"], let value = Double(raw) {
            model.setGradeValue(.contrast, value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_TRIM_START"], let value = Double(raw) {
            model.setTrimStart(value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_TRIM_END"], let value = Double(raw) {
            model.setTrimEnd(value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_AT"], let value = Double(raw) {
            model.seek(to: value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_TAB"], let tab = VideoEditorTab(rawValue: raw) {
            model.activeTab = tab
        }
        model.pausePlayback()
    }
    #endif
}

/// 无系统控制条的播放器图层，配合页面内联播放/时间轴控件使用。
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer?

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}