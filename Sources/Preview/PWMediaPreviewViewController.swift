import Photos
import UIKit

/// 预览页容器：横向分页 + 顶部栏 + 底部栏。
///
/// 设计约束（来自任务书）：
/// - 不持有列表页控制器，只通过 PWPreviewContext 和 PWMediaPreviewDelegate 沟通；
/// - 不自己存选中状态，一律读写 PWSelectionStore；
/// - 任何时刻只有一个 AVPlayer，翻页/切后台/关闭都要停掉。
final class PWMediaPreviewViewController: UIViewController {

    private enum Section {
        case main
    }

    private let context: PWPreviewContext
    private weak var delegate: PWMediaPreviewDelegate?

    private var items: [PWMediaItem]
    private var itemByID: [String: PWMediaItem]
    private var currentIndex: Int

    private lazy var collectionView: UICollectionView = makeCollectionView()
    private var dataSource: UICollectionViewDiffableDataSource<Section, String>!
    private let topBar = PWPreviewTopBar()
    private lazy var bottomBar = PWPreviewBottomBar(imageManager: context.imageManager)
    private let playerCoordinator = PWPreviewPlayerCoordinator()

    /// 工具栏是否可见。单击切换，视频播放时 3 秒后自动隐藏。
    private var barsVisible = true
    private var autoHideWorkItem: DispatchWorkItem?
    /// 只允许第一次布局时定位，之后旋转要用手势结束后的定位逻辑
    private var didPerformInitialScroll = false

    /// 视频控制条需要让开的底部高度（= 预览底栏高度 + 一点间距）。
    /// 底栏本身就压着 Home 指示条，所以让开底栏就等于让开了安全区。
    private var videoControlsBottomInset: CGFloat = 16

    // MARK: - 生命周期

    init(context: PWPreviewContext, delegate: PWMediaPreviewDelegate?) {
        self.context = context
        self.delegate = delegate
        self.items = context.items
        self.itemByID = Dictionary(uniqueKeysWithValues: context.items.map { ($0.id, $0) })
        self.currentIndex = PWPreviewMath.clampedIndex(context.startIndex, itemCount: context.items.count)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        // 预览固定黑色底，不跟随浅色模式
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        context.store.removeObserver(self)
        playerCoordinator.stopAndRelease()
        context.imageManager.stopCachingImagesForAllAssets()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupCollectionView()
        setupBars()
        setupPlayerCallbacks()

        context.store.addObserver(self)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)

        updateCurrentPage()
        updateSelectionUI()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // item 大小必须等于可见区域，否则分页会错位
        if let layout = collectionView.collectionViewLayout as? UICollectionViewFlowLayout,
           layout.itemSize != collectionView.bounds.size,
           collectionView.bounds.width > 0 {
            layout.itemSize = collectionView.bounds.size
            layout.invalidateLayout()
        }

        // 底栏高度会随缩略图条出现/消失变化，每次布局都重新对齐一次
        updateVideoControlsBottomInset()

