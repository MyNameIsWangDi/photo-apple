@preconcurrency import AVFoundation
import Foundation
import Testing
@testable import PhotoApple

@MainActor
struct CameraSupportTests {
    @Test func shutterPresetsAreOrderedAndValid() {
        let presets = CameraModel.manualShutterPresets
        #expect(!presets.isEmpty)
        #expect(presets.allSatisfy { $0 > 0 })
        for (lhs, rhs) in zip(presets, presets.dropFirst()) {
            #expect(lhs < rhs, "快门档位应从快到慢排列")
        }
    }

    @Test func shutterLabelFormatting() {
        #expect(CameraModel.shutterLabel(for: 1.0 / 8000.0) == "1/8000s")
        #expect(CameraModel.shutterLabel(for: 1.0 / 60.0) == "1/60s")
        #expect(CameraModel.shutterLabel(for: 0.5) == "0.5s")
        #expect(CameraModel.shutterLabel(for: 1.0) == "1.0s")
    }

    @Test func zoomLabelFormatting() {
        let model = CameraModel()
        #expect(model.zoomLabel(0.5) == "0.5×")
        #expect(model.zoomLabel(1.0) == "1×")
        #expect(model.zoomLabel(2.0) == "2×")
        #expect(model.zoomLabel(5.0) == "5×")
    }

    @Test func flashModeCycles() {
        #expect(FlashOption.off.next == .auto)
        #expect(FlashOption.auto.next == .on)
        #expect(FlashOption.on.next == .off)
        #expect(FlashOption.on.avMode == .on)
    }

    @Test func captureModesComplete() {
        #expect(CaptureMode.allCases.count == 3)
        #expect(CaptureMode.allCases.map(\.title) == ["照片", "视频", "专业"])
    }

    @Test func manualStateClampingAndReadouts() {
        let model = CameraModel()
        model.minISO = 50
        model.maxISO = 1600
        model.supportsManualExposure = true
        model.supportsManualWhiteBalance = true
        model.supportsManualFocus = true

        // 未启用手动模式时滑块只更新状态、不触发设备
        model.setManualISO(99999)
        #expect(model.manualISO == 1600)
        model.setManualISO(1)
        #expect(model.manualISO == 50)

        model.setManualExposureEnabled(true)
        model.setManualISO(400)
        #expect(model.isoText == "400")

        model.setManualShutterIndex(999)
        #expect(model.manualShutterIndex == CameraModel.manualShutterPresets.count - 1)
        model.setManualShutterIndex(-5)
        #expect(model.manualShutterIndex == 0)
        #expect(model.shutterText == "1/8000s")

        model.setManualExposureEnabled(false)
        // 设备不可用时读数来自自动曝光（0 → 占位符），手动档位保留
        #expect(model.isoText == "—")
        #expect(model.shutterText == "—")

        model.setWBTemperature(12000)
        #expect(model.wbTemperature == 9000)
        model.setWBTemperature(1000)
        #expect(model.wbTemperature == 2500)
        #expect(model.wbText == "AUTO")
        model.setManualWhiteBalanceEnabled(true)
        #expect(model.wbText == "2500K")

        model.setFocusLensPosition(3)
        #expect(model.focusLensPosition == 1)
        model.setFocusLensPosition(-2)
        #expect(model.focusLensPosition == 0)
        #expect(model.focusText == "AF")
        model.setManualFocusEnabled(true)
        #expect(model.focusText == "0.00")
    }

    @Test func exposureBiasTextFormatting() {
        let model = CameraModel()
        model.setExposureBias(0.5)
        #expect(model.exposureBiasText == "+0.5")
        model.setExposureBias(-1.26)
        #expect(model.exposureBiasText == "-1.3")
    }

    @Test func recordingTimeFormatting() {
        let model = CameraModel()
        model.recordingDuration = 75
        #expect(model.recordingTimeText == "01:15")
    }
}