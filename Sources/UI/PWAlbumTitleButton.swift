import UIKit

/// 顶部相册标题按钮：显示当前相册名，右边带一个小箭头，点一下弹出相册菜单。
///
/// 导航栏的 `titleView` 和自带顶栏共用这个类，保证两种接入方式下长得一样。
/// 字号走 `UIFontMetrics`，系统字号变化时重新算一次（`UIButton.Configuration`
/// 的自定义字体不会自己跟着变，所以监听通知手动刷）。
final class PWAlbumTitleButton: UIButton {

    private var displayTitle: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupConfiguration()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(applyTitle),
                                               name: UIContentSizeCategory.didChangeNotification,
                                               object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// 设置显示文案（相册名 + 数量）。
    func setAlbumTitle(_ text: String) {
        displayTitle = text
        applyTitle()
    }

    /// 相册菜单。传 nil 表示还没加载完，先让按钮点不动。
    func updateMenu(_ menu: UIMenu?) {
        self.menu = menu
        showsMenuAsPrimaryAction = menu != nil
        isUserInteractionEnabled = menu != nil
    }

    // MARK: - 内部

    private func setupConfiguration() {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "chevron.down",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        // 箭头放文字右边，提示"这里可以点"
        config.imagePlacement = .trailing
        config.imagePadding = 4
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        // 相册名太长时截断，不能折行——折行会把标题顶成两行、压到状态栏上
        config.titleLineBreakMode = .byTruncatingTail
        config.titleAlignment = .center
        configuration = config

        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        accessibilityHint = "切换相册"
    }

    @objc private func applyTitle() {
        var config = configuration ?? .plain()
        var attributed = AttributedString(displayTitle)
        attributed.font = UIFontMetrics(forTextStyle: .headline)
            .scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
        config.attributedTitle = attributed
        configuration = config

        accessibilityLabel = displayTitle
    }
}
