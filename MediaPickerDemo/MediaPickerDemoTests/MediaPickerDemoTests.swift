import XCTest
import MediaPicker

/// 只测纯逻辑：排序、筛选条件、格式化。
/// 这些不需要真实相册，跑起来快，也不会因为测试机没照片而失败。
final class MediaPickerDemoTests: XCTestCase {

    // MARK: - 排序

    private func key(_ id: String,
                     day: TimeInterval,
                     isVideo: Bool = false,
                     duration: TimeInterval = 0,
                     size: Int64? = nil) -> PWMediaSortKey {
        PWMediaSortKey(id: id,
                     creationDate: Date(timeIntervalSince1970: day * 86_400),
                     isVideo: isVideo,
                     duration: duration,
                     fileSize: size)
    }

    func testSortByDateDescendingIsDefault() {
        let keys = [key("a", day: 1), key("c", day: 3), key("b", day: 2)]
        let sorted = PWMediaSort().sortedKeys(keys)
        XCTAssertEqual(sorted.map(\.id), ["c", "b", "a"])
    }

    func testSortByDateAscending() {
        let keys = [key("a", day: 1), key("c", day: 3), key("b", day: 2)]
        let sorted = PWMediaSort(field: .date, ascending: true).sortedKeys(keys)
        XCTAssertEqual(sorted.map(\.id), ["a", "b", "c"])
    }

    func testSortBySizeKeepsUnknownLastInBothDirections() {
        let keys = [key("small", day: 1, size: 100),
                    key("unknown", day: 2, size: nil),
                    key("large", day: 3, size: 900)]

        let descending = PWMediaSort(field: .size, ascending: false).sortedKeys(keys)
        XCTAssertEqual(descending.map(\.id), ["large", "small", "unknown"])

        let ascending = PWMediaSort(field: .size, ascending: true).sortedKeys(keys)
        XCTAssertEqual(ascending.map(\.id), ["small", "large", "unknown"])
    }

    func testSortByDurationPutsImagesLastInBothDirections() {
        let keys = [
            key("image", day: 4, isVideo: false, size: 200),
            key("shortVideo", day: 2, isVideo: true, duration: 15, size: 300),
            key("longVideo", day: 3, isVideo: true, duration: 90, size: 400)
        ]

        let descending = PWMediaSort(field: .duration, ascending: false).sortedKeys(keys)
        XCTAssertEqual(descending.map(\.id), ["longVideo", "shortVideo", "image"])

        let ascending = PWMediaSort(field: .duration, ascending: true).sortedKeys(keys)
        XCTAssertEqual(ascending.map(\.id), ["shortVideo", "longVideo", "image"])
    }

    func testSortUsesIDAsStableTieBreaker() {
        let sameDay: TimeInterval = 10
        let keys = [key("b", day: sameDay), key("a", day: sameDay), key("c", day: sameDay)]
        let sorted = PWMediaSort(field: .date, ascending: false).sortedKeys(keys)
        XCTAssertEqual(sorted.map(\.id), ["a", "b", "c"])
    }

    // MARK: - 筛选

    func testFilterNormalizationIsIdempotentAndClampsEndOfDay() {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2024, month: 5, day: 1, hour: 14))!
        let end = calendar.date(from: DateComponents(year: 2024, month: 5, day: 3, hour: 9))!

        let once = PWMediaFilter(startDate: start, endDate: end).normalized(calendar: calendar)
        let twice = once.normalized(calendar: calendar)

        XCTAssertEqual(once, twice)
        XCTAssertEqual(calendar.component(.hour, from: once.startDate!), 0)
        XCTAssertEqual(calendar.component(.hour, from: once.endDate!), 23)
        XCTAssertEqual(calendar.component(.minute, from: once.endDate!), 59)
        XCTAssertEqual(calendar.component(.second, from: once.endDate!), 59)
    }

    func testFilterNormalizationSwapsReversedValues() {
        let calendar = Calendar(identifier: .gregorian)
        let early = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        let late = calendar.date(from: DateComponents(year: 2024, month: 2, day: 1))!

        let filter = PWMediaFilter(startDate: late, endDate: early, minSize: 500, maxSize: 100)
            .normalized(calendar: calendar)
        XCTAssertTrue(filter.startDate! < filter.endDate!)
        XCTAssertEqual(filter.minSize, 100)
        XCTAssertEqual(filter.maxSize, 500)
    }

    func testSizeFilterBoundariesAreInclusive() {
        let tenMB: Int64 = 10_000_000
        let hundredMB: Int64 = 100_000_000
        let filter = PWMediaFilter(minSize: tenMB, maxSize: hundredMB)

        XCTAssertTrue(filter.matchesSize(tenMB))
        XCTAssertTrue(filter.matchesSize(hundredMB))
        XCTAssertTrue(filter.matchesSize(50_000_000))
        XCTAssertFalse(filter.matchesSize(tenMB - 1))
        XCTAssertFalse(filter.matchesSize(hundredMB + 1))
        XCTAssertFalse(filter.matchesSize(nil), "开了大小筛选时，未知大小先隐藏")
    }

    func testSizeFilterWithoutConditionAcceptsUnknownSize() {
        let filter = PWMediaFilter()
        XCTAssertTrue(filter.matchesSize(nil))
        XCTAssertTrue(filter.matchesSize(123))
        XCTAssertFalse(filter.isActive)
    }

    func testFilterActivityFlags() {
        XCTAssertFalse(PWMediaFilter().isActive)
        XCTAssertTrue(PWMediaFilter(type: .video).isActive)
        XCTAssertTrue(PWMediaFilter(minSize: 1).isActive)
        XCTAssertTrue(PWMediaFilter(maxSize: 100).hasSizeCondition)
    }

    // MARK: - 格式化

    func testDurationText() {
        XCTAssertEqual(PWMediaFormatters.durationText(0), "00:00")
        XCTAssertEqual(PWMediaFormatters.durationText(83), "01:23")
        XCTAssertEqual(PWMediaFormatters.durationText(3_723), "1:02:03")
    }

    func testByteText() {
        XCTAssertEqual(PWMediaFormatters.byteText(nil), "--")
        XCTAssertEqual(PWMediaFormatters.byteText(0), "--")
        let text = PWMediaFormatters.byteText(12_300_000)
        XCTAssertNotEqual(text, "--")
        XCTAssertTrue(text.contains("MB"))
    }

    func testDateText() {
        var components = DateComponents()
        components.year = 2024
        components.month = 5
        components.day = 1
        components.hour = 14
        components.minute = 30
        let date = Calendar.current.date(from: components)!
        XCTAssertEqual(PWMediaFormatters.dateText(for: date), "2024-05-01 14:30")
    }

    func testSizeRangeText() {
        XCTAssertEqual(PWMediaFormatters.sizeRangeText(min: nil, max: nil), "不限大小")
        XCTAssertTrue(PWMediaFormatters.sizeRangeText(min: 10_000_000, max: 100_000_000).contains("–"))
    }
}
