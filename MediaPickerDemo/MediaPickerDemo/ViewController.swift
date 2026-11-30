import MediaPicker
import Photos
import UIKit

/// Demo 首页：一个按钮打开选择器，下面展示选择结果，方便新手确认组件到底返回了什么。
final class ViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let maxSelectionControl = UISegmentedControl(items: ["不限", "1 项", "5 项", "9 项"])
    private let openModeControl = UISegmentedControl(items: ["导航栏 present", "直接 present", "push"])
    private let resultsTitleLabel = UILabel()
    private let resultsStack = UIStackView()
    private let emptyResultsLabel = UILabel()

    /// 和分段控件一一对应，0 表示不限。
    private let maxSelectionValues = [0, 1, 5, 9]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupViews()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 首页自己有大标题，不需要导航栏；push 出去的选择器会自己把导航栏显示出来
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    // MARK: - 界面

    private func setupViews() {
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 18
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -32),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40)
        ])

        let titleLabel = UILabel()
        titleLabel.text = "MediaPicker 示例"
        titleLabel.font = .systemFont(ofSize: 28, weight: .bold)

        let subtitleLabel = UILabel()
        subtitleLabel.text = "UIKit 图片 / 视频选择器，支持 iOS 与 Mac Catalyst。"
        subtitleLabel.font = .systemFont(ofSize: 14)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0

        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(subtitleLabel)
        contentStack.addArrangedSubview(makeFeatureCard())
        contentStack.addArrangedSubview(makeMaxSelectionSection())
        contentStack.addArrangedSubview(makeOpenModeSection())
        contentStack.addArrangedSubview(makeOpenButton())
        contentStack.addArrangedSubview(makeResultsSection())

        let tipLabel = UILabel()
        tipLabel.text = "小提示：Mac Catalyst 第一次运行会弹出相册权限。若相册是空的，先往系统“照片”App 里拖几张图片或视频，再重新打开选择器。点缩略图任意位置（右上角圆圈除外）可以进全屏预览。"
        tipLabel.font = .systemFont(ofSize: 12)
        tipLabel.textColor = .tertiaryLabel
        tipLabel.numberOfLines = 0
        contentStack.addArrangedSubview(tipLabel)
    }

    private func makeFeatureCard() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8

        let title = UILabel()
        title.text = "这个组件能做什么"
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        stack.addArrangedSubview(title)

        let features = [
            "筛选：全部 / 图片 / 视频，叠加时间段与 10–100 MB 这类大小区间",
            "排序：按日期、大小、视频时长，各支持正序和倒序",
            "单元格：创建时间、磁盘占用；视频额外显示时长",
            "多选：点选 + 横向滑动连选，滑到边缘自动滚动",
            "预览：点单元格进全屏预览，左右翻页、双指缩放、视频自动播放",
            "预览内也能选中，底部「预览」只显示已选项",
            "兜底：没给相册权限时，可以退回系统 PHPicker"
        ]
        for feature in features {
            let label = UILabel()
            label.text = "· \(feature)"
            label.font = .systemFont(ofSize: 13)
            label.textColor = .label
            label.numberOfLines = 0
            stack.addArrangedSubview(label)
        }

        let card = UIView()
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func makeMaxSelectionSection() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8

        let label = UILabel()
        label.text = "最多可选数量"
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabel

        maxSelectionControl.selectedSegmentIndex = 0
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(maxSelectionControl)
        return stack
    }

    private func makeOpenModeSection() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8

        let label = UILabel()
        label.text = "打开方式"
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .secondaryLabel

        let hint = UILabel()
        hint.text = "三种接法都支持：包一层导航栏再 present、直接 present（选择器自己显示顶部工具条）、push 到已有导航栈。"
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .tertiaryLabel
        hint.numberOfLines = 0

        openModeControl.selectedSegmentIndex = 0
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(openModeControl)
        stack.addArrangedSubview(hint)
        return stack
    }

    private func makeOpenButton() -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = "打开媒体选择器"
        configuration.cornerStyle = .large
        configuration.baseBackgroundColor = .systemBlue
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 20, bottom: 13, trailing: 20)

        let button = UIButton(configuration: configuration)
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        button.addTarget(self, action: #selector(openPicker), for: .touchUpInside)
        return button
    }

    private func makeResultsSection() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10

        resultsTitleLabel.text = "选择结果（0）"
        resultsTitleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        stack.addArrangedSubview(resultsTitleLabel)

        emptyResultsLabel.text = "还没有选择任何照片或视频。"
        emptyResultsLabel.font = .systemFont(ofSize: 13)
        emptyResultsLabel.textColor = .secondaryLabel
        stack.addArrangedSubview(emptyResultsLabel)

        resultsStack.axis = .vertical
        resultsStack.spacing = 10
        stack.addArrangedSubview(resultsStack)
        return stack
    }

    // MARK: - 打开选择器

    @objc private func openPicker() {
        var configuration = PWMediaPickerViewController.Configuration()
        configuration.maxSelectionCount = maxSelectionValues[maxSelectionControl.selectedSegmentIndex]

        let picker = PWMediaPickerViewController(configuration: configuration)
        picker.onFinish = { [weak self] assets in
            self?.renderResults(assets)
        }

        switch openModeControl.selectedSegmentIndex {
        case 1:
            // 直接 present：不包导航栏，选择器会自己显示顶部工具条（取消 / 标题 / 排序 / 筛选）
            present(picker, animated: true)

        case 2:
            // push：导航栏由宿主提供，右上角的筛选排序按钮走选择器自己的 navigationItem
            guard let stack = navigationController else { return }
            stack.setNavigationBarHidden(false, animated: true)
            stack.pushViewController(picker, animated: true)

        default:
            // 最省心的接法：包一层导航栏再 present，导航栏负责取消和标题
            let navigationController = UINavigationController(rootViewController: picker)
            navigationController.modalPresentationStyle = .fullScreen
            present(navigationController, animated: true)
        }
    }

    // MARK: - 展示结果

    private func renderResults(_ assets: [PHAsset]) {
        resultsStack.arrangedSubviews.forEach { view in
            resultsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        resultsTitleLabel.text = "选择结果（\(assets.count)）"
        emptyResultsLabel.isHidden = !assets.isEmpty

        for (index, asset) in assets.enumerated() {
            resultsStack.addArrangedSubview(makeResultRow(asset: asset, order: index + 1))
        }
    }

    private func makeResultRow(asset: PHAsset, order: Int) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center

        let orderLabel = UILabel()
        orderLabel.text = "\(order)"
        orderLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        orderLabel.textColor = .secondaryLabel
        orderLabel.textAlignment = .center
        orderLabel.widthAnchor.constraint(equalToConstant: 18).isActive = true
        row.addArrangedSubview(orderLabel)

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 8
        imageView.backgroundColor = .tertiarySystemFill
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 56),
            imageView.heightAnchor.constraint(equalToConstant: 56)
        ])
        row.addArrangedSubview(imageView)

        let textStack = UIStackView()
        textStack.axis = .vertical
        textStack.spacing = 3

        let isVideo = asset.mediaType == .video
        let titleLabel = UILabel()
        titleLabel.font = .systemFont(ofSize: 14, weight: .medium)
        var title = isVideo ? "视频" : "图片"
        if isVideo {
            title += " · \(PWMediaFormatters.durationText(asset.duration))"
        }
        titleLabel.text = title

        let detailLabel = UILabel()
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0

        let dateText = asset.creationDate.map(PWMediaFormatters.dateText(for:)) ?? "时间未知"
        let size = PWFileSizeProvider.shared.cachedSize(for: asset.localIdentifier)
        let sizeText = PWMediaFormatters.byteText(size)
        detailLabel.text = "\(dateText) · \(sizeText)"

        textStack.addArrangedSubview(titleLabel)
        textStack.addArrangedSubview(detailLabel)
        row.addArrangedSubview(textStack)

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestImage(for: asset,
                                             targetSize: CGSize(width: 112, height: 112),
                                             contentMode: .aspectFill,
                                             options: options) { image, _ in
            imageView.image = image
        }

        return row
    }
}
