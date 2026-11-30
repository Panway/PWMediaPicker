import Photos
import UIKit

/// 网格里的一张缩略图卡片。
/// 布局：左上角视频时长（仅视频），右上角选中圆圈/序号，底部渐变遮罩上两行小字（时间、大小）。
///
/// 点击分工：右上角圆圈只切换选中，其余区域由 collectionView 的 didSelectItemAt 接管，用来进预览。
final class PWMediaPickerCell: UICollectionViewCell {
    static let reuseIdentifier = "PWMediaPickerCell"

    /// 格子的信息密度，按宽度切三档：
    /// - `full`：3 列及以下（≥108pt），完整日期带年份，时长徽标带播放图标
    /// - `compact`：4~5 列（72~108pt），日期省年份，徽标去掉图标
    /// - `narrow`：6 列及以上（<72pt），日期只剩月日，时长徽标整个隐藏——
    ///   46pt 的格子里「徽标 + 圆圈」至少需要 50pt，硬挤只会两边都看不清
    private enum LayoutStyle {
        case full
        case compact
        case narrow
    }

    /// 点右上角圆圈时回调，由控制器转给 PWSelectionStore。
    var onToggleSelect: (() -> Void)?

    private let imageView = UIImageView()
    private let gradientView = PWGradientView()
    private let dateLabel = UILabel()
    private let sizeLabel = UILabel()

    private let durationBadge = UIView()
    private let durationIconView = UIImageView()
    private let durationLabel = UILabel()
    private let liveBadge = UILabel()

    private let selectionButton = PWSelectionHitButton(type: .custom)
    private let selectionIndexLabel = UILabel()
    private let selectedOverlay = UIView()
    /// 供无障碍自定义操作读取当前状态
    private var currentSelectionIndex: Int?

    /// 记录当前展示的 asset，异步回调回来时用它防止 cell 复用导致图片错位。
    private var representedAssetID: String?
    /// 当前展示的创建时间，切换密度时要靠它重算日期文案。
    private var representedDate: Date?
    /// 当前项的媒体类型，决定两个徽标该不该显示（窄格里还要再藏一层）
    private var itemIsVideo = false
    private var itemIsLivePhoto = false
    /// 日期文案是按哪一档算的，nil 表示还没算过
    private var dateTextStyle: LayoutStyle?
    /// 当前生效的密度，nil 表示还没应用过任何一档
    private var layoutStyle: LayoutStyle?

    private var imageRequestID: PHImageRequestID = PHInvalidImageRequestID
    /// 记住发起请求的 manager，取消时要用同一个实例，不能换成 PHImageManager.default()
    private weak var imageRequestManager: PHImageManager?

    // 各档要动态改的约束，逐一持有
    private var durationBadgeHeightConstraint: NSLayoutConstraint!
    private var durationIconWidthConstraint: NSLayoutConstraint!
    private var durationLabelLeadingToIconConstraint: NSLayoutConstraint!
    private var durationLabelLeadingToBadgeConstraint: NSLayoutConstraint!
    private var selectionWidthConstraint: NSLayoutConstraint!
    private var selectionHeightConstraint: NSLayoutConstraint!
    private var selectionTopConstraint: NSLayoutConstraint!
    private var selectionTrailingConstraint: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部接口

