import Photos
import PhotosUI
import UIKit

/// 图片 / 视频选择器主页面。
///
/// 三种接法都支持，取消/完成时页面会自己判断该 pop 还是 dismiss：
///
///     1. 包一层导航栏再 present（最省心，导航栏负责标题和按钮）
///        present(UINavigationController(rootViewController: picker), animated: true)
///
///     2. 直接 present（选择器会自动显示自带的顶部工具条）
///        present(picker, animated: true)
///
///     3. push 到已有导航栈
///        navigationController?.pushViewController(picker, animated: true)
public final class PWMediaPickerViewController: UIViewController {

    /// 可配置项，全部有默认值，不传也能跑。
    public struct Configuration {
        /// 最多可选数量，0 表示不限。
        public var maxSelectionCount: Int
        /// 每行显示几列，默认 4。允许 2...16，超出会被钳制。
        ///
        /// 手机竖屏就是这个值本身；iPad、横屏、Catalyst 等宽窗口会自动补列，
        /// 保证单元格边长不小于 100pt，否则会被拉成大方块。想要更多列就把这个值调大。
        public var columnsPerRow: Int
        /// 打开时的筛选条件。
        public var initialFilter: PWMediaFilter
        /// 打开时的排序条件。
        public var initialSort: PWMediaSort
        /// 点"完成"或"取消"后是否自动关闭页面。
        public var automaticallyDismissOnFinish: Bool

        public init(maxSelectionCount: Int = 0,
                    columnsPerRow: Int = 4,
                    initialFilter: PWMediaFilter = PWMediaFilter(),
                    initialSort: PWMediaSort = PWMediaSort(),
                    automaticallyDismissOnFinish: Bool = true) {
            self.maxSelectionCount = maxSelectionCount
            self.columnsPerRow = columnsPerRow
            self.initialFilter = initialFilter
            self.initialSort = initialSort
            self.automaticallyDismissOnFinish = automaticallyDismissOnFinish
        }
    }

    /// 点"完成"回调，按用户选择顺序返回资源。
    public var onFinish: (([PHAsset]) -> Void)?
    /// 点"取消"回调，可选。
    public var onCancel: (() -> Void)?

    private enum Section {
        case main
    }

    private let configuration: Configuration
    private var filter: PWMediaFilter
    private var sort: PWMediaSort
    private var accessLevel: PWPhotoAccessLevel = .notDetermined

    private let repository = PWMediaRepository()
    /// 选中状态的唯一来源，预览页会拿到同一个实例。
    private let selectionStore = PWSelectionStore()
    private let imageManager = PHCachingImageManager()
    private let sizeProvider = PWFileSizeProvider.shared

    /// 当前正在展示的预览页，相册变化时要推新数据给它。
    private weak var previewController: PWMediaPreviewViewController?
    /// 预览页关闭时停留在哪一项，回来要滚到那一格。
    private var pendingPreviewFocusID: String?
    /// 打开预览时用的模式，相册变化重建数据要按同样的规则来。
    private var previewMode: PWPreviewContext.Mode = .all
    /// 曾经见过、但已经不在当前筛选结果里的资源。
    /// 用户改筛选条件后，之前选中的项会从 repository 消失，靠这个缓存还能查到它的 asset 和大小。
    private var archivedItems: [String: PWMediaItem] = [:]

    private lazy var collectionView: UICollectionView = makeCollectionView()
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>!
    /// 当前列表顺序下的 id，indexPath.item 和它一一对应。
    private var visibleIDs: [String] = []

    private var sizeRequestsInFlight: Set<String> = []
    private var isSizeStatisticsRunning = false
    private var sizeDrivenRefreshScheduled = false

