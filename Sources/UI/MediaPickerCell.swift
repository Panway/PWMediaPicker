import Photos
import UIKit

/// 网格里的一张缩略图卡片。
/// 布局：左上角视频时长（仅视频），右上角选中圆圈/序号，底部渐变遮罩上两行小字（时间、大小）。
///
/// 点击分工：右上角圆圈只切换选中，其余区域由 collectionView 的 didSelectItemAt 接管，用来进预览。
final class MediaPickerCell: UICollectionViewCell {
    static let reuseIdentifier = "MediaPickerCell"

    /// 点右上角圆圈时回调，由控制器转给 SelectionStore。
    var onToggleSelect: (() -> Void)?

    private let imageView = UIImageView()
    private let gradientView = GradientView()
    private let dateLabel = UILabel()
    private let sizeLabel = UILabel()

    private let durationBadge = UIView()
    private let durationIconView = UIImageView()
    private let durationLabel = UILabel()
    private let liveBadge = UILabel()

    private let selectionButton = SelectionHitButton(type: .custom)
    private let selectionIndexLabel = UILabel()
    private let selectedOverlay = UIView()
    /// 供无障碍自定义操作读取当前状态
    private var currentSelectionIndex: Int?

    /// 记录当前展示的 asset，异步回调回来时用它防止 cell 复用导致图片错位。
    private var representedAssetID: String?
    private var imageRequestID: PHImageRequestID = PHInvalidImageRequestID
    /// 记住发起请求的 manager，取消时要用同一个实例，不能换成 PHImageManager.default()
    private weak var imageRequestManager: PHImageManager?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部接口

    func configure(item: MediaItem, selectionIndex: Int?, imageManager: PHImageManager, displayScale: CGFloat) {
        representedAssetID = item.id

        // 没有拍摄时间的资源显示"时间未知"，不要显示 0001-01-01
        dateLabel.text = item.asset.creationDate == nil ? "时间未知" : MediaFormatters.dateText(for: item.creationDate)
        sizeLabel.text = MediaFormatters.byteText(item.fileSize)

        durationBadge.isHidden = !item.isVideo
        durationLabel.text = MediaFormatters.durationText(item.duration)
        liveBadge.isHidden = !item.isLivePhoto

        updateSelection(index: selectionIndex)
        isAccessibilityElement = true
        accessibilityLabel = MediaFormatters.accessibilityText(for: item)
        accessibilityTraits = .button

        loadThumbnail(for: item.asset, imageManager: imageManager, displayScale: displayScale)
    }

    /// 只更新选中样式，不重新请求缩略图。滑动多选时每秒会调用很多次，必须够轻。
    func updateSelection(index: Int?) {
        currentSelectionIndex = index

        if let index {
            selectedOverlay.isHidden = false
            selectionButton.backgroundColor = .systemBlue
            selectionButton.layer.borderWidth = 0
            selectionIndexLabel.isHidden = false
            selectionIndexLabel.text = "\(index)"
            selectionButton.accessibilityLabel = "取消选中，第 \(index) 项"
            accessibilityValue = "已选中，第 \(index) 个"
        } else {
            selectedOverlay.isHidden = true
            selectionButton.backgroundColor = UIColor.black.withAlphaComponent(0.25)
            selectionButton.layer.borderWidth = 1.5
            selectionIndexLabel.isHidden = true
            selectionIndexLabel.text = nil
            selectionButton.accessibilityLabel = "选中"
            accessibilityValue = nil
        }
    }

    /// 后台补算出文件大小后，只改文字，不动图片。
    func updateFileSize(_ bytes: Int64?) {
        sizeLabel.text = MediaFormatters.byteText(bytes)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // 复用时必须取消上一个请求并清空图片，否则快速滚动会看到别人的缩略图
        if imageRequestID != PHInvalidImageRequestID {
            imageRequestManager?.cancelImageRequest(imageRequestID)
            imageRequestID = PHInvalidImageRequestID
        }
        representedAssetID = nil
        imageView.image = nil
        accessibilityLabel = nil
        accessibilityValue = nil
    }

    // MARK: - 私有实现

    private func setupViews() {
        contentView.clipsToBounds = true
        contentView.backgroundColor = .secondarySystemBackground

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)

        gradientView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(gradientView)

        selectedOverlay.backgroundColor = UIColor.white.withAlphaComponent(0.2)
        selectedOverlay.isHidden = true
        selectedOverlay.isUserInteractionEnabled = false
        selectedOverlay.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(selectedOverlay)

