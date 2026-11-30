import UIKit

/// 居中的状态页，三处复用：空结果、权限被拒、未授权引导。
/// 内容全部用代码搭，避免 storyboard 和权限状态互相耦合。
final class PWStatusOverlayView: UIView {
    struct Action {
        let title: String
        let isPrimary: Bool
        let handler: () -> Void
    }

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let actionStack = UIStackView()
    private let contentStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(icon: String, title: String, message: String, actions: [Action]) {
        iconView.image = UIImage(systemName: icon)
        titleLabel.text = title
        messageLabel.text = message

        actionStack.arrangedSubviews.forEach { view in
            actionStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        for action in actions {
            var configuration = action.isPrimary ? UIButton.Configuration.filled() : UIButton.Configuration.bordered()
            configuration.title = action.title
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 18, bottom: 9, trailing: 18)
            if action.isPrimary {
                configuration.baseBackgroundColor = .systemBlue
            }
            let button = UIButton(configuration: configuration)
            button.addAction(UIAction { _ in action.handler() }, for: .touchUpInside)
            actionStack.addArrangedSubview(button)
        }
        actionStack.isHidden = actions.isEmpty
    }

    private func setupViews() {
        backgroundColor = .clear
        isHidden = true

        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = .secondaryLabel
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        actionStack.axis = .vertical
        actionStack.spacing = 10
        actionStack.alignment = .center

        contentStack.axis = .vertical
        contentStack.alignment = .center
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(iconView)
        contentStack.setCustomSpacing(12, after: iconView)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(messageLabel)
        contentStack.setCustomSpacing(18, after: messageLabel)
        contentStack.addArrangedSubview(actionStack)
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 46),
            iconView.heightAnchor.constraint(equalToConstant: 46),

            contentStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            contentStack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -20),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 420)
        ])
    }
}