    private let topInfoStack = UIStackView()
    private let limitedBanner = UIView()
    private let progressRow = UIView()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let progressLabel = UILabel()
    private let selectionBar = PWSelectionBarView()
    private let emptyStateView = PWStatusOverlayView()
    private let permissionOverlay = PWStatusOverlayView()
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)

    private var sortBarButtonItem: UIBarButtonItem?
    private var filterBarButtonItem: UIBarButtonItem?

    /// 顶部标题：既是标题也是相册入口，点一下弹出「全部 + 各相册」菜单。
    private let albumTitleButton = PWAlbumTitleButton()
    /// 相册列表，第一个固定是「全部」。没加载完时只有这一项。
    private var albums: [PWAlbum] = [.all(count: 0)]
    /// 当前选中的相册，默认「全部」。
    private var selectedAlbum: PWAlbum = .all(count: 0)

    /// 没有导航栏时（直接 present，或宿主把导航栏藏了）用这个条兜底，见 `PWMediaPickerTopBar`。
    private let ownTopBar = PWMediaPickerTopBar()
    /// 两套顶部约束，同一时刻只激活一套：有导航栏走安全区，没导航栏走自带顶栏的下沿。
    private var topInfoSafeAreaConstraint: NSLayoutConstraint?
    private var topInfoOwnBarConstraint: NSLayoutConstraint?
    private var overlaySafeAreaConstraint: NSLayoutConstraint?
    private var overlayOwnBarConstraint: NSLayoutConstraint?
    private var isUsingOwnTopBar = false

    private var swipeHandler: PWSwipeSelectionHandler?
    private var swipeSnapshot: Set<String> = []
    private var swipeLastRange: ClosedRange<Int>?

    private var reloadWorkItem: DispatchWorkItem?
    private var lastGridWidth: CGFloat = 0
    private var isLoading = false
    private var toastView: UIView?
    private var lastLimitFeedbackTime: CFTimeInterval = 0

    // MARK: - 生命周期

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
        self.filter = configuration.initialFilter.normalized()
        self.sort = configuration.initialSort
        super.init(nibName: nil, bundle: nil)
        // 直接 present 时按全屏展示，否则 iOS 13 起会退化成带圆角的卡片；
        // 被 push 进导航栈时这两行不起作用，不会干扰宿主
        modalPresentationStyle = .fullScreen
        // push 进带 tab bar 的容器时，底部 tab bar 会压住已选栏
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        // 首屏标题先按「全部」，等相册列表和第一页数据回来后再由 updateNavigationTitle 刷新
        title = "全部 (0)"

        setupNavigationItems()
        setupLayout()
        setupDataSource()
        setupSwipeHandler()
        registerLibraryObserver()

        // 上限统一交给 store 判定，列表和预览页走同一套规则
        selectionStore.maxSelectionCount = configuration.maxSelectionCount
        selectionStore.addObserver(self)
        selectionBar.onPreview = { [weak self] in self?.openPreview(mode: .selectedOnly) }
        updateSelectionBar()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)

        requestAccessAndLoad()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        selectionStore.removeObserver(self)
        sizeProvider.cancelBatchStatistics()
        reloadWorkItem?.cancel()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right
        guard width > 0, abs(width - lastGridWidth) > 0.5 else { return }
        lastGridWidth = width
        updateGridMetrics(width: width)
    }

    public override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            // 横竖屏切换后单元格边长变了，旧缓存尺寸全废，直接丢掉
            self?.imageManager.stopCachingImagesForAllAssets()
            self?.lastGridWidth = 0
            self?.view.setNeedsLayout()
        }
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 有没有导航栏、导航栏是不是被宿主藏了，到这一步才确定
        updateTopBarMode()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // 从预览回来时，把列表滚到刚才看的那一项
        focusPendingPreviewItemIfNeeded()
    }

    // MARK: - 界面搭建

    private func setupNavigationItems() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                           target: self,
                                                           action: #selector(cancelTapped))

        let sortItem = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down.circle"),
                                       menu: makeSortMenu())
        sortItem.accessibilityLabel = "排序"
        sortBarButtonItem = sortItem

        let filterItem = UIBarButtonItem(image: UIImage(systemName: "line.3.horizontal.decrease.circle"),
                                         style: .plain,
                                         target: self,
                                         action: #selector(filterTapped))
        filterItem.accessibilityLabel = "筛选"
        filterBarButtonItem = filterItem

        // 第一个元素在最右边，所以筛选放最右，和系统"照片"的布局一致
        navigationItem.rightBarButtonItems = [filterItem, sortItem]

        // 没有导航栏时用自带顶栏，按钮行为和上面完全一致
        ownTopBar.onCancel = { [weak self] in self?.cancelTapped() }
        ownTopBar.onFilter = { [weak self] in self?.filterTapped() }
        ownTopBar.updateSortMenu(makeSortMenu())
        ownTopBar.setTitle(title ?? "")

        // 标题换成按钮：点一下弹出相册菜单，系统导航栏和自带顶栏都是这个按钮
        navigationItem.titleView = albumTitleButton
        albumTitleButton.setAlbumTitle(title ?? "")
        // 导航栏留给标题的宽度有限，超过就截断，别把两侧按钮挤走
        albumTitleButton.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        updateAlbumMenu()
    }

    private func setupLayout() {
        topInfoStack.axis = .vertical
        topInfoStack.spacing = 0
        topInfoStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topInfoStack)

        setupLimitedBanner()
        setupProgressRow()
        topInfoStack.addArrangedSubview(limitedBanner)
        topInfoStack.addArrangedSubview(progressRow)
        limitedBanner.isHidden = true
        progressRow.isHidden = true

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        selectionBar.translatesAutoresizingMaskIntoConstraints = false
        selectionBar.onDone = { [weak self] in self?.finishSelection() }
        view.addSubview(selectionBar)

        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyStateView)

        permissionOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(permissionOverlay)

        loadingIndicator.hidesWhenStopped = true
        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(loadingIndicator)

        // 自带顶栏先建好但默认隐藏，等 viewWillAppear 确认没有导航栏再显示
        ownTopBar.isHidden = true
        ownTopBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(ownTopBar)

        // 两套顶部约束，同一时刻只激活一套
        topInfoSafeAreaConstraint = topInfoStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        topInfoOwnBarConstraint = topInfoStack.topAnchor.constraint(equalTo: ownTopBar.bottomAnchor)
        overlaySafeAreaConstraint = permissionOverlay.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        overlayOwnBarConstraint = permissionOverlay.topAnchor.constraint(equalTo: ownTopBar.bottomAnchor)

        NSLayoutConstraint.activate([
            ownTopBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            ownTopBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            ownTopBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ownTopBar.heightAnchor.constraint(equalToConstant: PWMediaPickerTopBar.preferredHeight),

            topInfoSafeAreaConstraint!,
            topInfoStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topInfoStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            collectionView.topAnchor.constraint(equalTo: topInfoStack.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: selectionBar.topAnchor),

            selectionBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            selectionBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            selectionBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyStateView.topAnchor.constraint(equalTo: collectionView.topAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: collectionView.bottomAnchor),

            overlaySafeAreaConstraint!,
            permissionOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            permissionOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            permissionOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    /// 有可用的导航栏就用系统的 `navigationItem`，没有就显示自带顶栏。
    ///
    /// 放在 `viewWillAppear` 判断，是因为「有没有导航栏」「导航栏是不是被藏了」
    /// 要等页面进栈之后才确定，`viewDidLoad` 时还看不到。
    private func updateTopBarMode() {
        let hasVisibleNavigationBar = navigationController.map { !$0.isNavigationBarHidden } ?? false
        let useOwnBar = !hasVisibleNavigationBar
        guard useOwnBar != isUsingOwnTopBar else { return }
        isUsingOwnTopBar = useOwnBar

        ownTopBar.isHidden = !useOwnBar
        topInfoSafeAreaConstraint?.isActive = !useOwnBar
        overlaySafeAreaConstraint?.isActive = !useOwnBar
        topInfoOwnBarConstraint?.isActive = useOwnBar
        overlayOwnBarConstraint?.isActive = useOwnBar
        view.setNeedsLayout()
    }

    private func setupLimitedBanner() {
        limitedBanner.backgroundColor = .secondarySystemBackground

        let iconView = UIImageView(image: UIImage(systemName: "info.circle"))
        iconView.tintColor = .secondaryLabel
        iconView.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = "当前仅可访问部分照片"
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabel

        let manageButton = UIButton(type: .system)
        manageButton.setTitle("管理", for: .normal)
        manageButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        manageButton.addTarget(self, action: #selector(manageLimitedAccessTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [iconView, label, UIView(), manageButton])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        limitedBanner.addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: limitedBanner.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: limitedBanner.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: limitedBanner.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: limitedBanner.bottomAnchor, constant: -8)
        ])
    }

    private func setupProgressRow() {
        progressRow.backgroundColor = .secondarySystemBackground
        progressView.progressTintColor = .systemBlue
        progressView.translatesAutoresizingMaskIntoConstraints = false

        progressLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        progressLabel.textColor = .secondaryLabel
        progressLabel.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [progressView, progressLabel])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        progressRow.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: progressRow.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: progressRow.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: progressRow.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: progressRow.bottomAnchor, constant: -8)
        ])
    }

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 2
        layout.minimumLineSpacing = 2
        layout.sectionInset = .zero

        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .systemBackground
        view.alwaysBounceVertical = true
        view.contentInsetAdjustmentBehavior = .never
        view.allowsMultipleSelection = false
        view.keyboardDismissMode = .onDrag
        view.register(PWMediaPickerCell.self, forCellWithReuseIdentifier: PWMediaPickerCell.reuseIdentifier)
        view.delegate = self
        view.prefetchDataSource = self
        return view
    }

    private func setupDataSource() {
        dataSource = UICollectionViewDiffableDataSource<Section, String>(collectionView: collectionView) { [weak self] collectionView, indexPath, id in
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PWMediaPickerCell.reuseIdentifier, for: indexPath) as! PWMediaPickerCell
            guard let self, let item = self.repository.item(withID: id) else { return cell }

            cell.configure(item: item,
                           selectionIndex: self.selectionStore.order(of: id),
                           imageManager: self.imageManager,
                           displayScale: collectionView.traitCollection.displayScale)
            // 点圆圈只切选中，不进预览
            cell.onToggleSelect = { [weak self] in
                self?.toggleSelection(id: id)
            }
            if item.fileSize == nil {
                self.requestSizeIfNeeded(for: item)
            }
            return cell
        }
        collectionView.dataSource = dataSource
    }

    private func setupSwipeHandler() {
        let handler = PWSwipeSelectionHandler(collectionView: collectionView)
        handler.delegate = self
        swipeHandler = handler
    }

    private func updateGridMetrics(width: CGFloat) {
        let spacing: CGFloat = 2
        let columns = PWGridMath.columns(configured: configuration.columnsPerRow, width: width, spacing: spacing)
        let itemWidth = PWGridMath.itemWidth(width: width, columns: columns, spacing: spacing)

        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
            layout.itemSize = CGSize(width: itemWidth, height: itemWidth)
            layout.invalidateLayout()
        }
        // 格子边长变了，按旧尺寸缓存的缩略图全部作废
        imageManager.stopCachingImagesForAllAssets()
    }

    // MARK: - 权限

    private func requestAccessAndLoad() {
        let level = PWPhotoAuthorizationManager.currentLevel()
        accessLevel = level

        if level == .notDetermined {
            setLoading(true)
            PWPhotoAuthorizationManager.request { [weak self] newLevel in
                self?.handleAccessLevel(newLevel)
            }
        } else {
            handleAccessLevel(level)
        }
    }

    private func handleAccessLevel(_ level: PWPhotoAccessLevel) {
        accessLevel = level
        setLoading(false)
        filterBarButtonItem?.isEnabled = level.canReadLibrary
        sortBarButtonItem?.isEnabled = level.canReadLibrary
        ownTopBar.setControlsEnabled(level.canReadLibrary)

        switch level {
        case .authorized, .limited:
            permissionOverlay.isHidden = true
            collectionView.isHidden = false
            selectionBar.isHidden = false
            limitedBanner.isHidden = level != .limited
            loadAlbums()
            reloadAll()

        case .denied, .restricted:
            limitedBanner.isHidden = true
            progressRow.isHidden = true
            resetAlbums()
            showPermissionOverlay(denied: true)

        case .notDetermined:
            showPermissionOverlay(denied: false)
        }
    }

    private func showPermissionOverlay(denied: Bool) {
        collectionView.isHidden = true
        selectionBar.isHidden = true
        emptyStateView.isHidden = true
        permissionOverlay.isHidden = false

        var actions: [PWStatusOverlayView.Action] = [
            .init(title: "去设置开启", isPrimary: true) {
                PWPhotoAuthorizationManager.openSystemSettings()
            },
            .init(title: "使用系统选择器", isPrimary: false) { [weak self] in
                self?.presentSystemPicker()
            }
        ]
        if !denied {
            actions.removeFirst()
        }

        permissionOverlay.configure(
            icon: "photo.on.rectangle.angled",
            title: denied ? "无法访问相册" : "需要相册权限",
            message: denied
                ? "请在系统设置中允许访问照片。也可以临时使用系统选择器，但系统选择器不支持筛选和排序。"
                : "读取相册需要你的授权，授权后即可按类型、时间、大小筛选。",
            actions: actions
        )
    }

    @objc private func handleDidBecomeActive() {
        guard isViewLoaded else { return }
        let level = PWPhotoAuthorizationManager.currentLevel()
        if level != accessLevel {
            handleAccessLevel(level)
        }
    }

    @objc private func manageLimitedAccessTapped() {
        PWPhotoAuthorizationManager.presentLimitedLibraryPicker(from: self)
    }

    // MARK: - 数据流水线

    private func reloadAll() {
        guard accessLevel.canReadLibrary else { return }
        sizeProvider.cancelBatchStatistics()
        isSizeStatisticsRunning = false
        setLoading(true)

        repository.fetchItems(filter: filter, album: selectedAlbum) { [weak self] _ in
            guard let self else { return }
            self.setLoading(false)
            // 先启动大小统计再刷新列表，避免大小筛选时先闪一下"空结果"
            self.startSizeStatistics()
            self.applyVisible()
            self.validateSelection()
        }
    }

    private func applyVisible() {
        let items = repository.visibleItems(filter: filter, sort: sort)
        let ids = items.map(\.id)

        visibleIDs = ids
        updateNavigationTitle()
        updateEmptyState()

        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        snapshot.appendSections([.main])
        snapshot.appendItems(ids, toSection: .main)
        // 统计大小期间列表可能频繁刷新，关掉动画避免来回跳
        dataSource.apply(snapshot, animatingDifferences: false)

        refreshVisibleSizeLabels()
        pushDataToPreviewIfNeeded()
    }

    private func startSizeStatistics() {
        let missingAssets = repository.assetsMissingSize()
        guard !missingAssets.isEmpty else {
            progressRow.isHidden = true
            isSizeStatisticsRunning = false
            return
        }

        // 只有筛选或排序真的依赖大小时才显示进度条，否则后台默默补全即可
        let showsProgress = filter.hasSizeCondition || sort.field == .size
        isSizeStatisticsRunning = true
        progressRow.isHidden = !showsProgress
        progressView.progress = 0
        progressLabel.text = "正在统计文件大小 0/\(missingAssets.count)"
        updateEmptyState()

        sizeProvider.startBatchStatistics(for: missingAssets, chunkSize: 100) { [weak self] progress in
            guard let self else { return }

            self.repository.applySizes(progress.sizes)

            if showsProgress {
                self.progressView.progress = Float(progress.completed) / Float(max(progress.total, 1))
                self.progressLabel.text = "正在统计文件大小 \(progress.completed)/\(progress.total)"
                self.scheduleSizeDrivenRefresh()
            } else {
                self.refreshVisibleSizeLabels()
            }
            self.updateSelectionBar()
        } onFinish: { [weak self] in
            guard let self else { return }
            self.isSizeStatisticsRunning = false
            self.progressRow.isHidden = true
            self.applyVisible()
            self.updateEmptyState()
        }
    }

    private func scheduleSizeDrivenRefresh() {
        guard !sizeDrivenRefreshScheduled else { return }
        sizeDrivenRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.sizeDrivenRefreshScheduled = false
            self.applyVisible()
        }
    }

    /// 后台补到大小后只改文字，不重新加载图片。
    private func refreshVisibleSizeLabels() {
        let visibleSet = Set(visibleIDs)
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard indexPath.item < visibleIDs.count,
                  visibleSet.contains(visibleIDs[indexPath.item]),
                  let cell = collectionView.cellForItem(at: indexPath) as? PWMediaPickerCell,
                  let item = repository.item(withID: visibleIDs[indexPath.item]) else { continue }
            cell.updateFileSize(item.fileSize)
        }
    }

    private func requestSizeIfNeeded(for item: PWMediaItem) {
        guard item.fileSize == nil, !sizeRequestsInFlight.contains(item.id) else { return }
        sizeRequestsInFlight.insert(item.id)

        sizeProvider.requestSize(for: item.asset) { [weak self] id, size in
            guard let self else { return }
            self.sizeRequestsInFlight.remove(id)
            guard let size else { return }

            self.repository.applySizes([id: size])
            self.refreshVisibleSizeLabels()
            self.updateSelectionBar()
        }
    }

    /// 相册里被删掉的资源要从已选列表里摘掉，否则"完成"会返回失效的 asset。
    private func validateSelection() {
        let ids = selectionStore.selectedIDs
        guard !ids.isEmpty else { return }

        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var validIDs: Set<String> = []
        result.enumerateObjects { asset, _, _ in
            validIDs.insert(asset.localIdentifier)
        }

        let missing = Set(ids).subtracting(validIDs)
        if !missing.isEmpty {
            // store 会自动发通知，列表样式和底部栏靠观察者刷新
            selectionStore.remove(ids: missing)
        }
    }

    // MARK: - 排序 / 筛选

    private func makeSortMenu() -> UIMenu {
        let fieldActions = PWSortField.allCases.map { field in
            UIAction(title: field.title, state: sort.field == field ? .on : .off) { [weak self] _ in
                self?.changeSort(field: field)
            }
        }

        let directionActions = [
            UIAction(title: sort.field.descendingTitle, state: sort.ascending ? .off : .on) { [weak self] _ in
                self?.changeSort(ascending: false)
            },
            UIAction(title: sort.field.ascendingTitle, state: sort.ascending ? .on : .off) { [weak self] _ in
                self?.changeSort(ascending: true)
            }
        ]

        return UIMenu(title: "排序", children: [
            UIMenu(title: "", options: .displayInline, children: fieldActions),
            UIMenu(title: "", options: .displayInline, children: directionActions)
        ])
    }

    private func changeSort(field: PWSortField? = nil, ascending: Bool? = nil) {
        if let field { sort.field = field }
        if let ascending { sort.ascending = ascending }

        // UIMenu 创建后是静态的，改完必须重新生成，打勾状态才会动
        let menu = makeSortMenu()
        sortBarButtonItem?.menu = menu
        ownTopBar.updateSortMenu(menu)

        if sort.field == .size, !isSizeStatisticsRunning {
            startSizeStatistics()
        }
        applyVisible()

        let top = CGPoint(x: 0, y: -collectionView.adjustedContentInset.top)
        collectionView.setContentOffset(top, animated: true)
    }

    @objc private func filterTapped() {
        let controller = PWFilterViewController(filter: filter)
        controller.onApply = { [weak self] newFilter in
            guard let self else { return }
            self.filter = newFilter
            self.updateFilterButton()
            self.reloadAll()
        }
        controller.modalPresentationStyle = .pageSheet
        if let sheet = controller.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 16
        }
        present(controller, animated: true)
    }

    private func updateFilterButton() {
        let iconName = filter.isActive
            ? "line.3.horizontal.decrease.circle.fill"
            : "line.3.horizontal.decrease.circle"
        filterBarButtonItem?.image = UIImage(systemName: iconName)
        filterBarButtonItem?.tintColor = filter.isActive ? .systemBlue : nil
        filterBarButtonItem?.accessibilityLabel = filter.isActive ? "筛选（已生效）" : "筛选"
        ownTopBar.updateFilterState(isActive: filter.isActive)
    }

    private func clearFilter() {
        filter = PWMediaFilter()
        updateFilterButton()
        reloadAll()
    }

    // MARK: - 选择

    private func toggleSelection(id: String) {
        switch selectionStore.toggle(id) {
        case .rejectedLimit:
            notifySelectionLimit()
        case .selected, .deselected:
            // 状态变化会通过 PWSelectionStore 的通知广播给列表和预览页，这里不用手动刷新
            break
        }
    }

    private func refreshVisibleSelectionStyles() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard indexPath.item < visibleIDs.count,
                  let cell = collectionView.cellForItem(at: indexPath) as? PWMediaPickerCell else { continue }
            let id = visibleIDs[indexPath.item]
            cell.updateSelection(index: selectionStore.order(of: id))
        }
    }

    private func updateSelectionBar() {
        var totalBytes: Int64 = 0
        var unknownCount = 0
        for id in selectionStore.selectedIDs {
            // 已选项可能被当前筛选排除，repository 查不到就退回大小缓存
            if let size = repository.item(withID: id)?.fileSize ?? sizeProvider.cachedSize(for: id) {
                totalBytes += size
            } else {
                unknownCount += 1
            }
        }
        selectionBar.update(count: selectionStore.count,
                            totalBytes: totalBytes,
                            unknownSizeCount: unknownCount)
    }

    /// 按选择顺序取出资源。
    /// 不能用 repository 查，因为它只有当前筛选命中的项，改了筛选就会漏掉之前选的。
    private func assetsForSelection() -> [PHAsset] {
        let ids = selectionStore.selectedIDs
        guard !ids.isEmpty else { return [] }

        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var byID: [String: PHAsset] = [:]
        result.enumerateObjects { asset, _, _ in
            byID[asset.localIdentifier] = asset
        }
        // fetch 不保证按传入顺序返回，这里按选择顺序重排
        return ids.compactMap { byID[$0] }
    }

    private func finishSelection() {
        let assets = assetsForSelection()
        guard !assets.isEmpty else { return }
        onFinish?(assets)

        guard configuration.automaticallyDismissOnFinish else { return }
        closeSelf()
    }

    // MARK: - 预览

    /// 打开预览。
    /// - Parameters:
    ///   - mode: .all 是当前筛选排序后的完整列表，.selectedOnly 只预览已选项
    ///   - startIndex: 定位到第几项，默认第一项
    private func openPreview(mode: PWPreviewContext.Mode, startIndex: Int = 0) {
        let previewItems: [PWMediaItem]
        switch mode {
        case .all:
            previewItems = repository.visibleItems(filter: filter, sort: sort)
        case .selectedOnly:
            // 已选项可能被当前筛选排除，必须用全量查询，不能只查 repository
            previewItems = selectionStore.selectedIDs.compactMap { itemIgnoringFilter(for: $0) }
        }
        guard !previewItems.isEmpty else { return }

        previewMode = mode
        let context = PWPreviewContext(
            mode: mode,
            items: previewItems,
            startIndex: min(max(startIndex, 0), previewItems.count - 1),
            store: selectionStore,
            fileSizeProvider: sizeProvider,
            imageManager: imageManager,
            itemLookup: { [weak self] id in
                guard let self else { return nil }
                return self.itemIgnoringFilter(for: id)
            }
        )

        let controller = PWMediaPreviewViewController(context: context, delegate: self)
        previewController = controller
        present(controller, animated: true)
    }

    /// 按 id 查资源，不受当前筛选影响。
    /// repository 只保留当前筛选命中的项，改过类型或时间段之后要查这里。
    private func itemIgnoringFilter(for id: String) -> PWMediaItem? {
        if let item = repository.item(withID: id) { return item }
        if let cached = archivedItems[id] { return cached }

        let result = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = result.firstObject else { return nil }
        let item = PWMediaItem(asset: asset, fileSize: sizeProvider.cachedSize(for: id))
        archivedItems[id] = item
        return item
    }

    /// 预览页还开着时，把最新的数据推给它。相册变化、筛选变化后调用。
    private func pushDataToPreviewIfNeeded() {
        guard let previewController else { return }

        let items: [PWMediaItem]
        switch previewMode {
        case .all:
            items = repository.visibleItems(filter: filter, sort: sort)
        case .selectedOnly:
            items = selectionStore.selectedIDs.compactMap { itemIgnoringFilter(for: $0) }
        }
        previewController.update(items: items)
    }

    /// 预览关掉后回到列表，滚到刚才看的那一项。
    private func focusPendingPreviewItemIfNeeded() {
        guard let id = pendingPreviewFocusID else { return }
        pendingPreviewFocusID = nil
        guard let index = visibleIDs.firstIndex(of: id) else { return }

        let indexPath = IndexPath(item: index, section: 0)
        guard !collectionView.indexPathsForVisibleItems.contains(indexPath) else { return }
        collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
    }

    @objc private func cancelTapped() {
        onCancel?()
        guard configuration.automaticallyDismissOnFinish else { return }
        closeSelf()
    }

    private func closeSelf() {
        if let navigationController, navigationController.viewControllers.first !== self {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    private func notifySelectionLimit() {
        let now = CACurrentMediaTime()
        guard now - lastLimitFeedbackTime > 0.8 else { return }
        lastLimitFeedbackTime = now

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        showToast("最多只能选择 \(configuration.maxSelectionCount) 项")
    }

    private func showToast(_ text: String) {
        toastView?.removeFromSuperview()

        let container = UIView()
        container.backgroundColor = UIColor.label.withAlphaComponent(0.88)
        container.layer.cornerRadius = 14
        container.alpha = 0
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = text
        label.textColor = .systemBackground
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        view.addSubview(container)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),
            container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            container.bottomAnchor.constraint(equalTo: selectionBar.topAnchor, constant: -12)
        ])

        toastView = container
        UIView.animate(withDuration: 0.18, animations: {
            container.alpha = 1
        }, completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 1.4, options: [], animations: {
                container.alpha = 0
            }, completion: { _ in
                container.removeFromSuperview()
            })
        })
    }

    // MARK: - 系统选择器兜底

    private func presentSystemPicker() {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.selectionLimit = self.configuration.maxSelectionCount
        configuration.filter = .any(of: [.images, .videos])
        configuration.selection = .ordered

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func showSystemPickerFailure() {
        let alert = UIAlertController(title: "无法读取所选项目",
                                      message: "系统选择器没有返回相册资源标识，可能没有相册权限。请到系统设置里授权后重试。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .default))
        present(alert, animated: true)
    }

    // MARK: - 其它

    private func setLoading(_ loading: Bool) {
        isLoading = loading
        if loading {
            loadingIndicator.startAnimating()
            emptyStateView.isHidden = true
        } else {
            loadingIndicator.stopAnimating()
        }
    }

    private func updateNavigationTitle() {
        // 相册名在前；类型筛选生效时补个后缀，例如「最近项目 · 视频 (12)」
        let typeSuffix = filter.type == .all ? "" : " · \(filter.type.title)"
        let text = "\(selectedAlbum.title)\(typeSuffix) (\(visibleIDs.count))"
        title = text
        // 系统导航栏用 titleView，没有导航栏时用自带顶栏，两边都要同步
        albumTitleButton.setAlbumTitle(text)
        ownTopBar.setTitle(text)
    }

    // MARK: - 相册

    /// 读相册列表。数量统计在后台做，回来后再建菜单。
    private func loadAlbums() {
        PWAlbumService.fetchAlbums { [weak self] albums in
            guard let self, !albums.isEmpty else { return }
            self.albums = albums
            if self.syncSelectedAlbum() {
                // 之前选的相册被删了，退回了「全部」，数据得按新范围重拉
                self.reloadAll()
            }
            self.updateAlbumMenu()
            self.updateNavigationTitle()
        }
    }

    /// 列表刷新后按 id 重新对上选中项；找不到就退回「全部」。
    /// - Returns: 是否发生了「选中相册消失」的降级，调用方据此决定要不要重拉数据。
    @discardableResult
    private func syncSelectedAlbum() -> Bool {
        if let updated = albums.first(where: { $0.id == selectedAlbum.id }) {
            selectedAlbum = updated
            return false
        }
        selectedAlbum = albums[0]
        return true
    }

    /// 没权限时菜单收回成只有「全部」，不展示读不到的相册。
    private func resetAlbums() {
        albums = [.all(count: 0)]
        selectedAlbum = albums[0]
        updateAlbumMenu()
        updateNavigationTitle()
    }

    private func updateAlbumMenu() {
        let menu = makeAlbumMenu()
        albumTitleButton.updateMenu(menu)
        ownTopBar.updateAlbumMenu(menu)
    }

    private func makeAlbumMenu() -> UIMenu {
        let actions = albums.map { album in
            UIAction(title: album.title,
                     subtitle: "\(album.count)",
                     state: album.id == selectedAlbum.id ? .on : .off) { [weak self] _ in
                self?.selectAlbum(album)
            }
        }
        return UIMenu(title: "相册", children: actions)
    }

    private func selectAlbum(_ album: PWAlbum) {
        guard album.id != selectedAlbum.id else { return }

        selectedAlbum = album
        updateAlbumMenu()
        updateNavigationTitle()
        // 换相册相当于换数据源，先回到顶部，别停在上一批照片的滚动位置
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top),
                                        animated: false)
        reloadAll()
    }

    private func updateEmptyState() {
        let isEmpty = !isLoading && accessLevel.canReadLibrary && visibleIDs.isEmpty && !isSizeStatisticsRunning
        emptyStateView.isHidden = !isEmpty
        guard isEmpty else { return }

        let actions: [PWStatusOverlayView.Action]
        if filter.isActive {
            actions = [.init(title: "清除筛选", isPrimary: true) { [weak self] in
                self?.clearFilter()
            }]
        } else {
            actions = []
        }

        emptyStateView.configure(
            icon: "photo.on.rectangle.angled",
            title: "没有符合条件的照片或视频",
            message: filter.isActive ? "当前条件：\(filter.summaryText)" : "相册里还没有照片或视频",
            actions: actions
        )
    }

    private func registerLibraryObserver() {
        PHPhotoLibrary.shared().register(self)
    }

    private func scheduleReloadAfterLibraryChange() {
        reloadWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // 相册的增删、数量变化也在这条通知里，顺手刷一下菜单
            self.loadAlbums()
            self.reloadAll()
        }
        reloadWorkItem = workItem
        // 相册变化经常一次来好几条通知，防抖 0.3 秒只处理最后一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }

    private var thumbnailTargetSize: CGSize {
        let itemSize = (collectionView.collectionViewLayout as? UICollectionViewFlowLayout)?.itemSize
            ?? CGSize(width: 100, height: 100)
        let scale = max(collectionView.traitCollection.displayScale, 1)
        return CGSize(width: itemSize.width * scale, height: itemSize.height * scale)
    }

    private var thumbnailRequestOptions: PHImageRequestOptions {
        prefetchOptions
    }

    /// 预加载的 start 和 stop 要传同一份 options，避免取消时匹配不上。
    private lazy var prefetchOptions: PHImageRequestOptions = {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return options
    }()
}

