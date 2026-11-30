import CoreGraphics
import Foundation

/// 预览页里所有"算一算"的逻辑都集中在这里。
/// 抽成纯函数是为了能直接在命令行跑断言，不需要起 UI 或模拟器。
enum PWPreviewMath {

    // MARK: - 分页

    /// 根据滚动偏移算当前是第几页。
    /// 用四舍五入而不是取整，滑过半页就算翻页，和系统的分页观感一致。
    static func pageIndex(contentOffsetX: CGFloat, pageWidth: CGFloat, itemCount: Int) -> Int {
        guard pageWidth > 0, itemCount > 0 else { return 0 }
        let raw = Int((contentOffsetX / pageWidth).rounded())
        return min(max(raw, 0), itemCount - 1)
    }

    /// 旋转屏幕后要回到原来的那一项，索引本身不变，但要做一次越界钳制。
    static func clampedIndex(_ index: Int, itemCount: Int) -> Int {
        guard itemCount > 0 else { return 0 }
        return min(max(index, 0), itemCount - 1)
    }

    /// 数据更新后当前页应该停在哪一项。
    /// 规则来自任务书步骤 19：
    /// - 当前项还在，保持不动；
    /// - 当前项被删了，优先让原来的"后一项"顶上来（也就是同一个下标）；
    /// - 原位置已经超出新数据范围，退到新的最后一项；
    /// - 新数据为空，返回 nil，调用方据此关闭预览。
    static func indexAfterUpdate(previousID: String?, previousIndex: Int, newIDs: [String]) -> Int? {
        guard !newIDs.isEmpty else { return nil }
        if let previousID, let index = newIDs.firstIndex(of: previousID) {
            return index
        }
        if previousIndex >= 0, previousIndex < newIDs.count {
            return previousIndex
        }
        return newIDs.count - 1
    }

    // MARK: - 缩放

    /// aspect-fit：图片完整放进容器时的大小，短边留黑边。
    static func aspectFitSize(imageSize: CGSize, in bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    /// 铺满容器需要的比例。超长图、超宽全景图这个值会明显大于 1。
    static func fillScale(imageSize: CGSize, in bounds: CGSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return 1 }
        return max(bounds.width / imageSize.width, bounds.height / imageSize.height)
    }

    /// 双击放大到多少倍：铺满所需比例和 2.5 倍取较大者，但不超过最大缩放。
    static func doubleTapZoomScale(imageSize: CGSize,
                                   in bounds: CGSize,
                                   maximumZoomScale: CGFloat) -> CGFloat {
        let fill = fillScale(imageSize: imageSize, in: bounds)
        return min(maximumZoomScale, max(2.5, fill))
    }

    /// 双击放大时以点击位置为中心，算出要缩放到的矩形。
    /// 返回值已经按内容尺寸做过钳制，避免缩放到图片外面露出大片空白。
    static func doubleTapZoomRect(tapPoint: CGPoint,
                                  zoomScale: CGFloat,
                                  bounds: CGSize,
                                  contentSize: CGSize) -> CGRect {
        guard zoomScale > 0 else { return CGRect(origin: .zero, size: bounds) }
        let width = bounds.width / zoomScale
        let height = bounds.height / zoomScale
        var x = tapPoint.x - width / 2
        var y = tapPoint.y - height / 2
        // 不能超出内容边界，否则会滚到图片外的空白区
        x = min(max(x, 0), max(contentSize.width - width, 0))
        y = min(max(y, 0), max(contentSize.height - height, 0))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    // MARK: - 高清升级

    /// 高清请求的目标像素尺寸：取资源原始像素，最长边不超过 4096。
    /// 直接要原图会吃掉几百 MB 内存，4096 已经够看清细节。
    static func highQualityTargetSize(pixelWidth: Int,
                                      pixelHeight: Int,
                                      maxSide: CGFloat = 4096) -> CGSize {
        let width = CGFloat(max(pixelWidth, 1))
        let height = CGFloat(max(pixelHeight, 1))
        let longest = max(width, height)
        guard longest > maxSide else { return CGSize(width: width, height: height) }
        let ratio = maxSide / longest
        return CGSize(width: (width * ratio).rounded(), height: (height * ratio).rounded())
    }
}
