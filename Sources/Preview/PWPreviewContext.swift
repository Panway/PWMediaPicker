import CoreGraphics
import Foundation
import Photos

/// 打开预览时传进去的一整套参数。
///
/// 故意不传列表页控制器：预览页只依赖这些值和 delegate，
/// 既能单独复用，也不会出现两个控制器互相持有导致的内存泄漏。
struct PWPreviewContext {
    enum Mode {
        /// 当前筛选、排序后的完整列表
        case all
        /// 只预览已选项，按选择顺序
        case selectedOnly
    }

    let mode: Mode
    /// all 模式是当前筛选排序后的快照；selectedOnly 模式是已选项快照。
    /// 数组是值类型，1 万项也只是一次引用计数，不会真的拷贝内存。
    let items: [PWMediaItem]
    /// 打开时定位到第几项。
    let startIndex: Int
    /// 列表页和预览页共用的选中状态。
    let store: PWSelectionStore
    let fileSizeProvider: PWFileSizeProvider
    let imageManager: PHCachingImageManager
    /// 按 id 查全量数据（不受当前筛选影响）。
    /// 已选项可能被筛选条件排除掉，缩略图条要靠它才能显示出那些项的缩略图。
    let itemLookup: (String) -> PWMediaItem?
}

/// 预览页回调列表页的事件。
/// 预览页不直接操作列表页，只通过这几个方法沟通。
protocol PWMediaPreviewDelegate: AnyObject {
    /// 翻页时通知，列表据此滚动到对应位置。
    func previewDidMove(to itemID: String)
    /// 点"完成"，结束整个选择流程。
    func previewDidFinish(selected: [PHAsset])
    /// 缩放转场用：返回某项在 window 坐标系里的位置，不可见时返回 nil。
    func previewSourceFrame(for itemID: String) -> CGRect?
    /// 转场期间隐藏/显示源单元格，避免出现两张一模一样的图。
    func previewSetSourceHidden(_ hidden: Bool, for itemID: String)
}

extension PWMediaPreviewDelegate {
    // 缩放转场是 P1，首版不实现，给默认实现省得列表页写空方法
    func previewSourceFrame(for itemID: String) -> CGRect? { nil }
    func previewSetSourceHidden(_ hidden: Bool, for itemID: String) {}
}