// MARK: - UICollectionViewDelegate

extension PWMediaPickerViewController: UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // 点单元格其余区域：进预览，定位到这一项。
        // 右上角圆圈是独立的 UIControl，点它会拦在前面，不会走到这里。
        collectionView.deselectItem(at: indexPath, animated: false)
        guard indexPath.item < visibleIDs.count else { return }
        openPreview(mode: .all, startIndex: indexPath.item)
    }
}

// MARK: - 预加载

extension PWMediaPickerViewController: UICollectionViewDataSourcePrefetching {
    public func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let assets = indexPaths.compactMap { indexPath -> PHAsset? in
            guard indexPath.item < visibleIDs.count else { return nil }
            return repository.item(withID: visibleIDs[indexPath.item])?.asset
        }
        guard !assets.isEmpty else { return }
        imageManager.startCachingImages(for: assets,
                                       targetSize: thumbnailTargetSize,
                                       contentMode: .aspectFill,
                                       options: thumbnailRequestOptions)
    }

    public func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        let assets = indexPaths.compactMap { indexPath -> PHAsset? in
            guard indexPath.item < visibleIDs.count else { return nil }
            return repository.item(withID: visibleIDs[indexPath.item])?.asset
        }
        guard !assets.isEmpty else { return }
        imageManager.stopCachingImages(for: assets,
                                      targetSize: thumbnailTargetSize,
                                      contentMode: .aspectFill,
                                      options: thumbnailRequestOptions)
    }
}

