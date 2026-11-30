import UIKit

/// 底部弹出的筛选面板：类型、时间段、文件大小三组条件，底部固定"重置 / 应用"。
/// 面板只负责收集条件，不直接改列表；点"应用"才把 PWMediaFilter 回传给调用方。
public final class PWFilterViewController: UIViewController {
    public var onApply: ((PWMediaFilter) -> Void)?

    private let initialFilter: PWMediaFilter
    private var selectedSizeQuick: PWMediaSizeQuickRange?

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let bottomBar = UIView()

    private let typeControl = UISegmentedControl(items: PWMediaTypeFilter.allCases.map(\.title))

    private let dateSwitch = UISwitch()
    private let dateQuickControl = UISegmentedControl(items: ["今天", "近 7 天", "近 30 天", "今年"])
    private let startDatePicker = UIDatePicker()
    private let endDatePicker = UIDatePicker()
    private let startRow = UIStackView()
    private let endRow = UIStackView()

    private let sizeQuickScroll = UIScrollView()
    private let sizeQuickStack = UIStackView()
    private var sizeQuickButtons: [UIButton] = []
    private let minSizeField = UITextField()
    private let maxSizeField = UITextField()
    private let sizeUnitControl = UISegmentedControl(items: PWMediaSizeUnit.allCases.map(\.title))

    private let resetButton = UIButton(type: .system)
    private let applyButton = UIButton(type: .system)

    public init(filter: PWMediaFilter) {
        self.initialFilter = filter.normalized()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupViews()
        refreshUI()
    }

    // MARK: - 界面搭建

