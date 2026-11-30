import XCTest

/// 冒烟测试：确认 Demo 能启动、首页关键元素在。
///
/// 选择器的真实交互（筛选、排序、滑动多选）依赖真实相册和手势，不适合放在 UI 测试里，
/// 那部分按 SELF_TEST.md 的人工走查清单验证。
///
/// 注意：UI 测试在 Mac Catalyst 上跑不起来，用 iOS 模拟器或真机执行。
final class MediaPickerDemoUITests: XCTestCase {

    override func setUpWithError() throws {
        // 一条断言失败就停，避免后面的错误信息互相干扰
        continueAfterFailure = false
    }

    @MainActor
    func testDemoShowsEntryButton() throws {
        let app = XCUIApplication()
        app.launch()

        // 首页必须有入口按钮，没有就说明启动流程或布局出了问题
        let openButton = app.buttons["打开媒体选择器"]
        XCTAssertTrue(openButton.waitForExistence(timeout: 15), "首页没有找到「打开媒体选择器」按钮")
        XCTAssertTrue(openButton.isHittable, "入口按钮存在但点不到，检查是否被遮挡")
    }

    @MainActor
    func testDemoShowsTitle() throws {
        let app = XCUIApplication()
        app.launch()

        // 标题只是静态文案，用来确认首页确实渲染完成
        XCTAssertTrue(app.staticTexts["MediaPicker 示例"].waitForExistence(timeout: 15), "首页标题没渲染出来")
    }
}