// MARK: - 滑动多选

extension PWMediaPickerViewController: PWSwipeSelectionHandlerDelegate {
    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, isSelectedAt index: Int) -> Bool {
        guard index >= 0, index < visibleIDs.count else { return false }
        return selectionStore.isSelected(visibleIDs[index])
    }

    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, didBeginAt index: Int) {
        // 记下手势开始前的整份状态，反向滑回时用它恢复
        swipeSnapshot = Set(selectionStore.selectedIDs)
        swipeLastRange = nil
    }

    func swipeSelectionHandler(_ handler: PWSwipeSelectionHandler, didUpdateRange range: ClosedRange<Int>, selecting: Bool) {
        applySwipeSelection(range: range, selecting: selecting)
    }

    func swipeSelectionHandlerDidEnd(_ handler: PWSwipeSelectionHandler) {
        swipeLastRange = nil
    }

    private func applySwipeSelection(range: ClosedRange<Int>, selecting: Bool) {
        // 反向滑回时，把上一次范围里已经退出当前范围的项恢复成手势开始前的状态
        if let previous = swipeLastRange {
            for index in previous where !range.contains(index) {
                restoreSelection(at: index)
            }
        }

        for index in range {
            guard index >= 0, index < visibleIDs.count else { continue }
            let id = visibleIDs[index]

            if selecting {
                guard !selectionStore.isSelected(id) else { continue }
                if selectionStore.set(id, selected: true) == .rejectedLimit {
                    notifySelectionLimit()
                    break
                }
            } else {
                selectionStore.set(id, selected: false)
            }
        }

        swipeLastRange = range
        // 样式和底部栏由 store 的通知统一刷新，这里不再手动调
    }

    private func restoreSelection(at index: Int) {
        guard index >= 0, index < visibleIDs.count else { return }
        let id = visibleIDs[index]
        let shouldBeSelected = swipeSnapshot.contains(id)
        selectionStore.set(id, selected: shouldBeSelected)
    }
}

