import UIKit

/// 底部已选栏：左边数量 + 总大小，右边"完成"。
final class SelectionBarView: UIView {
    var onDone: (() -> Void)?

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let separator = UIView()
    private let countLabel = UILabel()
    private let detailLabel = UILabel()
    private let doneButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(count: Int, totalBytes: Int64, unknownSizeCount: Int) {
        countLabel.text = "已选 \(count) 项"

        if count == 0 {
            detailLabel.text = "点选，或按住横向滑动连续多选"
        } else {
            var detail = "共 \(MediaFormatters.byteText(totalBytes))"
            if unknownSizeCount > 0 {
                detail += " · \(unknownSizeCount) 个大小未知"
            }
            detailLabel.text = detail
        }
        doneButton.isEnabled = count > 0
    }

    private func setupViews() {
        backgroundColor = .clear
        blurView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blurView)

        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)

        countLabel.textColor = .label
        countLabel.text = "已选 0 项"
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: .semibold))
        detailLabel.textColor = .secondaryLabel
        detailLabel.text = "点选，或按住横向滑动连续多选"
        // 字号放大后一行放不下就折行，不要把文字截掉
        detailLabel.numberOfLines = 0
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.font = UIFontMetrics(forTextStyle: .caption1)
            .scaledFont(for: .systemFont(ofSize: 12))

        let textStack = UIStackView(arrangedSubviews: [countLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        var configuration = UIButton.Configuration.filled()
        configuration.title = "完成"
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .systemBlue
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 22, bottom: 9, trailing: 22)
        doneButton.configuration = configuration
        doneButton.isEnabled = false
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)

        addSubview(textStack)
        addSubview(doneButton)

        NSLayoutConstraint.activate([
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),

            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),

            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            textStack.centerYAnchor.constraint(equalTo: doneButton.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: doneButton.leadingAnchor, constant: -12),

            doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            doneButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            doneButton.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
    }

    @objc private func doneTapped() {
        onDone?()
    }
}
