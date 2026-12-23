import SwiftUI

/// Design tokens. See docs/DESIGN.md.
enum Tokens {
    enum Radius {
        static let panel: CGFloat = 28
        static let tile: CGFloat = 16
        static let button: CGFloat = 10
        static let card: CGFloat = 16
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Size {
        static let browserIcon: CGFloat = 64
        static let tileWidth: CGFloat = 96
        static let menuBarIcon: CGFloat = 18
    }

    enum Motion {
        /// Every animation stays under 250 ms.
        static let appear = Animation.spring(response: 0.24, dampingFraction: 0.82)
        static let hover = Animation.spring(response: 0.18, dampingFraction: 0.8)
        static let morph = Animation.spring(response: 0.24, dampingFraction: 0.86)
    }

    /// The brand accent — the only custom colour — used sparingly (fallback ring, progress ring, icon).
    static let brandGradient = LinearGradient(
        colors: [Color(red: 0.16, green: 0.36, blue: 0.98), Color(red: 0.49, green: 0.29, blue: 0.95)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandBlue = Color(red: 0.16, green: 0.36, blue: 0.98)
    static let brandViolet = Color(red: 0.49, green: 0.29, blue: 0.95)
}