// MARK: - 选中状态

extension PWMediaPickerViewController: PWSelectionStoreObserver {
    func selectionDidChange(changedIDs: Set<String>, orderChanged: Bool) {
        if orderChanged {
            // 删掉中间某一项后，后面所有已选项的序号都要前移，只能全量刷可见格
            refreshVisibleSelectionStyles()
        } else {
            // 只是追加选中，按 id 精确刷新，滑动多选时每秒几十次也不会卡
            for indexPath in collectionView.indexPathsForVisibleItems {
                guard indexPath.item < visibleIDs.count,
                      changedIDs.contains(visibleIDs[indexPath.item]),
                      let cell = collectionView.cellForItem(at: indexPath) as? PWMediaPickerCell else { continue }
                cell.updateSelection(index: selectionStore.order(of: visibleIDs[indexPath.item]))
            }
        }
        updateSelectionBar()
    }
}

// MARK: - 相册变化

extension PWMediaPickerViewController: PHPhotoLibraryChangeObserver {
    public func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            self?.scheduleReloadAfterLibraryChange()
        }
    }
}

// MARK: - 预览回调

extension PWMediaPickerViewController: PWMediaPreviewDelegate {
    func previewDidMove(to itemID: String) {
        // 先记下来，等预览关掉、列表重新出现时再滚过去
        pendingPreviewFocusID = itemID
    }

