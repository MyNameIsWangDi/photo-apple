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
    @State private var isScrubbing = false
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

            VStack(spacing: 0) {
                topBar
                previewArea
                playbackBar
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
        HStack(spacing: 0) {
            flatIconButton(systemName: "xmark", label: "关闭", identifier: "video-close") {
                model.pausePlayback()
                dismiss()
            }

            flatIconButton(systemName: "arrow.uturn.backward", label: "撤销", identifier: "video-undo") {
                model.undo()
            }
            .opacity(model.canUndo ? 1 : 0.3)
            .disabled(!model.canUndo)

            flatIconButton(systemName: "arrow.uturn.forward", label: "重做", identifier: "video-redo") {
                model.redo()
            }
            .opacity(model.canRedo ? 1 : 0.3)
            .disabled(!model.canRedo)

            Spacer(minLength: 2)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.toggleCompare()
                }
            } label: {
                Text(model.showsOriginal ? "原片" : "对比")
                    .appFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(model.showsOriginal ? AppDesign.Palette.accent : AppDesign.Palette.textPrimary.opacity(0.9))
                    .padding(.horizontal, 10)
                    .frame(height: AppDesign.Layout.minTap)
                    .overlay(alignment: .bottom) {
                        if model.showsOriginal {
                            Rectangle().fill(EditorPalette.yellow).frame(width: 18, height: 2)
                        }
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!model.recipe.hasColorEdits)
            .opacity(model.recipe.hasColorEdits ? 1 : 0.35)
            .accessibilityLabel(model.showsOriginal ? "退出原片对比" : "对比原片")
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
                    Text(model.isExporting ? "导出 \(Int(((model.exportProgress ?? 0) * 100).rounded()))%" : "导出")
                        .appFont(size: 13.5, weight: .bold, relativeTo: .footnote)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .frame(height: AppDesign.Layout.minTap)
                .background(AppDesign.Palette.accent)
                .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle(pressedOpacity: 0.78))
            .disabled(model.isLoading || model.isExporting || model.errorMessage != nil && model.player == nil)
            .padding(.horizontal, 10)
            .accessibilityLabel(model.isExporting ? "正在导出视频" : "导出视频到相册")
            .accessibilityIdentifier("video-export")
        }
        .frame(height: AppDesign.Layout.topBarHeight)
        .background(EditorPalette.dock)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.hairline).frame(height: AppDesign.Layout.hairlineWidth)
        }
    }

    private func flatIconButton(
        systemName: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 42, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            Color(white: 0.035)

            if let player = model.player {
                PlayerLayerView(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .onTapGesture {
                        Haptics.selection()
                        model.togglePlayback()
                    }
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
                    VStack(spacing: 6) {
                        Text(status)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        if model.isExporting, let progress = model.exportProgress {
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.16))
                                Rectangle()
                                    .fill(EditorPalette.yellow)
                                    .frame(width: max(2, CGFloat(148 * min(max(progress, 0), 1))))
                            }
                            .frame(width: 148, height: 3)
                            .accessibilityIdentifier("video-export-progress")
                            .accessibilityValue("\(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: model.isExporting ? 50 : 32)
                    .background(Color.black.opacity(0.82))
                    .overlay {
                        Rectangle().stroke(EditorPalette.hairline, lineWidth: 0.5)
                    }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .animation(.snappy(duration: 0.2), value: model.errorMessage)
            .animation(.snappy(duration: 0.2), value: model.savedMessage)
            .animation(.easeInOut(duration: 0.18), value: model.statusMessage)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(.rect)
    }

    /// 独立于画面的播放控制条：时间、裁剪范围与进度都落在纯色底板上，
    /// 不会压住视频内容或字幕，同时支持在时间轴上直接拖动定位。
    private var playbackBar: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.selection()
                model.togglePlayback()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: AppDesign.Layout.minTap, height: AppDesign.Layout.minTap)
                    .background(AppDesign.Palette.accent)
                    .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle(pressedOpacity: 0.78))
            .accessibilityLabel(model.isPlaying ? "暂停视频" : "播放视频")
            .accessibilityIdentifier("video-play")

            Text("\(formatTime(model.currentTime)) / \(formatTime(model.trimEnd))")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.86))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("video-time")

            if model.isTrimmed || model.recipe.hasSpeedChange {
                Text(playbackBadgeText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                    .padding(.horizontal, 6)
                    .frame(height: 22)
                    .background(EditorPalette.yellow.opacity(0.12))
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier(model.recipe.hasSpeedChange ? "video-speed-badge" : "video-trim-badge")
            }

            timelineScrubber
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(EditorPalette.dock)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: 0.5)
        }
        .disabled(model.player == nil)
        .opacity(model.player == nil ? 0.45 : 1)
    }

    /// 播放条上的状态胶囊：裁剪、静音与变速合并显示，避免挤占时间轴宽度。
    private var playbackBadgeText: String {
        var parts: [String] = []
        let startTrimmed = model.recipe.trimStart > 0.05
        let endTrimmed = abs(model.trimEnd - model.duration) > 0.05
        if startTrimmed || endTrimmed {
            parts.append("裁剪 \(formatTime(model.trimmedDuration))")
        }
        if model.recipe.isMuted {
            parts.append("静音")
        }
        if model.recipe.hasSpeedChange {
            parts.append(model.speedLabel)
        }
        return parts.joined(separator: " · ")
    }

    private var timelineScrubber: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let total = max(model.duration, 0.01)
            let startRatio = min(max(model.recipe.trimStart / total, 0), 1)
            let endRatio = min(max(model.trimEnd / total, 0), 1)
            let playRatio = min(max(model.currentTime / total, 0), 1)
            let playedEnd = min(max(playRatio, startRatio), endRatio)

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.white.opacity(0.16))
                    .frame(width: width, height: 3)
                Rectangle()
                    .fill(EditorPalette.yellow.opacity(0.32))
                    .frame(width: max((endRatio - startRatio) * width, 2), height: 3)
                    .offset(x: startRatio * width)
                Rectangle()
                    .fill(EditorPalette.yellow)
                    .frame(width: max((playedEnd - startRatio) * width, 0), height: 3)
                    .offset(x: startRatio * width)
                Rectangle()
                    .fill(.white.opacity(0.94))
                    .frame(width: 2, height: 14)
                    .offset(x: max(min(playRatio * width - 1, width - 2), 0))
            }
            .frame(width: width, height: 24, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isScrubbing {
                            isScrubbing = true
                            model.pausePlayback()
                            Haptics.selection()
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        model.seek(to: ratio * total)
                    }
                    .onEnded { _ in
                        isScrubbing = false
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(formatTime(model.currentTime)) / \(formatTime(model.trimEnd))")
            .accessibilityIdentifier("video-timeline")
        }
        .frame(height: 24)
    }

    private func statusBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Color.black.opacity(0.72))
            .overlay {
                Rectangle().stroke(tint.opacity(0.45), lineWidth: 0.5)
            }
    }

    // MARK: - Bottom studio

    private var bottomStudio: some View {
        VStack(spacing: 0) {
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
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(height: 228, alignment: .topLeading)
            .background(EditorPalette.panel)
            .transition(.opacity)
            .disabled(model.isExporting)
            .opacity(model.isExporting ? 0.55 : 1)
        }
        .background(EditorPalette.panel.ignoresSafeArea(edges: .bottom))
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(VideoEditorTab.allCases) { tab in
                let isSelected = model.activeTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        model.activeTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                            .frame(height: 20)
                        Text(tab.title)
                            .appFont(size: 11, weight: isSelected ? .semibold : .medium, relativeTo: .caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(isSelected ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(isSelected ? AppDesign.Palette.accent : Color.clear)
                            .frame(width: 28, height: AppDesign.Layout.indicatorHeight)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("video-tab-\(tab.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .frame(height: 52)
        .background(EditorPalette.dock)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.hairline).frame(height: AppDesign.Layout.hairlineWidth)
        }
    }

    // MARK: - LOG panel

    private var logPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("LOG 还原")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                if let profile = model.recipe.logProfile {
                    Text("\(profile.gamut) → Rec.709")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(EditorPalette.yellow)
                        .padding(.horizontal, 5)
                        .frame(height: 18)
                        .background(EditorPalette.yellow.opacity(0.12))
                }
                Spacer(minLength: 0)
                if model.recipe.hasLogConversion || model.recipe.hasLUT {
                    Button {
                        model.resetLUTAndLog()
                    } label: {
                        Text("重置")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(EditorPalette.yellow)
                            .frame(height: 26)
                            .padding(.horizontal, 4)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("重置 LOG 与 LUT")
                }
            }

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
                .padding(.vertical, 1)
            }

            if let profile = model.recipe.logProfile {
                Text("\(profile.title) · \(profile.deviceHint)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(LOGTool.allCases) { tool in
                            let selected = model.selectedLOGTool == tool
                            Button {
                                withAnimation(.snappy(duration: 0.18)) {
                                    model.selectedLOGTool = tool
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: tool.symbol)
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(tool.shortTitle)
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(tool.displayValue(tool.value(in: model.recipe)))
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .opacity(0.82)
                                }
                                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.82))
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .background(selected ? EditorPalette.yellow : Color.white.opacity(0.07))
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("LOG \(tool.title)")
                        }
                    }
                }

                logSliderRow
            } else {
                Text("选择相机 Log 曲线，先将灰平画面还原为 Rec.709，再叠加 LUT 与主调色")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.recipe.logProfile)
    }

    private func logChip(title: String, subtitle: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.18)) {
                action()
            }
        } label: {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .opacity(0.72)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.82))
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(selected ? EditorPalette.yellow : Color.white.opacity(0.07))
            .overlay(alignment: .bottom) {
                if selected {
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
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
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) > 0.0001 ? 1 : 0.3)
            .disabled(abs(model.selectedLOGValue - model.selectedLOGTool.neutralValue) <= 0.0001)
            .accessibilityLabel("重置 LOG \(model.selectedLOGTool.title)")
        }
    }

    // MARK: - LUT panel

    private var lutPanel: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                Text("创意 LUT")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                if let item = model.selectedLUTItem {
                    Text(item.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    model.exportLookCube()
                } label: {
                    Text("导出 .cube")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .frame(height: 26)
                        .padding(.horizontal, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!model.recipe.hasColorEdits)
                .opacity(model.recipe.hasColorEdits ? 1 : 0.35)
                .accessibilityIdentifier("video-lut-export")
                .accessibilityLabel("导出当前调色为 LUT")

                Button {
                    showsImporter = true
                } label: {
                    Label("导入 .cube", systemImage: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(EditorPalette.yellow)
                        .frame(height: 26)
                        .padding(.horizontal, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("video-lut-import")
                .accessibilityLabel("导入 LUT")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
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
                .padding(.vertical, 2)
            }

            if model.recipe.lutID != nil, let item = model.selectedLUTItem {
                HStack(spacing: 8) {
                    Text("强度")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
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
                    .tint(EditorPalette.yellow)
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
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.red.opacity(0.9))
                                .frame(width: 28, height: 28)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除导入的 LUT")
                        .accessibilityIdentifier("video-lut-delete-imported")
                    }
                }
            } else {
                Text("点选 LUT 即可实时预览，选中后可调强度；支持导入 / 导出标准 .cube 文件")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30)
            }

            if let url = model.exportedCubeURL {
                videoCubeShareRow(url: url)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.recipe.lutID)
        .animation(.snappy(duration: 0.2), value: model.exportedCubeURL)
    }

    /// 导出 .cube 后的内联分享行：与照片编辑器一致，使用系统分享面板保存到“文件”。
    private func videoCubeShareRow(url: URL) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.green)
            Text(url.lastPathComponent)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
            Spacer(minLength: 0)
            ShareLink(item: url) {
                Text("分享")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(EditorPalette.yellow)
                    .frame(height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("video-lut-share")
            Button {
                model.clearExportedCube()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 26, height: 26)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("清除导出的 LUT")
            .accessibilityIdentifier("video-lut-clear")
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(Color.white.opacity(0.05))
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
                        Rectangle()
                            .stroke(EditorPalette.yellow, lineWidth: 2.5)
                    }
                }
                .frame(width: 58, height: 58)
                .overlay(alignment: .topLeading) {
                    if isImported {
                        Text("导入")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.9))
                            .padding(3)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        Text("✓")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.black)
                            .frame(width: 16, height: 16)
                            .background(EditorPalette.yellow)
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
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(VideoGradeTool.allCases) { tool in
                        let selected = model.selectedGradeTool == tool
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                model.selectedGradeTool = tool
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tool.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tool.shortTitle)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? EditorPalette.yellow : Color.white.opacity(0.58))
                            .padding(.horizontal, 9)
                            .frame(height: 38)
                            .overlay(alignment: .bottom) {
                                if selected {
                                    Rectangle().fill(EditorPalette.yellow).frame(width: 20, height: 2)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tool.title)
                    }
                }
            }

            HStack(spacing: 8) {
                Text(model.selectedGradeTool.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(width: 60, alignment: .leading)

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
                .tint(EditorPalette.yellow)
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
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .opacity(abs(model.selectedGradeValue - model.selectedGradeTool.neutralValue) > 0.0001 ? 1 : 0.3)
                .disabled(abs(model.selectedGradeValue - model.selectedGradeTool.neutralValue) <= 0.0001)
                .accessibilityLabel("重置\(model.selectedGradeTool.title)")
            }

            Text("主调色位于 LOG 还原之后、创意 LUT 之前；参数与照片编辑器保持一致")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.46))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Trim panel

    private var trimPanel: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                Text("裁剪范围")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer(minLength: 0)
                Text("\(formatTime(model.recipe.trimStart)) – \(formatTime(model.trimEnd))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(EditorPalette.yellow)
                    .monospacedDigit()
            }

            HStack(spacing: 8) {
                Text("起点")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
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

            HStack(spacing: 8) {
                Text("终点")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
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

            HStack(spacing: 6) {
                Text("速度")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
                    .frame(width: 30, alignment: .leading)
                ForEach(VideoEditRecipe.speedOptions, id: \.self) { option in
                    let isSelected = abs(model.recipe.speed - option) < 0.001
                    Button {
                        model.setSpeed(option)
                        Haptics.selection()
                    } label: {
                        Text(String(format: "%g×", option))
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.74))
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(isSelected ? EditorPalette.yellow : Color.white.opacity(0.07))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("速度 \(String(format: "%g×", option))")
                    .accessibilityIdentifier("video-speed-\(String(format: "%g", option))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            HStack(spacing: 8) {
                Button {
                    model.toggleMute()
                } label: {
                    Label(model.recipe.isMuted ? "已静音" : "保留原声", systemImage: model.recipe.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(model.recipe.isMuted ? Color.black : Color.white.opacity(0.86))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(model.recipe.isMuted ? EditorPalette.yellow : Color.white.opacity(0.07))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.recipe.isMuted ? "取消静音" : "静音导出")
                .accessibilityIdentifier("video-mute")

                Button {
                    model.resetTrim()
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(model.hasTrimEdits ? Color.white.opacity(0.86) : Color.white.opacity(0.28))
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Color.white.opacity(0.07))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!model.hasTrimEdits)
                .accessibilityLabel("重置裁剪与速度")
                .accessibilityIdentifier("video-trim-reset")

                Spacer(minLength: 0)

                Text("成片 \(formatTime(model.trimmedDuration))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.68))
                    .monospacedDigit()
                    .accessibilityIdentifier("video-output-duration")
            }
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
        if let raw = env["PHOTOAPPLE_VIDEO_SPEED"], let value = Double(raw) {
            model.setSpeed(value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_AT"], let value = Double(raw) {
            model.seek(to: value)
        }
        if let raw = env["PHOTOAPPLE_VIDEO_TAB"], let tab = VideoEditorTab(rawValue: raw) {
            model.activeTab = tab
        }
        model.pausePlayback()
        try? await Task.sleep(for: .milliseconds(1500))
        DebugScreenshotMarker.markReady()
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