        configureLabel(dateLabel, font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular))
        configureLabel(sizeLabel, font: .monospacedDigitSystemFont(ofSize: 10, weight: .semibold))
        contentView.addSubview(dateLabel)
        contentView.addSubview(sizeLabel)

        durationBadge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        durationBadge.layer.cornerRadius = 4
        durationBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(durationBadge)

        durationIconView.image = UIImage(systemName: "play.fill")
        durationIconView.tintColor = .white
        durationIconView.contentMode = .scaleAspectFit
        durationIconView.translatesAutoresizingMaskIntoConstraints = false
        durationBadge.addSubview(durationIconView)

        durationLabel.textColor = .white
        durationLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        durationBadge.addSubview(durationLabel)

        liveBadge.text = "LIVE"
        liveBadge.textColor = .white
        liveBadge.font = .systemFont(ofSize: 8, weight: .bold)
        liveBadge.textAlignment = .center
        liveBadge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        liveBadge.layer.cornerRadius = 3
        liveBadge.clipsToBounds = true
        liveBadge.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(liveBadge)

        // 视觉上 22×22 的圆圈，热区靠 SelectionHitButton 向左下扩到 44×44
        selectionButton.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        selectionButton.layer.cornerRadius = 11
        selectionButton.layer.borderColor = UIColor.white.withAlphaComponent(0.95).cgColor
        selectionButton.layer.borderWidth = 1.5
        selectionButton.translatesAutoresizingMaskIntoConstraints = false
        selectionButton.addTarget(self, action: #selector(selectionTapped), for: .touchUpInside)
        contentView.addSubview(selectionButton)

        selectionIndexLabel.textColor = .white
        selectionIndexLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        selectionIndexLabel.textAlignment = .center
        selectionIndexLabel.isHidden = true
        selectionIndexLabel.isUserInteractionEnabled = false
        selectionIndexLabel.translatesAutoresizingMaskIntoConstraints = false
        selectionButton.addSubview(selectionIndexLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            gradientView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            gradientView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            gradientView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            gradientView.heightAnchor.constraint(equalToConstant: 44),

            selectedOverlay.topAnchor.constraint(equalTo: contentView.topAnchor),
            selectedOverlay.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            selectedOverlay.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            selectedOverlay.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            sizeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6),
            sizeLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -6),
            sizeLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),

            dateLabel.leadingAnchor.constraint(equalTo: sizeLabel.leadingAnchor),
            dateLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -6),
            dateLabel.bottomAnchor.constraint(equalTo: sizeLabel.topAnchor, constant: -1),

            durationBadge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 5),
            durationBadge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            durationBadge.heightAnchor.constraint(equalToConstant: 18),

            durationIconView.leadingAnchor.constraint(equalTo: durationBadge.leadingAnchor, constant: 5),
            durationIconView.centerYAnchor.constraint(equalTo: durationBadge.centerYAnchor),
            durationIconView.widthAnchor.constraint(equalToConstant: 8),
            durationIconView.heightAnchor.constraint(equalToConstant: 9),

            durationLabel.leadingAnchor.constraint(equalTo: durationIconView.trailingAnchor, constant: 3),
            durationLabel.trailingAnchor.constraint(equalTo: durationBadge.trailingAnchor, constant: -5),
            durationLabel.centerYAnchor.constraint(equalTo: durationBadge.centerYAnchor),

            liveBadge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 5),
            liveBadge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            liveBadge.widthAnchor.constraint(equalToConstant: 32),
            liveBadge.heightAnchor.constraint(equalToConstant: 15),

            selectionButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -5),
            selectionButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            selectionButton.widthAnchor.constraint(equalToConstant: 22),
            selectionButton.heightAnchor.constraint(equalToConstant: 22),

            selectionIndexLabel.topAnchor.constraint(equalTo: selectionButton.topAnchor),
            selectionIndexLabel.leadingAnchor.constraint(equalTo: selectionButton.leadingAnchor),
            selectionIndexLabel.trailingAnchor.constraint(equalTo: selectionButton.trailingAnchor),
            selectionIndexLabel.bottomAnchor.constraint(equalTo: selectionButton.bottomAnchor)
        ])
    }

    private func configureLabel(_ label: UILabel, font: UIFont) {
        label.textColor = .white
        label.font = font
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.35
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.layer.shadowRadius = 1
    }

    @objc private func selectionTapped() {
        onToggleSelect?()
    }

    /// cell 整体是一个可访问元素（双击等于进预览），VoiceOver 用户没法直接摸到那个圆圈，
    /// 所以把"选中/取消选中"放进自定义操作里，用转子手势触发。
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            let title = currentSelectionIndex == nil ? "选中" : "取消选中"
            return [UIAccessibilityCustomAction(name: title) { [weak self] _ in
                self?.onToggleSelect?()
                return true
            }]
        }
        set { }
    }

    private func loadThumbnail(for asset: PHAsset, imageManager: PHImageManager, displayScale: CGFloat) {
        if imageRequestID != PHInvalidImageRequestID {
            imageManager.cancelImageRequest(imageRequestID)
            imageRequestID = PHInvalidImageRequestID
        }
        imageRequestManager = imageManager

        let side = max(bounds.width, bounds.height, 100)
        let scale = displayScale > 0 ? displayScale : 2
        let targetSize = CGSize(width: side * scale, height: side * scale)

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        imageRequestID = imageManager.requestImage(for: asset,
                                                  targetSize: targetSize,
                                                  contentMode: .aspectFill,
                                                  options: options) { [weak self] image, _ in
            // 关键防错位判断：cell 已经复用到别的资源，这次回调直接丢掉
            guard let self, let image, self.representedAssetID == asset.localIdentifier else { return }
            self.imageView.image = image
        }
    }
}

/// 视觉只有 22×22，但热区向左、向下各扩 22pt，手指更容易点中。
/// 不向上和向右扩，是为了不盖住相邻格子、也不压到底部的时间/大小文字。
private final class SelectionHitButton: UIButton {
    private let hitInset: CGFloat = 22

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: UIEdgeInsets(top: 0, left: -hitInset, bottom: -hitInset, right: 0)).contains(point)
    }
}

/// 底部渐变遮罩，用独立的 layer，避免手写 CAGradientLayer 的 frame 同步。
private final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [
            UIColor.black.withAlphaComponent(0).cgColor,
            UIColor.black.withAlphaComponent(0.72).cgColor
        ]
        gradient.locations = [0, 1]
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