    func previewDidFinish(selected: [PHAsset]) {
        guard !selected.isEmpty else { return }
        onFinish?(selected)

        guard configuration.automaticallyDismissOnFinish else {
            // 调用方要自己控制关闭时机，那至少先把预览收掉，回到列表
            previewController?.dismiss(animated: true)
            previewController = nil
            return
        }

        // 预览是 present 在列表页上的，得先把它收掉，再关列表页，否则会把列表页一起带走
        previewController?.dismiss(animated: false) { [weak self] in
            self?.previewController = nil
            self?.closeSelf()
        }
    }
}

// MARK: - 系统选择器回调

extension PWMediaPickerViewController: PHPickerViewControllerDelegate {
    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        let identifiers = results.compactMap(\.assetIdentifier)
        guard !identifiers.isEmpty else {
            if !results.isEmpty {
                showSystemPickerFailure()
            }
            return
        }

        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var assetsByID: [String: PHAsset] = [:]
        fetchResult.enumerateObjects { asset, _, _ in
            assetsByID[asset.localIdentifier] = asset
        }

        // 按用户点选顺序返回，fetch 结果的顺序不保证
        let assets = identifiers.compactMap { assetsByID[$0] }
        guard !assets.isEmpty else {
            showSystemPickerFailure()
            return
        }

        onFinish?(assets)
        if configuration.automaticallyDismissOnFinish {
            closeSelf()
        }
    }
}
