import Foundation
import Photos

/// 已选项的管理器。
/// 不能用 collectionView.indexPathsForSelectedItems 存选中状态，因为筛选、排序后 indexPath 会变，只有 localIdentifier 不会变。
final class MediaSelectionStore {
    /// 保持选择顺序，"完成"回调按这个顺序返回资源。
    private(set) var orderedIDs: [String] = []
    /// 选中项的完整信息。即使被筛选条件过滤掉，也要保留在这里，底部栏的数量和总大小才不会跳。
    private var itemsByID: [String: MediaItem] = [:]
    private var positionByID: [String: Int] = [:]

    var count: Int { orderedIDs.count }
    var ids: [String] { orderedIDs }
    var orderedItems: [MediaItem] { orderedIDs.compactMap { itemsByID[$0] } }

    func contains(_ id: String) -> Bool {
        itemsByID[id] != nil
    }

    /// 返回 1 开始的序号，给单元格右上角显示。
    func position(of id: String) -> Int? {
        positionByID[id]
    }

    @discardableResult
    func select(_ item: MediaItem) -> Bool {
        guard itemsByID[item.id] == nil else { return false }
        orderedIDs.append(item.id)
        itemsByID[item.id] = item
        rebuildPositions()
        return true
    }

    func deselect(_ id: String) {
        guard itemsByID[id] != nil else { return }
        itemsByID[id] = nil
        orderedIDs.removeAll { $0 == id }
        rebuildPositions()
    }

    /// 批量统计出大小后同步选中项，保证底部总大小是实时的。
    func updateSizes(_ sizes: [String: Int64]) {
        guard !sizes.isEmpty else { return }
        for (id, size) in sizes where itemsByID[id] != nil {
            itemsByID[id]?.fileSize = size
        }
    }

    /// 相册变化后，被删除的资源要从选中列表里摘掉。
    func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            itemsByID[id] = nil
        }
        orderedIDs.removeAll { ids.contains($0) }
        rebuildPositions()
    }

    func removeAll() {
        orderedIDs.removeAll()
        itemsByID.removeAll()
        positionByID.removeAll()
    }

    func summary() -> (count: Int, totalBytes: Int64, unknownCount: Int) {
        var totalBytes: Int64 = 0
        var unknownCount = 0
        for item in orderedItems {
            if let size = item.fileSize {
                totalBytes += size
            } else {
                unknownCount += 1
            }
        }
        return (count: orderedIDs.count, totalBytes: totalBytes, unknownCount: unknownCount)
    }

    private func rebuildPositions() {
        positionByID.removeAll(keepingCapacity: true)
        positionByID.reserveCapacity(orderedIDs.count)
        for (index, id) in orderedIDs.enumerated() {
            positionByID[id] = index + 1
        }
    }
}