        guard !didPerformInitialScroll, collectionView.bounds.width > 0, !items.isEmpty else { return }
        didPerformInitialScroll = true
        scrollToCurrent(animated: false)
        // 首屏单元格到这一步才真正存在，viewDidLoad 里那次刷新拿不到 cell，
        // 所以定位完必须再刷一次，否则一进来就是视频页也不会自动播放
        updateCurrentPage()
    }

    /// 让视频控制条浮在预览底栏上方，别压到底栏文字和 Home 指示条上。
    private func updateVideoControlsBottomInset() {
        guard bottomBar.bounds.height > 0 else { return }
        let inset = view.bounds.maxY - bottomBar.frame.minY + 12
        guard abs(inset - videoControlsBottomInset) > 0.5 else { return }
        videoControlsBottomInset = inset
        for case let cell as PWPreviewVideoCell in collectionView.visibleCells {
            cell.setControlsBottomInset(inset)
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        let index = currentIndex
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            // 旋转后单元格尺寸变了，重新定位到原来那一项
            self.currentIndex = PWPreviewMath.clampedIndex(index, itemCount: self.items.count)
            self.collectionView.collectionViewLayout.invalidateLayout()
            self.scrollToCurrent(animated: false)
        }
    }

    // 状态栏跟着工具栏一起显隐
    override var prefersStatusBarHidden: Bool { !barsVisible }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    // 无障碍：双指划 Z 关闭预览
    override func accessibilityPerformEscape() -> Bool {
        closePreview()
        return true
    }

    // MARK: - 搭建

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.itemSize = CGSize(width: 1, height: 1)

        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.isPagingEnabled = true
        view.alwaysBounceVertical = false
        view.showsHorizontalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.backgroundColor = .clear
        view.delegate = self
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    private func setupCollectionView() {
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        collectionView.register(PWPreviewImageCell.self,
                                forCellWithReuseIdentifier: PWPreviewImageCell.reuseIdentifier)
        collectionView.register(PWPreviewVideoCell.self,
                                forCellWithReuseIdentifier: PWPreviewVideoCell.reuseIdentifier)

        dataSource = UICollectionViewDiffableDataSource<Section, String>(
            collectionView: collectionView
        ) { [weak self] collectionView, indexPath, id in
            guard let self, let item = self.itemByID[id] else { return nil }

            if item.isVideo {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PWPreviewVideoCell.reuseIdentifier,
                                                              for: indexPath) as! PWPreviewVideoCell
                cell.configure(item: item, imageManager: self.context.imageManager)
                // 新建的单元格还没参与布局，先把当前底栏高度给它，免得控制条先压到底栏上再跳一下
                cell.setControlsBottomInset(self.videoControlsBottomInset)
                cell.onSingleTap = { [weak self] in self?.toggleBars() }
                cell.onTogglePlayPause = { [weak self] in self?.playerCoordinator.togglePlayPause() }
                cell.onSeek = { [weak self] fraction in self?.playerCoordinator.seek(toFraction: fraction) }
                cell.onRetry = { [weak self] in self?.retryVideo(at: indexPath.item) }
                return cell
            }

            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PWPreviewImageCell.reuseIdentifier,
                                                          for: indexPath) as! PWPreviewImageCell
            cell.configure(item: item, imageManager: self.context.imageManager)
            cell.onSingleTap = { [weak self] in self?.toggleBars() }
            return cell
        }

        applySnapshot(animated: false)
    }

    private func setupBars() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.onBack = { [weak self] in self?.closePreview() }
        topBar.onToggleSelection = { [weak self] in self?.toggleCurrentSelection() }
        view.addSubview(topBar)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.onFinish = { [weak self] in self?.finishPreview() }
        bottomBar.thumbStrip.onSelect = { [weak self] id in self?.jump(to: id) }
        view.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            // 顶栏从屏幕顶一直铺到安全区下方 46 点，状态栏区域也被渐变盖住
            topBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 46),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupPlayerCallbacks() {
        playerCoordinator.onTimeChange = { [weak self] current, duration in
            guard let self, let item = self.currentItem, item.isVideo,
                  let cell = self.videoCell(at: self.currentIndex) else { return }
            cell.updateTime(current: current, duration: duration)
        }
        playerCoordinator.onPlaybackStateChange = { [weak self] playing in
            guard let self else { return }
            guard let cell = self.videoCell(at: self.currentIndex) else { return }
            if playing {
                cell.showPlaying()
                self.scheduleAutoHideBars()
            } else {
                cell.showPaused()
                self.cancelAutoHideBars()
            }
        }
    }

    // MARK: - 数据

    private func applySnapshot(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        snapshot.appendSections([.main])
        snapshot.appendItems(items.map(\.id), toSection: .main)
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private var currentItem: PWMediaItem? {
        guard currentIndex >= 0, currentIndex < items.count else { return nil }
        return items[currentIndex]
    }

    private var currentItemID: String? { currentItem?.id }

    /// 相册变化后由列表页调用，传入新的数据快照。
    func update(items newItems: [PWMediaItem]) {
        let previousID = currentItemID
        let previousIndex = currentIndex

        items = newItems
        itemByID = Dictionary(uniqueKeysWithValues: newItems.map { ($0.id, $0) })

        guard let newIndex = PWPreviewMath.indexAfterUpdate(previousID: previousID,
                                                         previousIndex: previousIndex,
                                                         newIDs: newItems.map(\.id)) else {
            // 数据空了，没什么可预览的，直接关掉
            closePreview()
            return
        }

        currentIndex = newIndex
        applySnapshot(animated: false)

        // diffable 应用完要等下一帧布局，这里先按索引定位，再让系统自己校正
        collectionView.layoutIfNeeded()
        scrollToCurrent(animated: false)
        updateCurrentPage()
        updateSelectionUI()
    }

    // MARK: - 分页

    private func scrollToCurrent(animated: Bool) {
        guard !items.isEmpty, currentIndex < items.count else { return }
        let indexPath = IndexPath(item: currentIndex, section: 0)
        collectionView.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: animated)
        // scrollToItem 只是改了 contentOffset，目标单元格要等下一次布局才创建出来，
        // 这里立刻逼一次布局，调用方紧接着取 cell 才不会拿到 nil
        collectionView.layoutIfNeeded()
    }

    private func updateCurrentPage() {
        guard let item = currentItem else { return }

        // 页码：selectedOnly 模式总数是进入时的已选数量，这里直接用当前数据量
        let pageText = "\(currentIndex + 1) / \(items.count)"
        topBar.update(pageText: pageText,
                      isSelected: context.store.isSelected(item.id),
                      order: context.store.order(of: item.id))

        bottomBar.updateInfo(infoText(for: item))
        updateThumbStrip()

        // 通知列表页滚动到对应位置
        delegate?.previewDidMove(to: item.id)

        // 翻页后处理视频：当前是视频就自动播，不是就把上一个停掉
        syncPlaybackForCurrentPage()

        // 预加载前后各一页
        startCachingNeighbors()
    }

    /// 按当前页的类型同步播放状态。
    ///
    /// 只在"当前项是图片"时停播放器：当前项是视频但 cell 还没创建时不能停，
    /// 否则翻到视频页会先停再起，白等一轮。
    ///
    /// - Parameter displayedCell: `willDisplay` 回调里直接传进来的 cell。
    ///   那一刻单元格还没进 visibleCells，用 `cellForItem(at:)` 会拿到 nil。
    private func syncPlaybackForCurrentPage(displayedCell: PWPreviewVideoCell? = nil) {
        guard let item = currentItem else { return }
        guard item.isVideo else {
            playerCoordinator.stopAndRelease()
            return
        }
        guard let cell = displayedCell ?? videoCell(at: currentIndex) else { return }
        cell.setControlsBottomInset(videoControlsBottomInset)
        // 控制条跟着工具栏走：翻到视频页时就该看见，不用先点一下屏幕
        cell.setControlsVisible(barsVisible)
        playerCoordinator.play(asset: item.asset, id: item.id, in: cell)
    }

    private func infoText(for item: PWMediaItem) -> String {
        var parts: [String] = []
        parts.append(item.asset.creationDate == nil ? "时间未知" : PWMediaFormatters.dateText(for: item.creationDate))
        parts.append(PWMediaFormatters.byteText(item.fileSize))
        if item.isVideo {
            parts.append("▶ " + PWMediaFormatters.durationText(item.duration))
        }
        return parts.joined(separator: "  ·  ")
    }

    private func videoCell(at index: Int) -> PWPreviewVideoCell? {
        guard index >= 0, index < items.count else { return nil }
        return collectionView.cellForItem(at: IndexPath(item: index, section: 0)) as? PWPreviewVideoCell
    }

    private func retryVideo(at index: Int) {
        guard index >= 0, index < items.count, let cell = videoCell(at: index) else { return }
        let item = items[index]
        playerCoordinator.stopAndRelease()
        playerCoordinator.play(asset: item.asset, id: item.id, in: cell)
    }

    /// 只预缓存当前页前后各一项的屏幕尺寸图。
    private func startCachingNeighbors() {
        context.imageManager.stopCachingImagesForAllAssets()

        let targets = [currentIndex - 1, currentIndex, currentIndex + 1]
            .filter { $0 >= 0 && $0 < items.count }
            .map(\.self)
        guard !targets.isEmpty else { return }

        let scale = view.window?.screen.scale ?? UIScreen.main.scale
        let size = CGSize(width: view.bounds.width * scale, height: view.bounds.height * scale)
        let assets = targets.map { items[$0].asset }

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        context.imageManager.startCachingImages(for: assets,
                                                targetSize: size,
                                                contentMode: .aspectFit,
                                                options: options)
    }

    private func jump(to id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        currentIndex = index
        scrollToCurrent(animated: false)
        updateCurrentPage()
    }

    // MARK: - 工具栏显隐

    private func toggleBars() {
        setBarsVisible(!barsVisible, animated: true)
    }

    private func setBarsVisible(_ visible: Bool, animated: Bool) {
        barsVisible = visible
        let changes = {
            self.topBar.alpha = visible ? 1 : 0
            self.bottomBar.alpha = visible ? 1 : 0
        }
        if animated {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut], animations: changes)
        } else {
            changes()
        }
        setNeedsStatusBarAppearanceUpdate()

        // 视频控制条跟着工具栏一起显隐
        if let cell = videoCell(at: currentIndex) {
            cell.setControlsVisible(visible)
        }

        if visible, playerCoordinator.player?.timeControlStatus == .playing {
            scheduleAutoHideBars()
        } else if !visible {
            cancelAutoHideBars()
        }
    }

    /// 视频播放中工具栏显示 3 秒后自动隐藏，暂停时不隐藏。
    private func scheduleAutoHideBars() {
        cancelAutoHideBars()
        guard barsVisible, let item = currentItem, item.isVideo else { return }
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.playerCoordinator.player?.timeControlStatus == .playing else { return }
            self.setBarsVisible(false, animated: true)
        }
        autoHideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: workItem)
    }

    private func cancelAutoHideBars() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }

    // MARK: - 选择

    private func toggleCurrentSelection() {
        guard let item = currentItem else { return }

        switch context.store.toggle(item.id) {
        case .rejectedLimit:
            notifySelectionLimit()
        case .selected, .deselected:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        // 状态会通过 PWSelectionStore 的通知回到 updateSelectionUI
    }

    private func notifySelectionLimit() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        let limit = context.store.maxSelectionCount
        guard limit > 0 else { return }
        showToast("最多只能选择 \(limit) 项")
    }

    private func updateSelectionUI() {
        guard let item = currentItem else { return }
        topBar.update(pageText: "\(currentIndex + 1) / \(items.count)",
                      isSelected: context.store.isSelected(item.id),
                      order: context.store.order(of: item.id))

        var totalBytes: Int64 = 0
        var unknownCount = 0
        for id in context.store.selectedIDs {
            if let size = context.itemLookup(id)?.fileSize {
                totalBytes += size
            } else {
                unknownCount += 1
            }
        }
        bottomBar.updateSelection(count: context.store.count,
                                  totalBytes: totalBytes,
                                  unknownSizeCount: unknownCount)
        updateThumbStrip()
    }

    private func updateThumbStrip() {
        let thumbItems: [PWSelectedThumbItem] = context.store.selectedIDs.compactMap { id in
            // 已选集合里的项可能被当前筛选排除，需要用全量数据兜底查出来，才能显示缩略图
            guard let item = itemByID[id] ?? context.itemLookup(id) else { return nil }
            return PWSelectedThumbItem(id: id,
                                     asset: item.asset,
                                     isVideo: item.isVideo,
                                     isSelected: true,
                                     isCurrent: id == currentItemID,
                                     canJump: itemByID[id] != nil)
        }
        bottomBar.thumbStrip.update(items: thumbItems)
    }

    // MARK: - 完成 / 关闭

    private func finishPreview() {
        // 产品确认：0 项时按钮置灰，这里再挡一次，避免误触
        guard context.store.count > 0 else { return }
        let selected = context.store.selectedIDs.compactMap { context.itemLookup($0)?.asset }
        delegate?.previewDidFinish(selected: selected)
    }

    private func closePreview() {
        // 先通知列表页当前停在哪一项，列表才好滚动到位（P1 转场也要用这个位置）
        if let id = currentItemID {
            delegate?.previewDidMove(to: id)
        }
        dismiss(animated: true)
    }

    // MARK: - 通知

    @objc private func handleWillResignActive() {
        // 切后台、来电、锁屏都要停掉播放，否则会在后台出声
        playerCoordinator.stopAndRelease()
    }

    private func showToast(_ text: String) {
        let container = UIView()
        container.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        container.layer.cornerRadius = 14
        container.alpha = 0
        container.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = text
        label.textColor = .black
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
            container.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -16)
        ])

        UIView.animate(withDuration: 0.18, animations: {
            container.alpha = 1
        }, completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 1.2, options: [], animations: {
                container.alpha = 0
            }, completion: { _ in
                container.removeFromSuperview()
            })
        })
    }
}