    private func setupViews() {
        let header = makeHeader()
        view.addSubview(header)

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 24
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        contentStack.addArrangedSubview(makeSection(title: "类型", content: typeControl))
        typeControl.selectedSegmentIndex = 0
        typeControl.addTarget(self, action: #selector(typeChanged), for: .valueChanged)

        contentStack.addArrangedSubview(makeSection(title: "时间段", content: makeDateContent()))
        contentStack.addArrangedSubview(makeSection(title: "文件大小", content: makeSizeContent()))

        let footnote = UILabel()
        footnote.text = "大小按 1 MB = 1,000,000 字节计算。起止时间或大小填反了会自动交换。"
        applyDynamicFont(footnote, style: .caption1)
        footnote.textColor = .tertiaryLabel
        footnote.numberOfLines = 0
        contentStack.addArrangedSubview(footnote)

        setupBottomBar()

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 52),

            scrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])

        // 点空白处收起数字键盘；cancelsTouchesInView = false 不影响按钮点击
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    private func makeHeader() -> UIView {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = "筛选"
        applyDynamicFont(titleLabel, style: .title3, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(titleLabel)

        let closeButton = UIButton(type: .system)
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .tertiaryLabel
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        closeButton.accessibilityLabel = "关闭"
        container.addSubview(closeButton)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            titleLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            closeButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            closeButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30)
        ])
        return container
    }

    private func makeSection(title: String, content: UIView) -> UIStackView {
        let titleLabel = UILabel()
        titleLabel.text = title
        applyDynamicFont(titleLabel, style: .footnote, weight: .semibold)
        titleLabel.textColor = .secondaryLabel

        let section = UIStackView(arrangedSubviews: [titleLabel, content])
        section.axis = .vertical
        section.spacing = 10
        return section
    }

    private func makeDateContent() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = 12

        let switchRow = UIStackView()
        switchRow.axis = .horizontal
        switchRow.alignment = .center
        let switchLabel = UILabel()
        switchLabel.text = "按时间段筛选"
        applyDynamicFont(switchLabel, style: .body)
        dateSwitch.addTarget(self, action: #selector(dateSwitchChanged), for: .valueChanged)
        switchRow.addArrangedSubview(switchLabel)
        switchRow.addArrangedSubview(UIView())
        switchRow.addArrangedSubview(dateSwitch)
        container.addArrangedSubview(switchRow)

        dateQuickControl.selectedSegmentIndex = UISegmentedControl.noSegment
        dateQuickControl.addTarget(self, action: #selector(dateQuickChanged), for: .valueChanged)
        container.addArrangedSubview(dateQuickControl)

        configureDatePicker(startDatePicker)
        configureDatePicker(endDatePicker)
        startDatePicker.addTarget(self, action: #selector(startDateChanged), for: .valueChanged)
        endDatePicker.addTarget(self, action: #selector(endDateChanged), for: .valueChanged)

        configureRow(startRow, title: "开始日期", control: startDatePicker)
        configureRow(endRow, title: "结束日期", control: endDatePicker)
        container.addArrangedSubview(startRow)
        container.addArrangedSubview(endRow)

        return container
    }

    private func makeSizeContent() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = 12

        sizeQuickScroll.showsHorizontalScrollIndicator = false
        sizeQuickScroll.translatesAutoresizingMaskIntoConstraints = false
        sizeQuickScroll.heightAnchor.constraint(equalToConstant: 36).isActive = true

        sizeQuickStack.axis = .horizontal
        sizeQuickStack.spacing = 8
        sizeQuickStack.translatesAutoresizingMaskIntoConstraints = false
        sizeQuickScroll.addSubview(sizeQuickStack)
        NSLayoutConstraint.activate([
            sizeQuickStack.topAnchor.constraint(equalTo: sizeQuickScroll.contentLayoutGuide.topAnchor),
            sizeQuickStack.bottomAnchor.constraint(equalTo: sizeQuickScroll.contentLayoutGuide.bottomAnchor),
            sizeQuickStack.leadingAnchor.constraint(equalTo: sizeQuickScroll.contentLayoutGuide.leadingAnchor),
            sizeQuickStack.trailingAnchor.constraint(equalTo: sizeQuickScroll.contentLayoutGuide.trailingAnchor),
            sizeQuickStack.heightAnchor.constraint(equalTo: sizeQuickScroll.frameLayoutGuide.heightAnchor)
        ])
        for quick in PWMediaSizeQuickRange.allCases {
            var configuration = UIButton.Configuration.filled()
            configuration.title = quick.title
            configuration.cornerStyle = .capsule
            configuration.baseBackgroundColor = .secondarySystemFill
            configuration.baseForegroundColor = .label
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
            let button = UIButton(configuration: configuration)
            button.tag = quick.rawValue
            button.addTarget(self, action: #selector(sizeQuickTapped(_:)), for: .touchUpInside)
            sizeQuickButtons.append(button)
            sizeQuickStack.addArrangedSubview(button)
        }
        container.addArrangedSubview(sizeQuickScroll)

        // 自定义区间分两行：第一行放两个输入框，第二行放单位。
        // 合成一行时，系统字号放大后输入框和"至"会互相挤，拆开更稳。
        let customRow = UIStackView()
        customRow.axis = .horizontal
        customRow.spacing = 8
        customRow.alignment = .center

        configureSizeField(minSizeField, placeholder: "最小")
        let dashLabel = UILabel()
        dashLabel.text = "至"
        dashLabel.textColor = .secondaryLabel
        applyDynamicFont(dashLabel, style: .body)
        dashLabel.setContentHuggingPriority(.required, for: .horizontal)
        configureSizeField(maxSizeField, placeholder: "最大")

        customRow.addArrangedSubview(minSizeField)
        customRow.addArrangedSubview(dashLabel)
        customRow.addArrangedSubview(maxSizeField)
        // 两个输入框等宽，放大字号后还是一样宽，不会一大一小
        minSizeField.widthAnchor.constraint(equalTo: maxSizeField.widthAnchor).isActive = true
        container.addArrangedSubview(customRow)

        let unitRow = UIStackView()
        unitRow.axis = .horizontal
        unitRow.spacing = 8
        unitRow.alignment = .center

        let unitLabel = UILabel()
        unitLabel.text = "单位"
        applyDynamicFont(unitLabel, style: .body)
        unitLabel.setContentHuggingPriority(.required, for: .horizontal)

        sizeUnitControl.selectedSegmentIndex = 0
        sizeUnitControl.setContentHuggingPriority(.required, for: .horizontal)
        sizeUnitControl.addTarget(self, action: #selector(sizeUnitChanged), for: .valueChanged)

        unitRow.addArrangedSubview(unitLabel)
        unitRow.addArrangedSubview(UIView())
        unitRow.addArrangedSubview(sizeUnitControl)
        container.addArrangedSubview(unitRow)

        let hint = UILabel()
        hint.text = "留空表示该端不限"
        applyDynamicFont(hint, style: .caption1)
        hint.textColor = .tertiaryLabel
        container.addArrangedSubview(hint)

        return container
    }

    private func setupBottomBar() {
        bottomBar.backgroundColor = .systemBackground
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)

        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(separator)

        var resetConfiguration = UIButton.Configuration.bordered()
        resetConfiguration.title = "重置"
        resetConfiguration.cornerStyle = .capsule
        resetConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 18, bottom: 9, trailing: 18)
        resetButton.configuration = resetConfiguration
        resetButton.addTarget(self, action: #selector(resetTapped), for: .touchUpInside)

        var applyConfiguration = UIButton.Configuration.filled()
        applyConfiguration.title = "应用"
        applyConfiguration.cornerStyle = .capsule
        applyConfiguration.baseBackgroundColor = .systemBlue
        applyConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 18, bottom: 9, trailing: 18)
        applyButton.configuration = applyConfiguration
        applyButton.addTarget(self, action: #selector(applyTapped), for: .touchUpInside)

        let buttonRow = UIStackView(arrangedSubviews: [resetButton, applyButton])
        buttonRow.axis = .horizontal
        buttonRow.spacing = 10
        buttonRow.distribution = .fillEqually
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(buttonRow)

        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: bottomBar.topAnchor),
            separator.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),

            buttonRow.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 10),
            buttonRow.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            buttonRow.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            buttonRow.bottomAnchor.constraint(equalTo: bottomBar.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        ])
    }

    private func configureDatePicker(_ picker: UIDatePicker) {
        picker.datePickerMode = .date
        picker.preferredDatePickerStyle = .compact
        picker.contentHorizontalAlignment = .leading
        picker.setContentHuggingPriority(.required, for: .horizontal)
    }

    private func configureRow(_ row: UIStackView, title: String, control: UIView) {
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8

        let label = UILabel()
        label.text = title
        applyDynamicFont(label, style: .body)
        label.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(label)
        row.addArrangedSubview(control)
    }

    private func configureSizeField(_ field: UITextField, placeholder: String) {
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.keyboardType = .decimalPad
        field.textAlignment = .center
        // 数字用等宽字体，避免输入时数字宽度跳动导致文字左右晃
        field.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: .regular))
        field.adjustsFontForContentSizeCategory = true
        field.delegate = self
        field.addTarget(self, action: #selector(sizeFieldChanged), for: .editingChanged)
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
    }

    /// 统一套用动态字体：用户在系统里放大字号时，筛选面板跟着变大。
    /// 列表单元格里的小字是固定字号（空间太紧，放大会挤掉缩略图），这里不适用。
    private func applyDynamicFont(_ label: UILabel, style: UIFont.TextStyle, weight: UIFont.Weight = .regular) {
        let baseSize = UIFont.preferredFont(forTextStyle: style).pointSize
        let base = UIFont.systemFont(ofSize: baseSize, weight: weight)
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: base)
        label.adjustsFontForContentSizeCategory = true
    }

    // MARK: - 初始回显

    private func refreshUI() {
        typeControl.selectedSegmentIndex = initialFilter.type.rawValue

        let hasDate = initialFilter.startDate != nil || initialFilter.endDate != nil
        dateSwitch.isOn = hasDate
        startDatePicker.date = initialFilter.startDate ?? Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        endDatePicker.date = initialFilter.endDate ?? Date()
        updateDateControlsEnabled()
        updateDateQuickSelection()

        // 大小条件回显：能对上快捷项就选中，对不上就填进输入框
        if let quick = PWMediaSizeQuickRange.allCases.first(where: { matches(quick: $0, min: initialFilter.minSize, max: initialFilter.maxSize) }) {
            selectedSizeQuick = quick
        } else {
            selectedSizeQuick = nil
        }
        sizeUnitControl.selectedSegmentIndex = PWMediaSizeUnit.megabyte.rawValue
        minSizeField.text = textForBytes(initialFilter.minSize, unit: .megabyte)
        maxSizeField.text = textForBytes(initialFilter.maxSize, unit: .megabyte)
        updateSizeQuickSelection()
    }

    private func updateDateControlsEnabled() {
        let enabled = dateSwitch.isOn
        dateQuickControl.isEnabled = enabled
        startDatePicker.isEnabled = enabled
        endDatePicker.isEnabled = enabled
        startRow.alpha = enabled ? 1 : 0.45
        endRow.alpha = enabled ? 1 : 0.45
    }

    private func updateDateQuickSelection() {
        dateQuickControl.selectedSegmentIndex = UISegmentedControl.noSegment
        guard dateSwitch.isOn else { return }
        let calendar = Calendar.current
        let start = startDatePicker.date
        let end = endDatePicker.date
        for quick in [PWMediaDateQuickRange.today, .last7Days, .last30Days, .thisYear] {
            guard let range = quick.range() else { continue }
            if calendar.isDate(start, inSameDayAs: range.start) && calendar.isDate(end, inSameDayAs: range.end) {
                dateQuickControl.selectedSegmentIndex = quick.rawValue - 1
                break
            }
        }
    }

    private func updateSizeQuickSelection() {
        for button in sizeQuickButtons {
            guard let quick = PWMediaSizeQuickRange(rawValue: button.tag) else { continue }
            let isSelected = quick == selectedSizeQuick
            button.configuration?.baseBackgroundColor = isSelected ? .systemBlue : .secondarySystemFill
            button.configuration?.baseForegroundColor = isSelected ? .white : .label
        }
    }

    // MARK: - 事件

    @objc private func typeChanged() {
        // 类型是分段控件，选择即生效，等"应用"一起提交
    }

    @objc private func dateSwitchChanged() {
        updateDateControlsEnabled()
        if !dateSwitch.isOn {
            dateQuickControl.selectedSegmentIndex = UISegmentedControl.noSegment
        }
    }

    @objc private func dateQuickChanged() {
        let index = dateQuickControl.selectedSegmentIndex + 1
        guard let quick = PWMediaDateQuickRange(rawValue: index), let range = quick.range() else { return }
        startDatePicker.date = range.start
        endDatePicker.date = range.end
    }

    @objc private func startDateChanged() {
        if startDatePicker.date > endDatePicker.date {
            endDatePicker.date = startDatePicker.date
        }
        updateDateQuickSelection()
    }

    @objc private func endDateChanged() {
        if endDatePicker.date < startDatePicker.date {
            startDatePicker.date = endDatePicker.date
        }
        updateDateQuickSelection()
    }

    @objc private func sizeQuickTapped(_ sender: UIButton) {
        guard let quick = PWMediaSizeQuickRange(rawValue: sender.tag) else { return }
        selectedSizeQuick = quick
        let bounds = quick.bounds()
        sizeUnitControl.selectedSegmentIndex = PWMediaSizeUnit.megabyte.rawValue
        minSizeField.text = textForBytes(bounds.min, unit: .megabyte)
        maxSizeField.text = textForBytes(bounds.max, unit: .megabyte)
        updateSizeQuickSelection()
        dismissKeyboard()
    }

    @objc private func sizeFieldChanged() {
        // 手动输入后，快捷项的选中态就不成立了
        selectedSizeQuick = nil
        updateSizeQuickSelection()
    }

    @objc private func sizeUnitChanged() {
        selectedSizeQuick = nil
        updateSizeQuickSelection()
    }

    @objc private func resetTapped() {
        typeControl.selectedSegmentIndex = PWMediaTypeFilter.all.rawValue
        dateSwitch.isOn = false
        dateQuickControl.selectedSegmentIndex = UISegmentedControl.noSegment
        startDatePicker.date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        endDatePicker.date = Date()
        updateDateControlsEnabled()

        selectedSizeQuick = .all
        sizeUnitControl.selectedSegmentIndex = PWMediaSizeUnit.megabyte.rawValue
        minSizeField.text = nil
        maxSizeField.text = nil
        updateSizeQuickSelection()
        dismissKeyboard()
    }

    @objc private func applyTapped() {
        let type = PWMediaTypeFilter(rawValue: typeControl.selectedSegmentIndex) ?? .all
        let unit = PWMediaSizeUnit(rawValue: sizeUnitControl.selectedSegmentIndex) ?? .megabyte
        let filter = PWMediaFilter(
            type: type,
            startDate: dateSwitch.isOn ? startDatePicker.date : nil,
            endDate: dateSwitch.isOn ? endDatePicker.date : nil,
            minSize: parseBytes(minSizeField.text, unit: unit),
            maxSize: parseBytes(maxSizeField.text, unit: unit)
        ).normalized()
        onApply?(filter)
        dismiss(animated: true)
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    // MARK: - 工具

    private func parseBytes(_ text: String?, unit: PWMediaSizeUnit) -> Int64? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        guard let value = Double(trimmed.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return Int64(value * unit.bytesPerUnit)
    }

    private func textForBytes(_ bytes: Int64?, unit: PWMediaSizeUnit) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        let value = Double(bytes) / unit.bytesPerUnit
        if value == value.rounded() {
            return String(format: "%.0f", value)
        }
        return String(format: "%g", value)
    }

    private func matches(quick: PWMediaSizeQuickRange, min: Int64?, max: Int64?) -> Bool {
        let bounds = quick.bounds()
        return bounds.min == min && bounds.max == max
    }
}

extension PWFilterViewController: UITextFieldDelegate {
    public func textField(_ textField: UITextField,
                          shouldChangeCharactersIn range: NSRange,
                          replacementString string: String) -> Bool {
        guard let current = textField.text, let textRange = Range(range, in: current) else { return false }
        let updated = current.replacingCharacters(in: textRange, with: string)
        if updated.isEmpty { return true }
        // 只允许数字和一个小数点，整数最多 6 位、小数最多 3 位，从源头挡掉 "1.2.3" 这种输入
        let pattern = #"^\d{0,6}(\.\d{0,3})?$"#
        return updated.range(of: pattern, options: .regularExpression) != nil
    }
}
