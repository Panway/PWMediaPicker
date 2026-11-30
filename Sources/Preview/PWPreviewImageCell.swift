import Photos
import UIKit

/// 预览里的一页图片。
/// 加载分两步：先出占位图（避免黑屏），再换成屏幕尺寸的大图；用户放大到 1.5 倍以上再升一次高清。
final class PWPreviewImageCell: UICollectionViewCell {
    static let reuseIdentifier = "PWPreviewImageCell"

    /// 单击页面，交给控制器切换工具栏。
    var onSingleTap: (() -> Void)?

    private let zoomScrollView = PWZoomScrollView()
    private let progressTrackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private let retryButton = UIButton(type: .system)
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)

    private var item: PWMediaItem?
    private var loader: PWPreviewImageLoader?
    /// 记住传进来的 manager，重试时要复用同一个，否则缓存白建
    private weak var imageManager: PHImageManager?
    private var representedID: String?
    /// 首次布局完成后再发请求，这样拿到的 bounds 是准确的
    private var needsInitialLayout = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部接口

    func configure(item: PWMediaItem, imageManager: PHImageManager) {
        self.item = item
        self.imageManager = imageManager
        representedID = item.id
        needsInitialLayout = true
        retryButton.isHidden = true
        loadingIndicator.stopAnimating()
        setProgress(nil)
        zoomScrollView.clearImage()

        if loader == nil || loader?.requestedID != item.id {
            loader = PWPreviewImageLoader(imageManager: imageManager)
        }
        setNeedsLayout()
    }

    /// 页离开屏幕时调用：取消请求并清空图片，控制在内存里的大图数量。
    func cancelLoading() {
        loader?.cancel()
        zoomScrollView.clearImage()
        setProgress(nil)
        loadingIndicator.stopAnimating()
    }

    /// 重新上屏时调用。
    ///
    /// `didEndDisplaying` 会把图片清掉以控制内存，但 cell 再次上屏时
    /// UICollectionView 可能直接复用原对象、不再回调 `cellForItemAt`，
    /// 也就是不会再走 `configure`。这时候必须在这里补一次加载，否则整页黑屏。
    func reloadIfNeeded() {
        // 有图不用重载；needsInitialLayout 为 true 说明 configure 刚设过、马上会加载
        guard zoomScrollView.imageView.image == nil, !needsInitialLayout else { return }
        needsInitialLayout = true
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelLoading()
        item = nil
        representedID = nil
        onSingleTap = nil
        retryButton.isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        // 进度环跟随尺寸变化重新定圆心
        layoutProgressLayers()

        guard needsInitialLayout, bounds.width > 1, let item else { return }
        needsInitialLayout = false
        startLoading(item: item)
    }

    // MARK: - 加载

    private func startLoading(item: PWMediaItem) {
        guard let loader else { return }
        retryButton.isHidden = true

        let scale = window?.screen.scale ?? UIScreen.main.scale
        let target = CGSize(width: bounds.width * scale, height: bounds.height * scale)

        zoomScrollView.onZoomBeyondThreshold = { [weak self] in
            guard let self, let current = self.item else { return }
            self.loader?.upgradeToHighQuality(asset: current.asset, id: current.id) { [weak self] result in
                guard let self, let image = result.image, self.representedID == current.id else { return }
                // 高清图替换进来时不重置缩放，用户还在看细节
                self.zoomScrollView.setImage(image, resetZoom: false)
            }
        }
        zoomScrollView.onSingleTap = { [weak self] in
            self?.onSingleTap?()
        }

        loader.load(asset: item.asset,
                    id: item.id,
                    targetSize: target,
                    onProgress: { [weak self] progress in
                        guard let self, self.representedID == item.id else { return }
                        self.loadingIndicator.stopAnimating()
                        self.setProgress(progress)
                    },
                    onResult: { [weak self] result in
                        self?.handle(result: result, item: item)
                    })
    }

    private func handle(result: PWPreviewImageLoader.Result, item: PWMediaItem) {
        // 关键防错位：回调回来时这一页可能已经换成别的资源了
        guard representedID == item.id else { return }

        if let image = result.image {
            // 占位图先到也不要重置缩放，只有真正换页才复位
            zoomScrollView.setImage(image, resetZoom: zoomScrollView.imageView.image == nil)
            if result.isDegraded {
                // 低清版已出图，继续等正式版，期间不显示转圈
                loadingIndicator.stopAnimating()
            } else {
                setProgress(nil)
                loadingIndicator.stopAnimating()
            }
            retryButton.isHidden = true
            return
        }

        if result.error != nil {
            setProgress(nil)
            loadingIndicator.stopAnimating()
            retryButton.isHidden = false
            // 失败后允许再次升级高清，重试才有意义
            loader?.resetQualityFlag()
        }
    }

    @objc private func retryTapped() {
        guard let item, let imageManager else { return }
        retryButton.isHidden = true
        setProgress(0)
        // 重新建一个 loader，走完整的加载流程；manager 沿用同一个，缩略图缓存还能用上
        loader = PWPreviewImageLoader(imageManager: imageManager)
        startLoading(item: item)
    }

    // MARK: - 界面

    private func setupViews() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        zoomScrollView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(zoomScrollView)

        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(loadingIndicator)

        var configuration = UIButton.Configuration.plain()
        configuration.title = "加载失败，点击重试"
        configuration.baseForegroundColor = .white
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 14, weight: .medium)
            return out
        }
        retryButton.configuration = configuration
        retryButton.isHidden = true
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        contentView.addSubview(retryButton)

        for layer in [progressTrackLayer, progressLayer] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineWidth = 2.5
            layer.lineCap = .round
            layer.isHidden = true
            contentView.layer.addSublayer(layer)
        }
        progressTrackLayer.strokeColor = UIColor.white.withAlphaComponent(0.25).cgColor
        progressLayer.strokeColor = UIColor.white.cgColor
        progressLayer.strokeEnd = 0
        // 从 12 点方向开始画
        progressLayer.transform = CATransform3DMakeRotation(-CGFloat.pi / 2, 0, 0, 1)

        NSLayoutConstraint.activate([
            zoomScrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            zoomScrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            zoomScrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            zoomScrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            retryButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])

        // 无障碍：这一页是一张图片，双击进入缩放
        isAccessibilityElement = false
        zoomScrollView.imageView.isAccessibilityElement = true
        zoomScrollView.imageView.accessibilityTraits = .image
    }

    private func layoutProgressLayers() {
        guard bounds.width > 0 else { return }
        let radius: CGFloat = 20
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let path = UIBezierPath(arcCenter: center,
                                radius: radius,
                                startAngle: 0,
                                endAngle: .pi * 2,
                                clockwise: true).cgPath
        progressTrackLayer.path = path
        progressTrackLayer.frame = bounds
        progressLayer.path = path
        progressLayer.frame = bounds
    }

    /// progress 为 nil 表示隐藏进度环。
    private func setProgress(_ progress: Double?) {
        guard let progress else {
            progressTrackLayer.isHidden = true
            progressLayer.isHidden = true
            return
        }
        progressTrackLayer.isHidden = false
        progressLayer.isHidden = false
        progressLayer.strokeEnd = CGFloat(min(max(progress, 0), 1))
        // 很早期的进度还没拿到，用转圈占位更直观
        if progress <= 0.01 {
            loadingIndicator.startAnimating()
        }
    }
}
