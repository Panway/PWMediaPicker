import Foundation

/// 选中状态变化的观察者。
/// 列表页和预览页都订阅它，两边就不用互相调用同步方法，状态永远一致。
protocol PWSelectionStoreObserver: AnyObject {
    /// - Parameters:
    ///   - changedIDs: 本次状态发生变化的 id 集合
    ///   - orderChanged: 为 true 表示所有已选项的序号都可能变了（删除中间项会导致后面全部前移）
    func selectionDidChange(changedIDs: Set<String>, orderChanged: Bool)
}

/// 选中状态的唯一来源，列表页和预览页共用同一个实例。
///
/// 为什么不用 collectionView.indexPathsForSelectedItems：
/// 筛选、排序之后 indexPath 会整体变化，只有 localIdentifier 是不变的。
final class PWSelectionStore {
    enum ToggleResult {
        case selected
        case deselected
        /// 已达上限，状态没变
        case rejectedLimit
    }

    /// 保持选择顺序，"完成"回调按这个顺序返回资源。
    private(set) var selectedIDs: [String] = []

    private var selectedSet: Set<String> = []

    /// 最多可选数量，0 表示不限制。由外部在打开页面时设置。
    var maxSelectionCount = 0

    /// 弱引用集合：观察者被释放后自动消失，忘记反注册也不会野指针。
    private let observers = NSHashTable<AnyObject>.weakObjects()

    var count: Int { selectedIDs.count }

    var isEmpty: Bool { selectedIDs.isEmpty }

    func isSelected(_ id: String) -> Bool {
        selectedSet.contains(id)
    }

    /// 返回 1 开始的序号，给单元格和顶栏右上角显示。
    func order(of id: String) -> Int? {
        guard let index = selectedIDs.firstIndex(of: id) else { return nil }
        return index + 1
    }

    // MARK: - 改动

    @discardableResult
    func toggle(_ id: String) -> ToggleResult {
        set(id, selected: !selectedSet.contains(id))
    }

    /// 滑动多选走这个方法：整段统一设置成同一个状态，而不是逐个 toggle。
    @discardableResult
    func set(_ id: String, selected: Bool) -> ToggleResult {
        dispatchPrecondition(condition: .onQueue(.main))

        if selected {
            // 已经是选中状态就直接返回，避免重复发通知
            guard !selectedSet.contains(id) else { return .selected }
            if maxSelectionCount > 0, selectedIDs.count >= maxSelectionCount {
                return .rejectedLimit
            }
            selectedIDs.append(id)
            selectedSet.insert(id)
            // 追加到末尾，已有项的序号不变，所以 orderChanged 为 false
            notify(changed: [id], orderChanged: false)
            return .selected
        } else {
            guard selectedSet.contains(id) else { return .deselected }
            selectedSet.remove(id)
            selectedIDs.removeAll { $0 == id }
            // 删掉中间某一项后，它后面的项序号全部前移，需要整体刷新
            notify(changed: [id], orderChanged: true)
            return .deselected
        }
    }

    /// 相册里这批资源被删了，从选中列表里摘掉。
    func remove(ids: Set<String>) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !ids.isEmpty else { return }

        let existing = ids.filter { selectedSet.contains($0) }
        guard !existing.isEmpty else { return }

        for id in existing { selectedSet.remove(id) }
        selectedIDs.removeAll { ids.contains($0) }
        notify(changed: Set(existing), orderChanged: true)
    }

    func removeAll() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !selectedIDs.isEmpty else { return }

        let all = Set(selectedIDs)
        selectedIDs.removeAll()
        selectedSet.removeAll()
        notify(changed: all, orderChanged: true)
    }

    // MARK: - 观察者

    func addObserver(_ observer: PWSelectionStoreObserver) {
        observers.add(observer)
    }

    func removeObserver(_ observer: PWSelectionStoreObserver) {
        observers.remove(observer)
    }

    private func notify(changed: Set<String>, orderChanged: Bool) {
        // allObjects 会返回被释放前的快照，这里只处理仍然存活的观察者
        for case let observer as PWSelectionStoreObserver in observers.allObjects {
            observer.selectionDidChange(changedIDs: changed, orderChanged: orderChanged)
        }
    }
}
