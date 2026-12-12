import SwiftUI

extension Color {
    static let income = Color(hex: "#6FCF97")
    static let expense = Color(hex: "#EB5757")

    /// Shared tint for reserved amounts: the reservoir-card number and its
    /// progress-bar fill. Kept as a semantic token so both stay in sync.
    static let reserved = Color(hex: "#DEDEDE")
    static let unreserved = Color(hex: "#777777")

    /// Tint for used (spent) amounts: the leading "spent" sub-segment of a
    /// reserve's progress bar and the Activity table's Use rows.
    static let spent = Color(hex: "#56A3A6")

    /// Rank-spaced blue ramp for the reservoir Sources breakdown: position 0
    /// (largest balance) is #2F6FB0, position 1 (smallest) is #BFD7EE.
    static func sourceRamp(at position: Double) -> Color {
        let t = min(max(position, 0), 1)
        let dark: (r: Double, g: Double, b: Double) = (0x2F, 0x6F, 0xB0)
        let light: (r: Double, g: Double, b: Double) = (0xBF, 0xD7, 0xEE)
        func mix(_ a: Double, _ b: Double) -> Double { (a + (b - a) * t) / 255 }
        return Color(red: mix(dark.r, light.r), green: mix(dark.g, light.g), blue: mix(dark.b, light.b))
    }
}
