import Photos
import UIKit

/// 预览页底部三件套：信息条、已选缩略图条、已选数量与完成按钮。
/// 已选数量为 0 时缩略图条整条收起，不占位置。
final class PWPreviewBottomBar: UIView {

    var onFinish: (() -> Void)?

    private(set) var thumbStrip: PWSelectedThumbStrip!

    private let infoLabel = UILabel()
    private let countLabel = UILabel()
    private let detailLabel = UILabel()
    private let finishButton = UIButton(type: .system)
    private let thumbContainer = UIView()
    private let textStack = UIStackView()

    private var thumbHeightConstraint: NSLayoutConstraint!

    init(imageManager: PHImageManager) {
        super.init(frame: .zero)
        thumbStrip = PWSelectedThumbStrip(imageManager: imageManager)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override class var layerClass: AnyClass { CAGradientLayer.self }

    // MARK: - 外部接口

    func updateInfo(_ text: String) {
        infoLabel.text = text
    }

    func updateSelection(count: Int, totalBytes: Int64, unknownSizeCount: Int) {
        countLabel.text = "已选 \(count) 项"

        if count == 0 {
            detailLabel.text = "点右上角圆圈选择"
        } else {
            var text = "共 \(PWMediaFormatters.byteText(totalBytes))"
            if unknownSizeCount > 0 {
                text += " · \(unknownSizeCount) 个大小未知"
            }
            detailLabel.text = text
        }

        // 产品确认：已完成 0 项时按钮置灰，必须先点圆圈选中
        finishButton.isEnabled = count > 0
        setThumbStripHidden(count == 0)
    }

    private func setThumbStripHidden(_ hidden: Bool) {
        let target: CGFloat = hidden ? 0 : 56
        guard thumbHeightConstraint.constant != target else { return }
        thumbHeightConstraint.constant = target
        thumbContainer.isHidden = hidden
    }

    // MARK: - 界面

    private func setupViews() {
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [
            UIColor.black.withAlphaComponent(0).cgColor,
            UIColor.black.withAlphaComponent(0.78).cgColor
        ]
        gradient.locations = [0, 1]

        infoLabel.textColor = .white
        infoLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        infoLabel.textAlignment = .center
        infoLabel.lineBreakMode = .byTruncatingMiddle
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        infoLabel.accessibilityLabel = "当前项目信息"
        addSubview(infoLabel)

        thumbContainer.backgroundColor = .clear
        thumbContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumbContainer)

        thumbStrip.translatesAutoresizingMaskIntoConstraints = false
        thumbContainer.addSubview(thumbStrip)

        countLabel.textColor = .white
        countLabel.font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: .semibold))
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.textColor = UIColor.white.withAlphaComponent(0.7)
        detailLabel.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12))
        detailLabel.adjustsFontForContentSizeCategory = true
        // 数量少的时候文案短，字号放大后会折行，这里放开行数让它自己长高，别裁掉
        detailLabel.numberOfLines = 0
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        // 数量与明细竖排成一个整体，底栏高度由这个整体撑开。
        // 之前把 countLabel 的下边单独钉死在安全区底部，detailLabel 接在它下面会被压成 0 高度，
        // 真机上就是完全看不到「共 xx MB」这一行。
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1
        textStack.addArrangedSubview(countLabel)
        textStack.addArrangedSubview(detailLabel)
        textStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textStack)

        var configuration = UIButton.Configuration.filled()
        configuration.title = "完成"
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .systemBlue
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 22, bottom: 9, trailing: 22)
        finishButton.configuration = configuration
        finishButton.isEnabled = false
        finishButton.translatesAutoresizingMaskIntoConstraints = false
        finishButton.addTarget(self, action: #selector(finishTapped), for: .touchUpInside)
        addSubview(finishButton)

        thumbHeightConstraint = thumbContainer.heightAnchor.constraint(equalToConstant: 0)
        thumbContainer.isHidden = true

        NSLayoutConstraint.activate([
            infoLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            infoLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            infoLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),

            thumbContainer.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 8),
            thumbContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            thumbContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            thumbHeightConstraint,

            thumbStrip.topAnchor.constraint(equalTo: thumbContainer.topAnchor),
            thumbStrip.leadingAnchor.constraint(equalTo: thumbContainer.leadingAnchor),
            thumbStrip.trailingAnchor.constraint(equalTo: thumbContainer.trailingAnchor),
            thumbStrip.bottomAnchor.constraint(equalTo: thumbContainer.bottomAnchor),

            textStack.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: 10),
            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            textStack.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: finishButton.leadingAnchor, constant: -12),

            finishButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            finishButton.centerYAnchor.constraint(equalTo: textStack.centerYAnchor)
        ])
    }

    @objc private func finishTapped() {
        onFinish?()
    }
}
