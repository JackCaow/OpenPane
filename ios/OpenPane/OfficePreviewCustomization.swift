import SwiftUI

/// Colors for the preview chrome. Rendered pages preserve the document's original colors.
public struct OfficePreviewTheme: Equatable {
    public let canvas: Color
    public let controlsBackground: Color
    public let foreground: Color
    public let secondaryForeground: Color
    public let accent: Color
    public let border: Color

    public init(
        canvas: Color,
        controlsBackground: Color,
        foreground: Color,
        secondaryForeground: Color,
        accent: Color,
        border: Color
    ) {
        self.canvas = canvas
        self.controlsBackground = controlsBackground
        self.foreground = foreground
        self.secondaryForeground = secondaryForeground
        self.accent = accent
        self.border = border
    }

    public static let system = OfficePreviewTheme(
        canvas: Color(uiColor: .secondarySystemBackground),
        controlsBackground: Color(uiColor: .systemBackground),
        foreground: .primary,
        secondaryForeground: .secondary,
        accent: .accentColor,
        border: Color(uiColor: .separator)
    )
}

/// Snapshot of the current preview position with actions for the same viewer.
public struct OfficePreviewControls {
    /// Zero-based page, slide, or worksheet index.
    public let index: Int
    public let count: Int
    public let sheetName: String?
    /// The zoom factor relative to the preview's initial scale.
    public let zoom: CGFloat

    public var canGoPrevious: Bool { index > 0 }
    public var canGoNext: Bool { index + 1 < count }

    private let navigate: (Int) -> Void
    private let reset: () -> Void

    init(index: Int, count: Int, sheetName: String?, zoom: CGFloat,
         navigate: @escaping (Int) -> Void, reset: @escaping () -> Void) {
        self.index = index
        self.count = count
        self.sheetName = sheetName
        self.zoom = zoom
        self.navigate = navigate
        self.reset = reset
    }

    public func previous() { goTo(index - 1) }

    public func next() { goTo(index + 1) }

    /// Moves to the given zero-based index. Out-of-range indices have no effect.
    public func goTo(_ index: Int) {
        guard (0..<count).contains(index) else { return }
        navigate(index)
    }

    public func resetZoom() { reset() }
}
