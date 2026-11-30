import UIKit

/// 单张图片的缩放容器。
/// 规格来自任务书 14.3：捏合 1–4 倍、双击放大/还原、缩小时居中、复用时复位。
final class PWZoomScrollView: UIScrollView, UIScrollViewDelegate {

    let imageView = UIImageView()

    /// 单击回调，由外部接到"切换工具栏"。必须等双击失败后才触发。
    var onSingleTap: (() -> Void)?
    /// 用户第一次放大到 1.5 倍以上时回调，用来触发一次高清升级。
    var onZoomBeyondThreshold: (() -> Void)?

    /// 超过这个倍数就认为用户想看清细节，值得请求一次高清图。
    private let upgradeThreshold: CGFloat = 1.5
    private var didTriggerUpgrade = false
    private var lastBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 是否处于最小缩放。下滑关闭手势要靠它判断"能不能关"。
    var isAtMinZoom: Bool {
        zoomScale <= minimumZoomScale + 0.01
    }

    // MARK: - 外部接口

    /// 设置图片。resetZoom 为 true 时同时复位缩放（复用到新图片时必须复位）。
    func setImage(_ image: UIImage, resetZoom: Bool) {
        imageView.image = image
        if resetZoom {
            setZoomScale(minimumZoomScale, animated: false)
            didTriggerUpgrade = false
        }
        layoutImage()
    }

    /// 页离开屏幕时清空，避免同时攥着好几张大图。
    func clearImage() {
        imageView.image = nil
        setZoomScale(minimumZoomScale, animated: false)
        contentSize = bounds.size
        didTriggerUpgrade = false
    }

    // MARK: - 搭建

    private func setup() {
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 4
        bouncesZoom = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear
        // 放大后拖动图片，不要把拖动误传给下面的翻页
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        // 关键：单击必须等双击失败，否则双击时会先触发隐藏工具栏
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
    }

    // MARK: - 布局

    override func layoutSubviews() {
        super.layoutSubviews()
        guard imageView.image != nil, bounds.size != lastBoundsSize else { return }
        // 屏幕旋转、分屏后容器尺寸变了，按新尺寸重新排一次，缩放回到 1 倍
        setZoomScale(minimumZoomScale, animated: false)
        layoutImage()
    }

    private func layoutImage() {
        guard let image = imageView.image, bounds.width > 0, bounds.height > 0 else { return }
        let fitted = PWPreviewMath.aspectFitSize(imageSize: image.size, in: bounds.size)
        guard fitted.width > 0, fitted.height > 0 else { return }

        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        lastBoundsSize = bounds.size
        centerImage()
    }

    /// 图片比容器小的时候居中，不然会贴在左上角。
    private func centerImage() {
        let offsetX = max((bounds.width - contentSize.width) / 2, 0)
        let offsetY = max((bounds.height - contentSize.height) / 2, 0)
        imageView.center = CGPoint(x: contentSize.width / 2 + offsetX,
                                   y: contentSize.height / 2 + offsetY)
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
        // 只触发一次高清升级，用户反复缩放不会重复请求
        if !didTriggerUpgrade, zoomScale > upgradeThreshold {
            didTriggerUpgrade = true
            onZoomBeyondThreshold?()
        }
    }

    // MARK: - 手势

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.01 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        guard let image = imageView.image else { return }
        let target = PWPreviewMath.doubleTapZoomScale(imageSize: image.size,
                                                    in: bounds.size,
                                                    maximumZoomScale: maximumZoomScale)
        guard target > minimumZoomScale else { return }

        // 用 imageView 坐标系取点，换算成缩放后的内容区域
        let point = gesture.location(in: imageView)
        let rect = PWPreviewMath.doubleTapZoomRect(tapPoint: point,
                                                 zoomScale: target,
                                                 bounds: bounds.size,
                                                 contentSize: imageView.bounds.size)
        zoom(to: rect, animated: true)
    }
}