// MARK: - 分页滚动

extension PWMediaPreviewViewController: UICollectionViewDelegate {
    /// 单元格真正上屏时才做最后一步准备。
    ///
    /// - 图片页：离开屏幕时图被清掉了，而重新上屏时 UICollectionView 可能直接复用
    ///   原 cell、不再回调数据源，这里必须补一次加载，否则整页黑屏；
    /// - 视频页：起播。diffable data source 的 apply 是异步的，`updateCurrentPage()`
    ///   被调用的那几次单元格可能都还没建出来（`cellForItem` 返回 nil），只靠它会出现
    ///   "视频页停在封面上、控制条也不出现"的情况。
    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        // 图片页重新上屏时不一定会再走数据源，这里补一次加载，否则会黑屏
        if let imageCell = cell as? PWPreviewImageCell {
            imageCell.reloadIfNeeded()
            return
        }
        guard indexPath.item == currentIndex, let videoCell = cell as? PWPreviewVideoCell else { return }
        updateVideoControlsBottomInset()
        syncPlaybackForCurrentPage(displayedCell: videoCell)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        syncCurrentIndexFromOffset()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        syncCurrentIndexFromOffset()
    }

    private func syncCurrentIndexFromOffset() {
        let pageWidth = collectionView.bounds.width
        let index = PWPreviewMath.pageIndex(contentOffsetX: collectionView.contentOffset.x,
                                          pageWidth: pageWidth,
                                          itemCount: items.count)
        guard index != currentIndex else { return }
        currentIndex = index
        updateCurrentPage()
        updateSelectionUI()
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        // 离开屏幕的页取消请求、断开播放器，控制在内存里的大图数量
        if let imageCell = cell as? PWPreviewImageCell {
            imageCell.cancelLoading()
        } else if let videoCell = cell as? PWPreviewVideoCell {
            videoCell.cancelLoading()
            if videoCell.representedID == playerCoordinator.currentID {
                playerCoordinator.stopAndRelease()
            }
        }
    }
}

// MARK: - 选中状态

extension PWMediaPreviewViewController: PWSelectionStoreObserver {
    func selectionDidChange(changedIDs: Set<String>, orderChanged: Bool) {
        // 预览页不需要 diff 哪些格子变了，直接刷顶栏、底栏和缩略图条，都是轻量操作
        updateSelectionUI()
    }
}
