import Foundation

/// Extracts bounded trailing Han context (at most 16 Han code points) from the host
/// editor's `documentContextBeforeInput`, respecting secure/private input gates.
public enum HostContextCollector {
    public static let maxHanCodePoints = 16

    public static func trailingHanContext(from beforeCursor: String?, isProtectedEditor: Bool = false) -> String {
        guard !isProtectedEditor, let beforeCursor, !beforeCursor.isEmpty else { return "" }
        var collected: [Unicode.Scalar] = []
        collected.reserveCapacity(maxHanCodePoints)
        for scalar in beforeCursor.unicodeScalars.reversed() {
            if PersonalContextPreferenceStore.isHanScalar(scalar) {
                collected.append(scalar)
                if collected.count >= maxHanCodePoints { break }
            } else {
                break
            }
        }
        guard !collected.isEmpty else { return "" }
        return String(String.UnicodeScalarView(collected.reversed()))
    }
}
