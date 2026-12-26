import Foundation

public struct PageDescriptor: Sendable, Equatable, Hashable {
    public let index: Int
    public let width: Double
    public let height: Double

    public init(index: Int, width: Double, height: Double) {
        self.index = index
        self.width = width
        self.height = height
    }

    public var isPanoramic: Bool {
        width > height
    }
}

public struct PageSpread: Sendable, Equatable, Hashable {
    public let leftPageIndex: Int?
    public let rightPageIndex: Int?
    public let isPanoramicSingle: Bool

    public init(
        leftPageIndex: Int?,
        rightPageIndex: Int?,
        isPanoramicSingle: Bool = false
    ) {
        self.leftPageIndex = leftPageIndex
        self.rightPageIndex = rightPageIndex
        self.isPanoramicSingle = isPanoramicSingle
    }

    public var pageIndices: [Int] {
        [leftPageIndex, rightPageIndex].compactMap { $0 }
    }

    public var isDouble: Bool {
        leftPageIndex != nil && rightPageIndex != nil
    }
}

/// Calculates single and double-page spreads mimicking an open physical book.
public enum SpreadCalculator {
    public static func buildSpreads(
        pages: [PageDescriptor],
        direction: ReadingDirection,
        doublePageEnabled: Bool
    ) -> [PageSpread] {
        guard !pages.isEmpty else { return [] }

        let sorted = pages.sorted { $0.index < $1.index }
        if !doublePageEnabled {
            return sorted.map { page in
                PageSpread(
                    leftPageIndex: nil,
                    rightPageIndex: page.index,
                    isPanoramicSingle: page.isPanoramic
                )
            }
        }

        var spreads: [PageSpread] = []
        var cursor = 0

        // First page (cover) is always displayed alone: right in RTL (manga), left in LTR (comic).
        let first = sorted[cursor]
        if first.isPanoramic {
            spreads.append(PageSpread(leftPageIndex: nil, rightPageIndex: first.index, isPanoramicSingle: true))
        } else if direction == .rtl {
            spreads.append(PageSpread(leftPageIndex: nil, rightPageIndex: first.index, isPanoramicSingle: false))
        } else {
            spreads.append(PageSpread(leftPageIndex: first.index, rightPageIndex: nil, isPanoramicSingle: false))
        }
        cursor += 1

        while cursor < sorted.count {
            let current = sorted[cursor]
            if current.isPanoramic {
                spreads.append(PageSpread(leftPageIndex: nil, rightPageIndex: current.index, isPanoramicSingle: true))
                cursor += 1
                continue
            }

            if cursor + 1 < sorted.count {
                let next = sorted[cursor + 1]
                if next.isPanoramic {
                    // Show current alone, then next panoramic alone, re-pairing afterwards.
                    if direction == .rtl {
                        spreads.append(PageSpread(leftPageIndex: nil, rightPageIndex: current.index))
                    } else {
                        spreads.append(PageSpread(leftPageIndex: current.index, rightPageIndex: nil))
                    }
                    cursor += 1
                    continue
                }

                if direction == .rtl {
                    spreads.append(PageSpread(leftPageIndex: next.index, rightPageIndex: current.index))
                } else {
                    spreads.append(PageSpread(leftPageIndex: current.index, rightPageIndex: next.index))
                }
                cursor += 2
            } else {
                if direction == .rtl {
                    spreads.append(PageSpread(leftPageIndex: nil, rightPageIndex: current.index))
                } else {
                    spreads.append(PageSpread(leftPageIndex: current.index, rightPageIndex: nil))
                }
                cursor += 1
            }
        }

        return spreads
    }
}
