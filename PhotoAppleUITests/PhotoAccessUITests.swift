import XCTest

final class PhotoAccessUITests: XCTestCase {
    /// CI 截图前运行：启动到图库页，等待系统相册权限弹窗并点击「Allow Full Access」。
    /// 模拟器上 iOS 26 的 simctl privacy / TCC 注入无法可靠预授权相册，真实点击一次后
    /// 后续 simctl 启动就能直接进入已授权的图库与编辑器页面。
    @MainActor
    func testGrantPhotoLibraryAccess() throws {
        let app = XCUIApplication()
        app.launchEnvironment["PHOTOAPPLE_INITIAL_TAB"] = "library"
        app.launchEnvironment["PHOTOAPPLE_SCREENSHOT_MODE"] = "1"
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Allow Full Access", "允许完全访问", "允许完整访问", "Allow Access to All Photos"]

        var tapped = false
        for _ in 0..<30 {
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
            if tapped { break }
            Thread.sleep(forTimeInterval: 0.5)
        }

        if !tapped {
            // 权限可能已由其他 UI 测试授予，此时不会再弹系统弹窗，只要图库已可用即可。
            tapped = app.buttons["选择"].waitForExistence(timeout: 12)
        }
        XCTAssertTrue(tapped, "Photo library full-access button should be tappable or access already granted")
        XCTAssertTrue(
            app.buttons["选择"].waitForExistence(timeout: 15) || app.staticTexts["图库"].exists,
            "Library screen should be visible after granting photo access"
        )
    }
}