    func configure(item: PWMediaItem, selectionIndex: Int?, imageManager: PHImageManager, displayScale: CGFloat) {
        representedAssetID = item.id

        // 日期文案取决于格子宽度（宽格子带年份、窄格子只留月日），换项时先作废缓存的档位标记
        representedDate = item.asset.creationDate
        itemIsVideo = item.isVideo
        itemIsLivePhoto = item.isLivePhoto
        dateTextStyle = nil
        updateDateTextIfNeeded()
        updateBadgeVisibility()
        sizeLabel.text = PWMediaFormatters.byteText(item.fileSize)

        durationLabel.text = PWMediaFormatters.durationText(item.duration)

        updateSelection(index: selectionIndex)
        isAccessibilityElement = true
        accessibilityLabel = PWMediaFormatters.accessibilityText(for: item)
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
        sizeLabel.text = PWMediaFormatters.byteText(bytes)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // 复用时必须取消上一个请求并清空图片，否则快速滚动会看到别人的缩略图
        if imageRequestID != PHInvalidImageRequestID {
            imageRequestManager?.cancelImageRequest(imageRequestID)
            imageRequestID = PHInvalidImageRequestID
        }
        representedAssetID = nil
        representedDate = nil
        dateTextStyle = nil
        imageView.image = nil
        accessibilityLabel = nil
        accessibilityValue = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 列数变了格子宽度就变，信息密度要跟着换档
        let width = contentView.bounds.width
        guard width > 0 else { return }
        let style = Self.style(for: width)
        guard style != layoutStyle else { return }
        layoutStyle = style
        applyLayoutMetrics(style)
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

        // 视觉上 22×22 的圆圈，热区靠 PWSelectionHitButton 向左下扩到 44×44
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

        durationBadgeHeightConstraint = durationBadge.heightAnchor.constraint(equalToConstant: 18)
        durationIconWidthConstraint = durationIconView.widthAnchor.constraint(equalToConstant: 8)
        // 时长文字的 leading 有两套：正常接在播放图标后面，紧凑排版直接贴徽标左边（图标宽度归零）
        durationLabelLeadingToIconConstraint = durationLabel.leadingAnchor.constraint(equalTo: durationIconView.trailingAnchor, constant: 3)
        durationLabelLeadingToBadgeConstraint = durationLabel.leadingAnchor.constraint(equalTo: durationBadge.leadingAnchor, constant: 5)
        selectionWidthConstraint = selectionButton.widthAnchor.constraint(equalToConstant: 22)
        selectionHeightConstraint = selectionButton.heightAnchor.constraint(equalToConstant: 22)
        selectionTopConstraint = selectionButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5)
        selectionTrailingConstraint = selectionButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -5)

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
            // 时长徽标无论如何都不许压到右上角圆圈上，宽度不够就让文字截断
            durationBadge.trailingAnchor.constraint(lessThanOrEqualTo: selectionButton.leadingAnchor, constant: -3),
            durationBadgeHeightConstraint,

            durationIconView.leadingAnchor.constraint(equalTo: durationBadge.leadingAnchor, constant: 5),
            durationIconView.centerYAnchor.constraint(equalTo: durationBadge.centerYAnchor),
            durationIconWidthConstraint,
            durationIconView.heightAnchor.constraint(equalToConstant: 9),

            durationLabelLeadingToIconConstraint,
            durationLabel.trailingAnchor.constraint(equalTo: durationBadge.trailingAnchor, constant: -5),
            durationLabel.centerYAnchor.constraint(equalTo: durationBadge.centerYAnchor),

            liveBadge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 5),
            liveBadge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            liveBadge.widthAnchor.constraint(equalToConstant: 32),
            liveBadge.heightAnchor.constraint(equalToConstant: 15),

            selectionTrailingConstraint,
            selectionTopConstraint,
            selectionWidthConstraint,
            selectionHeightConstraint,

            selectionIndexLabel.topAnchor.constraint(equalTo: selectionButton.topAnchor),
            selectionIndexLabel.leadingAnchor.constraint(equalTo: selectionButton.leadingAnchor),
            selectionIndexLabel.trailingAnchor.constraint(equalTo: selectionButton.trailingAnchor),
            selectionIndexLabel.bottomAnchor.constraint(equalTo: selectionButton.bottomAnchor)
        ])
    }

    /// 按宽度选信息密度档位。阈值是拿文字实际宽度倒推的：
    /// 「2026-11-30 13:08」10pt 等宽约 96pt，加左右各 6pt 内边距需要 108pt；
    /// 「11-30 13:08」9pt 约 60pt，加内边距需要 72pt。
    private static func style(for width: CGFloat) -> LayoutStyle {
        if width >= 108 { return .full }
        if width >= 72 { return .compact }
        return .narrow
    }

    /// 按档位统一切换字号、图标和圆圈尺寸。
    private func applyLayoutMetrics(_ style: LayoutStyle) {
        let isFull = style == .full
        let isCompact = style == .compact

        let textSize: CGFloat = isFull ? 10 : (isCompact ? 9 : 8)
        dateLabel.font = .monospacedDigitSystemFont(ofSize: textSize, weight: .regular)
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: textSize, weight: .semibold)

        // 时长徽标：只有宽格子带播放图标，窄格子整个隐藏
        durationBadgeHeightConstraint.constant = isFull ? 18 : 16
        durationBadge.layer.cornerRadius = isFull ? 4 : 3
        durationIconView.isHidden = !isFull
        durationIconWidthConstraint.constant = isFull ? 8 : 0
        durationLabelLeadingToIconConstraint.isActive = isFull
        durationLabelLeadingToBadgeConstraint.isActive = !isFull
        durationLabel.font = .monospacedDigitSystemFont(ofSize: isFull ? 10 : 9, weight: .semibold)

        // 选中圆圈：22 → 20，边距同步收紧，给右边留出更多宽度
        let diameter: CGFloat = isFull ? 22 : 20
        selectionWidthConstraint.constant = diameter
        selectionHeightConstraint.constant = diameter
        selectionButton.layer.cornerRadius = diameter / 2
        selectionTopConstraint.constant = isFull ? 5 : 4
        selectionTrailingConstraint.constant = isFull ? -5 : -4
        selectionIndexLabel.font = .systemFont(ofSize: isFull ? 11 : 10, weight: .semibold)

        // 字号和日期格式都变了，强制重算
        dateTextStyle = nil
        updateDateTextIfNeeded()
        updateBadgeVisibility()
    }

    /// 视频时长徽标、LIVE 徽标是否显示。窄格子里不显示，否则会和右上角圆圈抢位置。
    private func updateBadgeVisibility() {
        let isNarrow = layoutStyle == .narrow
        durationBadge.isHidden = !itemIsVideo || isNarrow
        liveBadge.isHidden = !itemIsLivePhoto || isNarrow
    }

    private func updateDateTextIfNeeded() {
        let style = layoutStyle ?? .full
        guard dateTextStyle != style else { return }
        dateTextStyle = style

        guard let date = representedDate else {
            dateLabel.text = "时间未知"
            return
        }
        switch style {
        case .full:
            dateLabel.text = PWMediaFormatters.dateText(for: date)
        case .compact:
            dateLabel.text = PWMediaFormatters.compactDateText(for: date)
        case .narrow:
            dateLabel.text = PWMediaFormatters.monthDayText(for: date)
        }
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

        // 按格子真实边长请求：每行 5 列时格子只有 76pt，按老的 100pt 下限请求会糊。
        // 首帧 bounds 还没算出来，先拿 100pt 兜底。
        let side = max(bounds.width, bounds.height)
        let pointSize = side > 1 ? side : 100
        let scale = displayScale > 0 ? displayScale : 2
        let targetSize = CGSize(width: pointSize * scale, height: pointSize * scale)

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
private final class PWSelectionHitButton: UIButton {
    private let hitInset: CGFloat = 22

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: UIEdgeInsets(top: 0, left: -hitInset, bottom: -hitInset, right: 0)).contains(point)
    }
}

/// 底部渐变遮罩，用独立的 layer，避免手写 CAGradientLayer 的 frame 同步。
private final class PWGradientView: UIView {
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
