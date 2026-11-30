import UIKit

/// 预览页顶部栏：返回、页码、右上角选中圆圈。
/// 不用 UINavigationBar 是故意的，自己画才能做渐变底色和跟着工具栏一起隐藏。
final class PWPreviewTopBar: UIView {

    var onBack: (() -> Void)?
    var onToggleSelection: (() -> Void)?

    private let backButton = UIButton(type: .system)
    private let pageLabel = UILabel()
    private let selectionButton = UIButton(type: .custom)
    private let selectionCircle = UIView()
    private let selectionIndexLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override class var layerClass: AnyClass { CAGradientLayer.self }

    // MARK: - 外部接口

    func update(pageText: String, isSelected: Bool, order: Int?) {
        pageLabel.text = pageText

        if isSelected {
            selectionCircle.backgroundColor = .systemBlue
            selectionCircle.layer.borderWidth = 0
            selectionIndexLabel.isHidden = false
            selectionIndexLabel.text = order.map { "\($0)" }
            selectionButton.accessibilityLabel = order.map { "已选中，第 \($0) 项，轻点取消" } ?? "已选中，轻点取消"
        } else {
            selectionCircle.backgroundColor = UIColor.black.withAlphaComponent(0.25)
            selectionCircle.layer.borderWidth = 1.5
            selectionIndexLabel.isHidden = true
            selectionIndexLabel.text = nil
            selectionButton.accessibilityLabel = "未选中，轻点选中"
        }
    }

    // MARK: - 界面

    private func setupViews() {
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [
            UIColor.black.withAlphaComponent(0.55).cgColor,
            UIColor.black.withAlphaComponent(0).cgColor
        ]
        gradient.locations = [0, 1]

        backButton.setImage(UIImage(systemName: "chevron.left",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)),
                            for: .normal)
        backButton.tintColor = .white
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        backButton.accessibilityLabel = "返回"
        addSubview(backButton)

        pageLabel.textColor = .white
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        pageLabel.textAlignment = .center
        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pageLabel)

        selectionButton.translatesAutoresizingMaskIntoConstraints = false
        selectionButton.addTarget(self, action: #selector(selectionTapped), for: .touchUpInside)
        addSubview(selectionButton)

        selectionCircle.isUserInteractionEnabled = false
        selectionCircle.layer.cornerRadius = 11
        selectionCircle.layer.borderColor = UIColor.white.withAlphaComponent(0.95).cgColor
        selectionCircle.layer.borderWidth = 1.5
        selectionCircle.translatesAutoresizingMaskIntoConstraints = false
        selectionButton.addSubview(selectionCircle)

        selectionIndexLabel.textColor = .white
        selectionIndexLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        selectionIndexLabel.textAlignment = .center
        selectionIndexLabel.isHidden = true
        selectionIndexLabel.translatesAutoresizingMaskIntoConstraints = false
        selectionCircle.addSubview(selectionIndexLabel)

        NSLayoutConstraint.activate([
            // 热区 44×44，视觉圆圈只有 22
            backButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            backButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44),

            pageLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            pageLabel.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),

            selectionButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionButton.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
            selectionButton.widthAnchor.constraint(equalToConstant: 44),
            selectionButton.heightAnchor.constraint(equalToConstant: 44),

            selectionCircle.centerXAnchor.constraint(equalTo: selectionButton.centerXAnchor),
            selectionCircle.centerYAnchor.constraint(equalTo: selectionButton.centerYAnchor),
            selectionCircle.widthAnchor.constraint(equalToConstant: 22),
            selectionCircle.heightAnchor.constraint(equalToConstant: 22),

            selectionIndexLabel.topAnchor.constraint(equalTo: selectionCircle.topAnchor),
            selectionIndexLabel.leadingAnchor.constraint(equalTo: selectionCircle.leadingAnchor),
            selectionIndexLabel.trailingAnchor.constraint(equalTo: selectionCircle.trailingAnchor),
            selectionIndexLabel.bottomAnchor.constraint(equalTo: selectionCircle.bottomAnchor)
        ])
    }

    @objc private func backTapped() {
        onBack?()
    }

    @objc private func selectionTapped() {
        onToggleSelection?()
    }
}
