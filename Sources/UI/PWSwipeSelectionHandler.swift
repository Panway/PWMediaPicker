import UIKit

protocol PWSwipeSelectionHandlerDelegate: AnyObject {
    /// 手势开始时查询起点单元格是否已选，用来决定这一整段是"选中"还是"取消选中"。
    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, isSelectedAt index: Int) -> Bool
    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, didBeginAt index: Int)
    /// 每次都给出完整的 anchor...current 区间，由外部统一应用选择模式，避免快速滑动漏选。
    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, didUpdateRange range: ClosedRange<Int>, selecting: Bool)
    func swipeSelectionHandlerDidEnd(_ handler: PWSwipeSelectionHandler)
}

/// 横向滑动多选。
/// 实现要点：只在横向起手时接管手势，纵向滑动仍然交给 collectionView 自己滚动；
/// 手指靠近上下边缘时用 CADisplayLink 持续滚动，滚动过程中按手指位置重新计算选中区间。
final class PWSwipeSelectionHandler: NSObject, UIGestureRecognizerDelegate {
    weak var delegate: PWSwipeSelectionHandlerDelegate?

    private weak var collectionView: UICollectionView?
    private lazy var panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))

    private var anchorIndex: Int?
    private var lastRange: ClosedRange<Int>?
    private var selectMode = true
    private var isActive = false

    private var autoScrollDisplayLink: CADisplayLink?
    private var autoScrollSpeed: CGFloat = 0

    /// 边缘自动滚动的触发范围，单位 pt。
    private let autoScrollEdge: CGFloat = 60
    /// 每帧最多滚多少 pt，太大容易头晕，太小滑不动。
    private let maxAutoScrollSpeed: CGFloat = 9

    init(collectionView: UICollectionView) {
        self.collectionView = collectionView
        super.init()
        panGesture.delegate = self
        panGesture.maximumNumberOfTouches = 1
        collectionView.addGestureRecognizer(panGesture)
        // 让列表滚动等它先判定：横向被多选接管，纵向它立刻失败，滚动几乎无延迟
        collectionView.panGestureRecognizer.require(toFail: panGesture)
    }

    deinit {
        stopAutoScroll()
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGesture,
              let collectionView,
              let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return false
        }

        // 必须从某个单元格上起手；点在空白区域不进入多选
        let point = pan.location(in: collectionView)
        guard collectionView.indexPathForItem(at: point) != nil else { return false }

        let velocity = pan.velocity(in: collectionView)
        // 横向分量必须大于纵向，否则交还给列表滚动
        return abs(velocity.x) > abs(velocity.y)
    }

    // MARK: - 手势处理

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let collectionView else { return }

        switch gesture.state {
        case .began:
            let point = gesture.location(in: collectionView)
            guard let indexPath = collectionView.indexPathForItem(at: point) else { return }

            anchorIndex = indexPath.item
            selectMode = !(delegate?.swipeSelectionHandler(self, isSelectedAt: indexPath.item) ?? false)
            lastRange = indexPath.item...indexPath.item
            isActive = true

            delegate?.swipeSelectionHandler(self, didBeginAt: indexPath.item)
            delegate?.swipeSelectionHandler(self, didUpdateRange: indexPath.item...indexPath.item, selecting: selectMode)
            updateAutoScroll(for: gesture)

        case .changed:
            updateSelection(for: gesture)
            updateAutoScroll(for: gesture)

        case .ended, .cancelled, .failed:
            endGesture()

        default:
            break
        }
    }

    private func updateSelection(for gesture: UIPanGestureRecognizer) {
        guard let anchor = anchorIndex,
              let current = index(at: gesture.location(in: collectionView)) else {
            return
        }
        let range = min(anchor, current)...max(anchor, current)
        guard range != lastRange else { return }
        lastRange = range
        delegate?.swipeSelectionHandler(self, didUpdateRange: range, selecting: selectMode)
    }

    private func endGesture() {
        stopAutoScroll()
        guard isActive else { return }
        isActive = false
        anchorIndex = nil
        lastRange = nil
        delegate?.swipeSelectionHandlerDidEnd(self)
    }

    // MARK: - 边缘自动滚动

    private func updateAutoScroll(for gesture: UIPanGestureRecognizer) {
        guard let collectionView else { return }
        let point = gesture.location(in: collectionView)
        let visibleTop = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        let visibleBottom = collectionView.contentOffset.y + collectionView.bounds.height - collectionView.adjustedContentInset.bottom

        var speed: CGFloat = 0
        if point.y < visibleTop + autoScrollEdge {
            // 越靠近上边缘滚得越快，线性映射到 maxAutoScrollSpeed
            let intensity = min(1, (visibleTop + autoScrollEdge - point.y) / autoScrollEdge)
            speed = -intensity * maxAutoScrollSpeed
        } else if point.y > visibleBottom - autoScrollEdge {
            let intensity = min(1, (point.y - (visibleBottom - autoScrollEdge)) / autoScrollEdge)
            speed = intensity * maxAutoScrollSpeed
        }

        autoScrollSpeed = speed
        if speed == 0 {
            stopAutoScroll()
        } else {
            startAutoScroll()
        }
    }

    private func startAutoScroll() {
        guard autoScrollDisplayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(autoScrollTick))
        link.add(to: .main, forMode: .common)
        autoScrollDisplayLink = link
    }

    private func stopAutoScroll() {
        autoScrollDisplayLink?.invalidate()
        autoScrollDisplayLink = nil
        autoScrollSpeed = 0
    }

    @objc private func autoScrollTick() {
        guard let collectionView, autoScrollSpeed != 0 else { return }

        let minOffset = -collectionView.adjustedContentInset.top
        let maxOffset = max(minOffset,
                            collectionView.contentSize.height - collectionView.bounds.height + collectionView.adjustedContentInset.bottom)
        let target = min(max(collectionView.contentOffset.y + autoScrollSpeed, minOffset), maxOffset)
        guard target != collectionView.contentOffset.y else { return }
        collectionView.contentOffset.y = target

        // 内容滚了但手指没动，必须按新位置重新计算区间，否则边缘会漏选
        guard isActive,
              let anchor = anchorIndex,
              let current = index(at: panGesture.location(in: collectionView)) else {
            return
        }
        let range = min(anchor, current)...max(anchor, current)
        guard range != lastRange else { return }
        lastRange = range
        delegate?.swipeSelectionHandler(self, didUpdateRange: range, selecting: selectMode)
    }

    /// 手指移到列表外时 indexPathForItem 会返回 nil，这里按位置兜底。
    /// 注意判断顺序：先看是不是真的滑出了可视区上下边界，再看是否横向越界。
    /// 反过来的话，手指在同一行横向滑出格子右边会被当成"滑到列表末尾"，一下选到底。
    private func index(at point: CGPoint?) -> Int? {
        guard let collectionView, let point else { return nil }
        let count = collectionView.numberOfItems(inSection: 0)
        guard count > 0 else { return nil }

        let visibleTop = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        let visibleBottom = visibleTop + collectionView.bounds.height
            - collectionView.adjustedContentInset.top
            - collectionView.adjustedContentInset.bottom

        // 滑出可视区上方或下方：钳到首尾，剩下的交给自动滚动把列表带过去
        if point.y < visibleTop { return 0 }
        if point.y > visibleBottom { return count - 1 }

        // 还在可视区内，只把横坐标钳回列表宽度，这样能取到同一行最近的单元格
        let maxX = max(0, collectionView.bounds.width - 1)
        let clampedX = min(max(point.x, 0), maxX)
        if let indexPath = collectionView.indexPathForItem(at: CGPoint(x: clampedX, y: point.y)) {
            return min(indexPath.item, count - 1)
        }

        // 落在行与行之间的空隙里，保持原状，不要乱跳
        return nil
    }
}
