import XCTest

/// 模拟真实用户的关键流程：图库点按先预览、再进编辑；人像精修；滤镜强度；水印边框；拼图。
final class FeatureFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["PHOTOAPPLE_INITIAL_TAB"] = "library"
        app.launchEnvironment["PHOTOAPPLE_SCREENSHOT_MODE"] = "1"
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Allow Full Access", "允许完全访问", "允许完整访问", "Allow Access to All Photos"]
        let deadline = Date().addingTimeInterval(18)
        while Date() < deadline {
            if app.buttons["选择"].exists { break }
            var tapped = false
            for label in labels {
                for container in [springboard, app] {
                    let button = container.buttons[label]
                    if button.exists {
                        button.tap()
                        tapped = true
                        break
                    }
                }
                if tapped { break }
            }
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(app.buttons["选择"].waitForExistence(timeout: 20), "图库应在授权后显示")
        return app
    }

    @MainActor
    private func openFirstPhotoEditor(_ app: XCUIApplication) {
        let thumb = app.buttons.matching(NSPredicate(format: "label IN %@", ["照片缩略图", "实况照片缩略图"])).firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 20), "图库应加载出照片缩略图")
        thumb.tap()

        let close = app.buttons["preview-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 12), "点按缩略图应先进入预览页")
        XCTAssertFalse(app.buttons["人像精修"].exists, "预览页不应直接是编辑器")
        XCTAssertTrue(app.buttons["preview-share"].waitForExistence(timeout: 6), "预览页应提供系统分享入口")

        let edit = app.buttons["编辑照片"].exists ? app.buttons["编辑照片"] : app.buttons["编辑实况照片"]
        XCTAssertTrue(edit.waitForExistence(timeout: 12), "预览页应提供进入编辑的按钮")
        edit.tap()

        XCTAssertTrue(app.buttons["人像精修"].waitForExistence(timeout: 20), "编辑器应加载完成")
        XCTAssertTrue(app.buttons["调整"].exists, "内联工作台应显示一级模式胶囊")
    }

    @MainActor
    func testTapPhotoOpensPreviewThenPortraitEditor() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        app.buttons["人像精修"].tap()
        XCTAssertTrue(app.buttons["一键美颜"].waitForExistence(timeout: 12), "人像面板应显示内容")
        app.buttons["一键美颜"].tap()
        XCTAssertTrue(app.buttons["一键美颜"].isSelected, "点按后一键美颜卡片应处于选中态")
        XCTAssertTrue(app.buttons["添加水印边框"].exists, "内联工作台无需弹窗确认即可继续切换模式")
        XCTAssertFalse(app.buttons["完成"].exists, "V9 内联面板不应再出现弹窗式完成按钮")
        app.buttons["人像精修"].tap()
        XCTAssertTrue(app.buttons["一键美颜"].exists)
        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testFilterIntensityAndWatermarkFlow() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        app.buttons["滤镜"].tap()
        let film = app.buttons["胶片"]
        XCTAssertTrue(film.waitForExistence(timeout: 10), "预设栏应显示胶片滤镜")
        film.tap()
        XCTAssertTrue(app.staticTexts["强度"].waitForExistence(timeout: 8), "选择预设后应出现强度滑杆")

        XCTAssertTrue(app.buttons["添加水印边框"].waitForExistence(timeout: 8), "应有水印边框入口")
        app.buttons["添加水印边框"].tap()

        let whiteFrame = app.buttons["白边"]
        XCTAssertTrue(whiteFrame.waitForExistence(timeout: 12), "水印面板应列出画框样式")
        whiteFrame.tap()
        XCTAssertTrue(app.staticTexts["实时预览"].waitForExistence(timeout: 10), "选择画框后应显示实时预览")
        XCTAssertTrue(app.textFields["副标题"].exists, "水印面板应内联提供副标题输入")

        app.buttons["调整"].tap()
        XCTAssertTrue(app.staticTexts["实时预览"].waitForNonExistence(timeout: 4), "切换模式应直接收起水印面板")
        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testSelectThreePhotosAndOpenCollage() throws {
        let app = launchLibrary()

        let selectButton = app.buttons["选择"]
        XCTAssertTrue(selectButton.waitForExistence(timeout: 10))
        selectButton.tap()

        let photos = app.buttons.matching(NSPredicate(format: "label == %@", "照片缩略图"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 15), "图库至少应有 3 张照片用于拼图")
        XCTAssertGreaterThanOrEqual(photos.count, 3, "图库至少应有 3 张照片用于拼图")
        // 直接点按首行前三格的中心坐标，避免 SwiftUI 网格单元格无障碍 frame 在选中态下的定位偏差。
        let columnCenters: [CGFloat] = [0.10, 0.30, 0.50]
        for normalizedX in columnCenters {
            app.coordinate(withNormalizedOffset: CGVector(dx: normalizedX, dy: 0.24)).tap()
            Thread.sleep(forTimeInterval: 0.35)
        }
        XCTAssertTrue(app.staticTexts["已选 3 项"].waitForExistence(timeout: 6), "点按前三张照片后应进入已选 3 项状态")

        let collageButton = app.buttons["拼图"]
        XCTAssertTrue(collageButton.waitForExistence(timeout: 10), "选择照片后应出现拼图按钮")
        collageButton.tap()

        XCTAssertTrue(app.buttons["保存拼图到图库"].waitForExistence(timeout: 20), "拼图面板应显示并生成预览")
        let magazineTemplate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "杂志封面")).firstMatch
        if magazineTemplate.exists {
            magazineTemplate.tap()
        }
        XCTAssertTrue(app.buttons["保存拼图到图库"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["重置拼图样式"].exists, "拼图页应内联提供样式重置")
        XCTAssertTrue(app.buttons["背景 雾粉"].exists, "拼图页应内联提供背景色板")
        app.buttons["collage-close"].tap()
    }

    @MainActor
    func testCameraInlineToolsTrayAndModeStrip() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PHOTOAPPLE_SCREENSHOT_MODE"] = "1"
        app.launch()

        XCTAssertTrue(app.buttons["camera-tools-toggle"].waitForExistence(timeout: 12), "相机页应显示顶部工具入口")
        XCTAssertTrue(app.buttons["camera-mode-photo"].exists, "相机页应显示内联模式条")
        XCTAssertTrue(app.buttons["camera-mode-video"].exists)
        XCTAssertTrue(app.buttons["camera-mode-pro"].exists)

        app.buttons["camera-tools-toggle"].tap()
        XCTAssertTrue(app.buttons["camera-tools-collapse"].waitForExistence(timeout: 8), "工具托盘应在页面内联展开，而非弹窗")
        XCTAssertTrue(app.buttons["网格"].exists, "内联托盘应包含网格工具")
        app.buttons["camera-tools-collapse"].tap()
        XCTAssertTrue(app.buttons["camera-tools-collapse"].waitForNonExistence(timeout: 4), "收起后托盘应消失")

        app.buttons["camera-mode-pro"].tap()
        XCTAssertTrue(app.buttons["camera-mode-pro"].isSelected, "模式条应可直接选择专业模式")
        XCTAssertTrue(app.buttons["ISO"].waitForExistence(timeout: 6), "专业模式应显示参数圆钮行")
        app.buttons["ISO"].tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 4), "专业参数滑杆应在页面内联展开")
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.68)

        app.buttons["camera-mode-video"].tap()
        XCTAssertTrue(app.buttons["camera-mode-video"].isSelected)
        XCTAssertFalse(app.buttons["ISO"].waitForExistence(timeout: 2), "切回视频模式应隐藏专业参数行")
    }

    // MARK: - V10 LUT / LOG / 视频调色

    @MainActor
    func testVideoTapOpensPreviewThenInlineVideoEditor() throws {
        let app = launchLibrary()

        let video = app.buttons["视频缩略图"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 25), "图库应展示样张视频缩略图")
        video.tap()

        XCTAssertTrue(app.buttons["preview-close"].waitForExistence(timeout: 12), "点按视频应先进入预览页")
        XCTAssertFalse(app.buttons["video-close"].exists, "预览页不应直接进入视频编辑器")

        let editVideo = app.buttons["preview-edit-video"]
        XCTAssertTrue(editVideo.waitForExistence(timeout: 10), "视频预览页应提供编辑视频入口")
        editVideo.tap()

        XCTAssertTrue(app.buttons["video-close"].waitForExistence(timeout: 25), "应进入内联视频调色工作台")
        XCTAssertTrue(app.buttons["video-tab-log"].exists, "视频工作台应有 LOG 还原分区")
        XCTAssertTrue(app.buttons["video-tab-lut"].exists)
        XCTAssertTrue(app.buttons["video-tab-grade"].exists)
        XCTAssertTrue(app.buttons["video-tab-trim"].exists)

        // 播放控制条独立于预览画面，避免进度与字幕重叠；时间轴可直接拖动定位。
        XCTAssertTrue(app.buttons["video-play"].waitForExistence(timeout: 10), "视频工作台应有内联播放按钮")
        let timeline = app.descendants(matching: .any).matching(identifier: "video-timeline").firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 8), "视频工作台应有可拖动时间轴")
        let timeLabel = app.staticTexts.matching(identifier: "video-time").firstMatch
        XCTAssertTrue(timeLabel.waitForExistence(timeout: 6), "播放条应显示当前时间与成片时长")
        app.buttons["video-play"].tap()
        app.buttons["video-play"].tap()
        let timelineStart = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        let timelineEnd = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        timelineStart.press(forDuration: 0.1, thenDragTo: timelineEnd)
        XCTAssertTrue(app.buttons["video-play"].exists, "拖动时间轴后应停留在工作台")

        app.buttons["video-tab-lut"].tap()
        XCTAssertTrue(app.buttons["video-lut-import"].waitForExistence(timeout: 10), "LUT 分区应内联提供导入入口")
        let tealLUT = app.buttons["video-lut-thumb-builtin.tealOrange"]
        XCTAssertTrue(tealLUT.waitForExistence(timeout: 20), "LUT 分区应展示内置 LUT 缩略图")
        tealLUT.tap()

        let exportCube = app.buttons["video-lut-export"]
        XCTAssertTrue(exportCube.waitForExistence(timeout: 8), "视频 LUT 分区应提供导出 .cube 入口")
        exportCube.tap()
        let cubeShareByID = app.buttons["video-lut-share"]
        let cubeShareByLabel = app.buttons["分享"]
        XCTAssertTrue(cubeShareByID.waitForExistence(timeout: 25) || cubeShareByLabel.exists, "导出 .cube 后应出现内联分享入口")

        // 对比原片是临时查看状态：继续调参数时应自动回到编辑结果，避免“拖滑杆没反应”。
        app.buttons["video-compare"].tap()
        XCTAssertTrue(app.buttons["退出原片对比"].waitForExistence(timeout: 6), "点按对比后应进入原片查看状态")
        let intensity = app.sliders["video-lut-intensity"]
        XCTAssertTrue(intensity.waitForExistence(timeout: 8), "选择 LUT 后应出现强度滑杆")
        intensity.adjust(toNormalizedSliderPosition: 0.45)
        XCTAssertTrue(app.buttons["对比原片"].waitForExistence(timeout: 6), "继续调整参数应自动退出原片对比")
        XCTAssertFalse(app.buttons["video-lut-share"].exists, "配方改动后应清除过期的 .cube 分享行")

        app.buttons["video-tab-trim"].tap()
        XCTAssertTrue(app.buttons["video-mute"].waitForExistence(timeout: 8), "裁剪分区应内联提供静音开关")
        let outputBefore = app.staticTexts["video-output-duration"]
        XCTAssertTrue(outputBefore.waitForExistence(timeout: 6), "裁剪分区应显示成片时长")
        let beforeDuration = outputBefore.label
        let speed15 = app.buttons["video-speed-1.5"]
        XCTAssertTrue(speed15.waitForExistence(timeout: 6), "裁剪分区应提供 0.5× / 1× / 1.5× / 2× 变速档位")
        speed15.tap()
        let speedBadge = app.staticTexts["video-speed-badge"]
        XCTAssertTrue(speedBadge.waitForExistence(timeout: 6), "变速后播放条应显示倍率标识")
        XCTAssertEqual(speedBadge.label, "1.5×")
        let afterDuration = app.staticTexts["video-output-duration"].label
        XCTAssertNotEqual(afterDuration, beforeDuration, "1.5× 变速后成片时长应按倍率折算")
        XCTAssertFalse(afterDuration.contains("0:03"), "3 秒视频 1.5× 后成片应短于原片，当前：\(afterDuration)")
        app.buttons["video-mute"].tap()
        app.buttons["video-close"].tap()
    }

    @MainActor
    func testVideoPreviewKeepsInfoAndDeleteInline() throws {
        let app = launchLibrary()

        let video = app.buttons["视频缩略图"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 25), "图库应展示样张视频缩略图")
        video.tap()

        XCTAssertTrue(app.buttons["preview-close"].waitForExistence(timeout: 12), "点按视频应先进入预览页")
        XCTAssertTrue(app.buttons["preview-video-info"].waitForExistence(timeout: 8))
        let videoToggle = app.buttons["preview-video-toggle"]
        XCTAssertTrue(videoToggle.waitForExistence(timeout: 10), "视频预览应使用页面内联播放控制")
        let durationLabel = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '00:03'")).firstMatch
        XCTAssertTrue(durationLabel.waitForExistence(timeout: 8), "视频预览应显示实际时长 00:03，而不是 00:00")
        videoToggle.tap()
        XCTAssertTrue(videoToggle.exists, "暂停后仍停留在视频预览页")

        app.buttons["preview-video-info"].tap()
        XCTAssertTrue(app.staticTexts["视频信息"].waitForExistence(timeout: 8), "信息面板应在预览页内联展示")
        XCTAssertFalse(app.buttons["preview-edit-video"].exists, "信息面板展开时应让出底部空间")
        app.buttons["info-close"].tap()
        XCTAssertTrue(app.buttons["preview-edit-video"].waitForExistence(timeout: 6), "关闭信息后应回到视频预览底栏")

        app.buttons["preview-video-delete"].tap()
        let cancelDelete = app.buttons["取消删除"]
        XCTAssertTrue(cancelDelete.waitForExistence(timeout: 6), "删除应在预览页内联确认，不弹系统弹窗")
        cancelDelete.tap()
        XCTAssertTrue(app.buttons["preview-edit-video"].waitForExistence(timeout: 6), "取消删除应留在预览页")

        app.buttons["preview-close"].tap()
        XCTAssertTrue(app.buttons["视频缩略图"].firstMatch.waitForExistence(timeout: 8), "关闭预览应回到图库")
    }

    @MainActor
    func testPhotoEditorLUTPanelSelectsLogAndExportsCube() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let lutMode = app.buttons["LUT 与 LOG"]
        XCTAssertTrue(lutMode.waitForExistence(timeout: 8), "内联工作台应提供 LUT 与 LOG 模式")
        lutMode.tap()

        XCTAssertTrue(app.buttons["lut-import"].waitForExistence(timeout: 12), "LUT 面板应内联提供 .cube 导入")
        let teal = app.buttons["lut-thumb-builtin.tealOrange"]
        XCTAssertTrue(teal.waitForExistence(timeout: 25), "应展示内置电影 LUT 缩略图")
        teal.tap()
        XCTAssertTrue(app.sliders["lut-intensity"].waitForExistence(timeout: 8), "选择 LUT 后应出现强度滑杆")

        let appleLog = app.buttons["log-chip-appleLog"]
        XCTAssertTrue(appleLog.waitForExistence(timeout: 8), "LOG 面板应列出 Apple Log")
        appleLog.tap()
        XCTAssertTrue(app.sliders["lut-intensity"].exists, "切换 LOG 后仍应停留在 LUT 面板")

        let export = app.buttons["lut-export"]
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        export.tap()
        let shareByID = app.buttons["lut-share"]
        let shareByLabel = app.buttons["分享"]
        XCTAssertTrue(shareByID.waitForExistence(timeout: 25) || shareByLabel.exists, "导出 .cube 后应提供内联分享入口")

        app.buttons["lut-reset"].tap()
        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorCurvePanelAppliesPresetAndChannel() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let curveMode = app.buttons["色彩曲线"]
        XCTAssertTrue(curveMode.waitForExistence(timeout: 8), "内联工作台应提供色彩曲线模式")
        curveMode.tap()

        let state = app.staticTexts["curve-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "曲线面板应显示调整状态")
        XCTAssertEqual(state.label, "未调整")

        let sCurve = app.buttons["curve-preset-sCurve"]
        XCTAssertTrue(sCurve.waitForExistence(timeout: 8), "曲线面板应提供一键预设")
        sCurve.tap()
        XCTAssertEqual(state.label, "已调整", "套用 S 曲线后状态应变为已调整")

        let red = app.buttons["curve-channel-red"]
        XCTAssertTrue(red.waitForExistence(timeout: 6), "曲线面板应可切换到红通道")
        red.tap()
        XCTAssertTrue(red.isSelected, "点按后红通道应处于选中态")

        let master = app.buttons["curve-channel-master"]
        XCTAssertTrue(master.exists)
        master.tap()

        let reset = app.buttons["curve-reset"]
        XCTAssertTrue(reset.exists)
        reset.tap()
        XCTAssertEqual(state.label, "未调整", "重置主曲线后应恢复线性")

        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorHSLPanelAdjustsBandAndResets() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let hslMode = app.buttons["HSL 分色"]
        XCTAssertTrue(hslMode.waitForExistence(timeout: 8), "内联工作台应提供 HSL 分色模式")
        hslMode.tap()

        let state = app.staticTexts["hsl-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "分色面板应显示调整状态")
        XCTAssertEqual(state.label, "未调整")

        let green = app.buttons["hsl-band-green"]
        XCTAssertTrue(green.waitForExistence(timeout: 8), "分色面板应列出绿色色相带")
        green.tap()
        XCTAssertTrue(green.isSelected, "点按后绿色色相带应处于选中态")

        let saturation = app.sliders["hsl-slider-saturation"]
        XCTAssertTrue(saturation.waitForExistence(timeout: 6), "分色面板应提供饱和度滑杆")
        saturation.adjust(toNormalizedSliderPosition: 0.8)

        let adjusted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "已调整 1"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [adjusted], timeout: 6), .completed, "调整分色后状态应显示已调整 1")

        let reset = app.buttons["hsl-reset"]
        XCTAssertTrue(reset.exists)
        reset.tap()
        let resetExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "未调整"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [resetExpectation], timeout: 6), .completed, "重置当前色相带后应恢复未调整")

        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorLocalMaskAppliesPresetAndResets() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let localMode = app.buttons["局部调整"]
        XCTAssertTrue(localMode.waitForExistence(timeout: 8), "内联工作台应提供局部调整模式")
        localMode.tap()

        let state = app.staticTexts["local-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "局部面板应显示调整状态")
        XCTAssertEqual(state.label, "未调整")

        let preset = app.buttons["local-preset-brightenSubject"]
        XCTAssertTrue(preset.waitForExistence(timeout: 8), "局部面板应提供提亮主体预设")
        preset.tap()
        let adjusted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "已调整"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [adjusted], timeout: 6), .completed, "套用局部预设后状态应显示已调整")

        let toneTab = app.buttons["local-section-tone"]
        XCTAssertTrue(toneTab.exists, "局部面板应提供光影分区")
        toneTab.tap()
        let exposure = app.sliders["local-slider-exposure"]
        XCTAssertTrue(exposure.waitForExistence(timeout: 6), "光影分区应提供曝光滑杆")
        exposure.adjust(toNormalizedSliderPosition: 0.72)

        let reset = app.buttons["local-reset"]
        XCTAssertTrue(reset.exists)
        reset.tap()
        let resetExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "未调整"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [resetExpectation], timeout: 6), .completed, "重置局部调整后应恢复未调整")

        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorBackdropStyleAppliesAndResets() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let backdropMode = app.buttons["背景虚化"]
        XCTAssertTrue(backdropMode.waitForExistence(timeout: 8), "内联工作台应提供背景虚化模式")
        backdropMode.tap()

        let state = app.staticTexts["backdrop-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10), "背景面板应显示启用状态")
        XCTAssertEqual(state.label, "未启用")

        let studio = app.buttons["backdrop-style-studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 8), "背景面板应提供影棚换底样式")
        studio.tap()

        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "已启用"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 20), .completed, "识别主体并应用样式后应显示已启用")

        let feather = app.sliders["backdrop-slider-feather"]
        XCTAssertTrue(feather.waitForExistence(timeout: 6), "背景面板应提供边缘羽化滑杆")
        feather.adjust(toNormalizedSliderPosition: 0.65)

        let reset = app.buttons["backdrop-reset"]
        XCTAssertTrue(reset.exists, "背景面板应提供重置")
        reset.tap()
        let resetExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "未启用"),
            object: state
        )
        XCTAssertEqual(XCTWaiter().wait(for: [resetExpectation], timeout: 6), .completed, "重置背景后应恢复未启用")

        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorCropPerspectiveAdjustsAndResets() throws {
        let app = launchLibrary()
        openFirstPhotoEditor(app)

        let cropMode = app.buttons["裁剪与旋转"]
        XCTAssertTrue(cropMode.waitForExistence(timeout: 8), "内联工作台应提供裁剪与旋转模式")
        cropMode.tap()

        let vertical = app.sliders["crop-perspective-vertical"]
        XCTAssertTrue(vertical.waitForExistence(timeout: 8), "裁剪面板应提供垂直透视滑杆")
        let horizontal = app.sliders["crop-perspective-horizontal"]
        XCTAssertTrue(horizontal.exists, "裁剪面板应提供水平透视滑杆")

        vertical.adjust(toNormalizedSliderPosition: 0.85)
        let reset = app.buttons["crop-reset-perspective"]
        XCTAssertTrue(reset.waitForExistence(timeout: 6), "裁剪面板应提供透视归零")
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: reset
        )
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: 6), .completed, "调整透视后透视归零应可用")

        reset.tap()
        let disabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == false"),
            object: reset
        )
        XCTAssertEqual(XCTWaiter().wait(for: [disabled], timeout: 6), .completed, "透视归零后按钮应恢复禁用")

        app.buttons["editor-close"].tap()
    }

    @MainActor
    func testCameraVideoModeShowsInlineLogToggle() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PHOTOAPPLE_SCREENSHOT_MODE"] = "1"
        app.launch()

        XCTAssertTrue(app.buttons["camera-mode-video"].waitForExistence(timeout: 12))
        app.buttons["camera-mode-video"].tap()
        let toggle = app.buttons["camera-log-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 6), "视频模式应内联显示 Apple Log 录制开关")
        toggle.tap()
        XCTAssertTrue(toggle.exists, "点按 LOG 开关应留在内联界面而无需弹窗")
    }
}
