import Foundation

public struct ParsedVolumeOrder: Sendable, Equatable, Hashable {
    public let displayOrder: Double
    public let volumeLabel: String
    public let isSpecial: Bool
    public let confidence: Double
    public let needsOrderReview: Bool

    public init(
        displayOrder: Double,
        volumeLabel: String,
        isSpecial: Bool,
        confidence: Double,
        needsOrderReview: Bool
    ) {
        self.displayOrder = displayOrder
        self.volumeLabel = volumeLabel
        self.isSpecial = isSpecial
        self.confidence = confidence
        self.needsOrderReview = needsOrderReview
    }
}

/// Extracts numeric reading order from manga/comic filenames (ES/EN) without mutating files.
public enum VolumeOrderParser {
    private static let specialKeywords = [
        "especial", "special", "extra", "omake", "bonus",
        "one-shot", "oneshot", "gaiden", "side story", "sidestory"
    ]

    /// High-confidence patterns with explicit prefix (Tomo, Volumen, Volume, Vol., Manga).
    private static let prefixedPattern = #"(?i)(?:tomo|volumen|volume|vol\.?|manga)\s*#?\s*(\d+(?:[.,]\d+)?)"#

    /// Leading numeric pattern such as `06 - Nombre` or `12.5_Titulo`.
    private static let leadingNumberPattern = #"^\s*(\d+(?:[.,]\d+)?)\s*(?:[-_.:\s]|$)"#

    /// Fallback trailing or isolated number (lower confidence).
    private static let fallbackNumberPattern = #"(?<!\d)(\d+(?:[.,]\d+)?)(?!\d)"#

    public static func parse(fileName: String, fallbackOrder: Double = 9_999) -> ParsedVolumeOrder {
        let baseName = stripExtension(from: fileName)
        let lowercased = baseName.lowercased()
        let matchedSpecial = specialKeywords.first { lowercased.contains($0) }

        if let number = firstCapturedNumber(in: baseName, pattern: prefixedPattern) {
            let label = matchedSpecial != nil
                ? "Especial \(formatNumber(number))"
                : "Tomo \(formatNumber(number))"
            return ParsedVolumeOrder(
                displayOrder: matchedSpecial != nil ? number + 0.01 : number,
                volumeLabel: label,
                isSpecial: matchedSpecial != nil,
                confidence: matchedSpecial != nil ? 0.90 : 0.98,
                needsOrderReview: false
            )
        }

        if let number = firstCapturedNumber(in: baseName, pattern: leadingNumberPattern) {
            let label = matchedSpecial != nil
                ? "Especial \(formatNumber(number))"
                : "Tomo \(formatNumber(number))"
            return ParsedVolumeOrder(
                displayOrder: matchedSpecial != nil ? number + 0.01 : number,
                volumeLabel: label,
                isSpecial: matchedSpecial != nil,
                confidence: matchedSpecial != nil ? 0.85 : 0.92,
                needsOrderReview: false
            )
        }

        if let special = matchedSpecial {
            let number = firstCapturedNumber(in: baseName, pattern: fallbackNumberPattern)
            let order = number.map { $0 + 0.01 } ?? (fallbackOrder + 0.5)
            let label = number.map { "\(special.capitalized) \(formatNumber($0))" } ?? special.capitalized
            return ParsedVolumeOrder(
                displayOrder: order,
                volumeLabel: label,
                isSpecial: true,
                confidence: number != nil ? 0.75 : 0.55,
                needsOrderReview: number == nil
            )
        }

        if let number = firstCapturedNumber(in: baseName, pattern: fallbackNumberPattern) {
            return ParsedVolumeOrder(
                displayOrder: number,
                volumeLabel: "Tomo \(formatNumber(number))",
                isSpecial: false,
                confidence: 0.65,
                needsOrderReview: true
            )
        }

        return ParsedVolumeOrder(
            displayOrder: fallbackOrder,
            volumeLabel: baseName,
            isSpecial: false,
            confidence: 0.15,
            needsOrderReview: true
        )
    }

    private static func stripExtension(from fileName: String) -> String {
        let url = URL(fileURLWithPath: fileName)
        let ext = url.pathExtension.lowercased()
        if ["cbz", "cbr", "pdf", "zip", "rar"].contains(ext) {
            return url.deletingPathExtension().lastPathComponent
        }
        return fileName
    }

    private static func firstCapturedNumber(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 2,
              let captureRange = Range(match.range(at: 1), in: text)
        else { return nil }

        let normalized = text[captureRange].replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private static func formatNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(value)
    }
}
