import UIKit

/// 没有导航栏时自带的顶部工具条。
///
/// 选择器有两种接法：包一层 `UINavigationController`（push 或 present 都行），
/// 或者直接 `present(picker, animated:)`。后者没有导航栏，系统不会显示
/// `navigationItem` 里的按钮，页面就没有入口可以取消、筛选、排序。
/// 这个条只在「没有可用导航栏」时出现，布局和系统导航栏保持一致：
/// 左边「取消」、中间标题、右边「排序 / 筛选」。
final class PWMediaPickerTopBar: UIView {

    /// 和系统导航栏一致的高度，紧凑高度也按这个来（本组件不做大标题）。
    static let preferredHeight: CGFloat = 44

    var onCancel: (() -> Void)?
    var onFilter: (() -> Void)?

    private let cancelButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let sortButton = UIButton(type: .system)
    private let filterButton = UIButton(type: .system)
    private let separatorView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        setupSubviews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 外部调用

    func setTitle(_ text: String) {
        titleLabel.text = text
        titleLabel.accessibilityLabel = text
    }

    /// 排序菜单是静态的，改完排序要重新生成再传进来，打勾状态才会跟着变。
    func updateSortMenu(_ menu: UIMenu) {
        sortButton.menu = menu
        sortButton.showsMenuAsPrimaryAction = true
    }

    func updateFilterState(isActive: Bool) {
        let iconName = isActive
            ? "line.3.horizontal.decrease.circle.fill"
            : "line.3.horizontal.decrease.circle"
        filterButton.setImage(UIImage(systemName: iconName), for: .normal)
        filterButton.accessibilityLabel = isActive ? "筛选（已生效）" : "筛选"
    }

    /// 没有相册权限时排序、筛选都点不动，和导航栏按钮的状态保持一致。
    func setControlsEnabled(_ enabled: Bool) {
        sortButton.isEnabled = enabled
        filterButton.isEnabled = enabled
    }

    // MARK: - 布局

    private func setupSubviews() {
        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = UIFont.preferredFont(forTextStyle: .body)
        cancelButton.titleLabel?.adjustsFontForContentSizeCategory = true
        cancelButton.accessibilityLabel = "取消"
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        titleLabel.font = UIFont.preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.accessibilityTraits = .header

        sortButton.setImage(UIImage(systemName: "arrow.up.arrow.down.circle"), for: .normal)
        sortButton.accessibilityLabel = "排序"

        filterButton.setImage(UIImage(systemName: "line.3.horizontal.decrease.circle"), for: .normal)
        filterButton.accessibilityLabel = "筛选"
        filterButton.addTarget(self, action: #selector(filterTapped), for: .touchUpInside)

        separatorView.backgroundColor = .separator

        for subview in [cancelButton, titleLabel, sortButton, filterButton, separatorView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }

        NSLayoutConstraint.activate([
            cancelButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            cancelButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            cancelButton.heightAnchor.constraint(equalTo: heightAnchor),

            filterButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            filterButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            filterButton.widthAnchor.constraint(equalToConstant: 44),
            filterButton.heightAnchor.constraint(equalTo: heightAnchor),

            sortButton.trailingAnchor.constraint(equalTo: filterButton.leadingAnchor, constant: -4),
            sortButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            sortButton.widthAnchor.constraint(equalToConstant: 44),
            sortButton.heightAnchor.constraint(equalTo: heightAnchor),

            // 标题夹在两侧按钮之间，空间不够先截标题，不去挤按钮
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: cancelButton.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: sortButton.leadingAnchor, constant: -8),

            separatorView.leadingAnchor.constraint(equalTo: leadingAnchor),
            separatorView.trailingAnchor.constraint(equalTo: trailingAnchor),
            separatorView.bottomAnchor.constraint(equalTo: bottomAnchor),
            separatorView.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale)
        ])
    }

    // MARK: - 事件

    @objc private func cancelTapped() {
        onCancel?()
    }

    @objc private func filterTapped() {
        onFilter?()
    }
}
