import Foundation

/// Natural alphanumeric comparator so `page_2.png` sorts before `page_10.png`.
public enum NaturalStringComparator {
    public static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.localizedStandardCompare(rhs)
    }

    public static func isOrderedBefore(_ lhs: String, _ rhs: String) -> Bool {
        compare(lhs, rhs) == .orderedAscending
    }

    public static func sorted(_ values: [String]) -> [String] {
        values.sorted { isOrderedBefore($0, $1) }
    }
}
