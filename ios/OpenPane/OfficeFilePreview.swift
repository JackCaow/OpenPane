import PDFKit
import SwiftUI
import UIKit

enum OfficeFileFormat: String {
    case word = "docx"
    case workbook = "xlsx"
    case slides = "pptx"
    case pdf

    var isContinuous: Bool { self == .word || self == .pdf }
}

/// Selects the rendering backend for PDF files. Office documents always use LibreOfficeKit.
public enum OfficePDFBackend {
    case libreOfficeKit
    case pdfKit
}

public struct OfficeFilePreview: View {
    private let file: URL
    private let format: OfficeFileFormat
    private let pdfBackend: OfficePDFBackend
    private let theme: OfficePreviewTheme
    private let customControls: ((OfficePreviewControls) -> AnyView)?

    /// Opens a local DOCX, XLSX, PPTX, or PDF. Keep the URL readable while this view is active.
    public init?(file: URL, theme: OfficePreviewTheme = .system) {
        self.init(file: file, pdfBackend: .libreOfficeKit, theme: theme)
    }

    /// Opens a local file with the selected backend for PDF previews.
    public init?(file: URL, pdfBackend: OfficePDFBackend, theme: OfficePreviewTheme = .system) {
        self.init(file: file, pdfBackend: pdfBackend, theme: theme, customControls: nil)
    }

    /// Replaces the built-in bottom controls once the document is open.
    public init?<Controls: View>(
        file: URL,
        theme: OfficePreviewTheme = .system,
        @ViewBuilder bottomControls: @escaping (OfficePreviewControls) -> Controls
    ) {
        self.init(file: file, pdfBackend: .libreOfficeKit, theme: theme, bottomControls: bottomControls)
    }

    /// Selects the PDF backend and replaces the built-in bottom controls.
    public init?<Controls: View>(
        file: URL,
        pdfBackend: OfficePDFBackend,
        theme: OfficePreviewTheme = .system,
        @ViewBuilder bottomControls: @escaping (OfficePreviewControls) -> Controls
    ) {
        self.init(file: file, pdfBackend: pdfBackend, theme: theme, customControls: { AnyView(bottomControls($0)) })
    }

    private init?(
        file: URL,
        pdfBackend: OfficePDFBackend,
        theme: OfficePreviewTheme,
        customControls: ((OfficePreviewControls) -> AnyView)?
    ) {
        guard file.isFileURL, let format = OfficeFileFormat(rawValue: file.pathExtension.lowercased()) else {
            return nil
        }
        self.file = file
        self.format = format
        self.pdfBackend = pdfBackend
        self.theme = theme
        self.customControls = customControls
    }

    public var body: some View {
        Group {
            if format == .pdf && pdfBackend == .pdfKit {
                OfficePDFKitDocumentView(file: file, theme: theme, customControls: customControls)
            } else {
                OfficeDocumentView(file: file, format: format, theme: theme, customControls: customControls)
            }
        }
        .id(file)
    }
}

private struct OfficeDocumentView: View {
    let file: URL
    let format: OfficeFileFormat
    let theme: OfficePreviewTheme
    let customControls: ((OfficePreviewControls) -> AnyView)?

    @Environment(\.displayScale) private var displayScale
    @State private var renderer: OfficeTileRenderer?
    @State private var failed = false
    @State private var part = 0
    @State private var continuousPage = 0
    @State private var zoom: CGFloat = 1
    @State private var positions = OfficeSheetPositions()
    @State private var command: OfficeNavigation?

    var body: some View {
        Group {
            if let renderer {
                document(renderer)
            } else if failed {
                OfficePreviewFailure()
            } else {
                ProgressView()
            }
        }
        .tint(theme.accent)
        .task {
            let opened = await OfficeTileRenderer.open(file, format: format)
            guard !Task.isCancelled else { return }
            renderer = opened
            failed = opened == nil
        }
    }

    private func document(_ renderer: OfficeTileRenderer) -> some View {
        let index = part
        let controls = OfficePreviewControls(
            index: format.isContinuous ? continuousPage : index,
            count: format.isContinuous ? renderer.pageTops.count : renderer.partNames.count,
            sheetName: format == .workbook && renderer.partNames.indices.contains(index)
                ? renderer.partNames[index] : nil,
            zoom: zoom,
            navigate: { selected in
                if format.isContinuous {
                    command = OfficeNavigation(page: selected)
                } else {
                    changePart(to: selected, renderer: renderer)
                }
            },
            reset: { command = OfficeNavigation(page: nil) }
        )
        return VStack(spacing: 0) {
            OfficePartPreview(
                renderer: renderer,
                format: format,
                part: index,
                startingPosition: positions.byPart[index] ?? OfficePosition(),
                command: command,
                theme: theme,
                onPosition: { position, page in
                    guard part == index else { return }
                    if format == .workbook { positions.byPart[index] = position }
                    if zoom != position.zoom { zoom = position.zoom }
                    if continuousPage != page { continuousPage = page }
                },
                onSwipe: { delta in changePart(to: index + delta, renderer: renderer) }
            )
            .id(index)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.canvas)
            Rectangle()
                .fill(theme.border)
                .frame(height: 1 / displayScale)
                .accessibilityHidden(true)
            Group {
                if let customControls {
                    customControls(controls)
                } else {
                    VStack(spacing: 0) {
                        if format == .workbook {
                            HStack(spacing: 0) {
                                worksheetTabs(renderer)
                                OfficePreviewZoomButton(controls: controls, theme: theme)
                            }
                        } else {
                            OfficePreviewPageBar(controls: controls, theme: theme)
                            if format == .slides && renderer.partNames.count > 1 {
                                slideStrip(renderer)
                            }
                        }
                    }
                }
            }
            .foregroundStyle(theme.foreground)
            .background(theme.controlsBackground)
        }
    }

    private func worksheetTabs(_ renderer: OfficeTileRenderer) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) {
                    ForEach(renderer.partNames.indices, id: \.self) { index in
                        Button {
                            changePart(to: index, renderer: renderer)
                        } label: {
                            Text(verbatim: renderer.partNames[index])
                                .font(.subheadline)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(minWidth: 48, minHeight: 44)
                                .foregroundStyle(index == part ? theme.accent : theme.foreground)
                                .overlay(alignment: .bottom) {
                                    if index == part {
                                        Rectangle()
                                            .fill(theme.accent)
                                            .frame(height: 3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == part ? [.isSelected] : [])
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
            }
            .onChange(of: part) { active in reader.scrollTo(active) }
        }
        .frame(height: 44)
    }

    private func slideStrip(_ renderer: OfficeTileRenderer) -> some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(renderer.partNames.indices, id: \.self) { index in
                        Button { changePart(to: index, renderer: renderer) } label: {
                            OfficeSlideThumbnail(renderer: renderer, part: index)
                                .padding(4)
                                .background(
                                    theme.canvas,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(index == part ? theme.accent : theme.border)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == part ? [.isSelected] : [])
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            .onChange(of: part) { active in reader.scrollTo(active, anchor: .center) }
        }
        .frame(height: 66)
    }

    private func changePart(to index: Int, renderer: OfficeTileRenderer) {
        guard renderer.partNames.indices.contains(index), index != part else { return }
        zoom = positions.byPart[index]?.zoom ?? 1
        command = nil
        part = index
    }
}

private struct OfficePreviewPageBar: View {
    let controls: OfficePreviewControls
    let theme: OfficePreviewTheme

    var body: some View {
        ZStack(alignment: .trailing) {
            if controls.count > 0 {
                HStack(spacing: 8) {
                    pageButton(
                        symbol: "chevron.left",
                        label: "Previous page",
                        enabled: controls.canGoPrevious,
                        action: controls.previous
                    )
                    Text(verbatim: "\(controls.index + 1) / \(controls.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.foreground)
                    pageButton(
                        symbol: "chevron.right",
                        label: "Next page",
                        enabled: controls.canGoNext,
                        action: controls.next
                    )
                }
                .frame(maxWidth: .infinity)
            }
            OfficePreviewZoomButton(controls: controls, theme: theme)
        }
        .frame(height: 44)
        .padding(.horizontal, 6)
    }

    private func pageButton(
        symbol: String, label: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(enabled ? theme.foreground : theme.secondaryForeground)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(Text(label))
    }
}

private struct OfficePreviewZoomButton: View {
    let controls: OfficePreviewControls
    let theme: OfficePreviewTheme

    var body: some View {
        Button(action: controls.resetZoom) {
            Text(verbatim: "\(Int((controls.zoom * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 8)
                .frame(minWidth: 56, minHeight: 44)
                .foregroundStyle(controls.zoom == 1 ? theme.secondaryForeground : theme.accent)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(controls.zoom == 1)
    }
}

private struct OfficePDFKitDocumentView: View {
    let file: URL
    let theme: OfficePreviewTheme
    let customControls: ((OfficePreviewControls) -> AnyView)?

    @Environment(\.displayScale) private var displayScale
    @State private var document: PDFDocument?
    @State private var failed = false
    @State private var page = 0
    @State private var zoom: CGFloat = 1
    @State private var command: OfficeNavigation?

    var body: some View {
        Group {
            if let document {
                let controls = OfficePreviewControls(
                    index: page, count: document.pageCount, sheetName: nil, zoom: zoom,
                    navigate: { command = OfficeNavigation(page: $0) },
                    reset: { command = OfficeNavigation(page: nil) }
                )
                VStack(spacing: 0) {
                    OfficePDFKitPreview(document: document, theme: theme, command: command) { index, scale in
                        if page != index { page = index }
                        if zoom != scale { zoom = scale }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle()
                        .fill(theme.border)
                        .frame(height: 1 / displayScale)
                        .accessibilityHidden(true)
                    Group {
                        if let customControls { customControls(controls) }
                        else { OfficePreviewPageBar(controls: controls, theme: theme) }
                    }
                    .foregroundStyle(theme.foreground)
                    .background(theme.controlsBackground)
                }
            } else if failed {
                OfficePreviewFailure()
            } else {
                ProgressView()
            }
        }
        .tint(theme.accent)
        .task {
            let url = file
            let data = await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url, options: .mappedIfSafe)
            }.value
            guard !Task.isCancelled else { return }
            if let data, let opened = PDFDocument(data: data), !opened.isLocked, opened.pageCount > 0 {
                document = opened
            } else {
                failed = true
            }
        }
    }
}

private struct OfficePDFKitPreview: UIViewRepresentable {
    let document: PDFDocument
    let theme: OfficePreviewTheme
    let command: OfficeNavigation?
    let onPosition: (Int, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.document = document
        context.coordinator.observe(view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        view.backgroundColor = UIColor(theme.canvas)
        let coordinator = context.coordinator
        coordinator.onPosition = onPosition
        if let command, coordinator.appliedCommand != command {
            coordinator.appliedCommand = command
            view.clearSelection()
            if let index = command.page {
                if let page = document.page(at: index) { view.go(to: page) }
            } else {
                let fit = view.scaleFactorForSizeToFit
                if fit.isFinite && fit > 0 { view.scaleFactor = fit }
                view.autoScales = true
            }
        }
        coordinator.reportPosition()
    }

    final class Coordinator: NSObject {
        var appliedCommand: OfficeNavigation?
        var onPosition: ((Int, CGFloat) -> Void)?
        private weak var view: PDFView?

        func observe(_ view: PDFView) {
            self.view = view
            for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(didChange(_:)), name: name, object: view
                )
            }
        }

        @objc private func didChange(_ notification: Notification) { reportPosition() }

        func reportPosition() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let view = self.view, let document = view.document,
                      let page = view.currentPage else { return }
                let index = document.index(for: page)
                guard (0..<document.pageCount).contains(index) else { return }
                let fit = view.scaleFactorForSizeToFit
                let ratio = fit.isFinite && fit > 0 ? view.scaleFactor / fit : 1
                let zoom = ratio.isFinite && ratio > 0 && abs(ratio - 1) >= 0.005 ? ratio : 1
                self.onPosition?(index, zoom)
            }
        }

        deinit { NotificationCenter.default.removeObserver(self) }
    }
}

private struct OfficePreviewFailure: View {
    var body: some View {
        if #available(iOS 17, *) {
            ContentUnavailableView("Preview unavailable", systemImage: "doc.badge.ellipsis")
        } else {
            VStack(spacing: 12) {
                Image(systemName: "doc.badge.ellipsis")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Preview unavailable").font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct OfficeTile: Equatable {
    let area: CGRect
    let pixels: CGSize

    var rasterScale: CGFloat { min(pixels.width / area.width, pixels.height / area.height) }
    var pixelCount: Int { Int(pixels.width) * Int(pixels.height) }
}

private struct OfficeSheetHeaders: Decodable {
    static let twipsPerPixel: CGFloat = 15

    struct Axis: Decodable {
        private struct Boundary: Decodable {
            let size: Int
        }

        private struct Entry: Decodable {
            let size: Int
            let text: String
        }

        struct Label {
            let text: String
            let startPixel: Int
            let endPixel: Int
        }

        let labels: [Label]

        init(from decoder: Decoder) throws {
            var entries = try decoder.unkeyedContainer()
            var labels: [Label] = []
            if !entries.isAtEnd {
                // Calc starts each axis with the boundary before the first returned label.
                var start = try entries.decode(Boundary.self).size
                while !entries.isAtEnd {
                    let entry = try entries.decode(Entry.self)
                    let end = entry.size
                    if end > start {
                        labels.append(Label(text: entry.text, startPixel: start, endPixel: end))
                    }
                    start = end
                }
            }
            self.labels = labels
        }
    }

    let rows: Axis
    let columns: Axis
}

private struct OfficePageLayout {
    struct Page {
        let part: Int
        let source: CGRect
        let frame: CGRect
    }

    let pages: [Page]
    let size: CGSize

    init?(sourcePages: [CGRect], usesSeparateParts: Bool) {
        guard let width = sourcePages.map(\.width).max() else { return nil }
        let gap: CGFloat = 240
        var top: CGFloat = 0
        pages = sourcePages.enumerated().map { index, source in
            let frame = CGRect(x: 0, y: top, width: width, height: (source.height * width / source.width).rounded())
            top = frame.maxY + gap
            return Page(part: usesSeparateParts ? index : 0, source: source, frame: frame)
        }
        size = CGSize(width: width, height: top - gap)
    }
}

private actor OfficeTileRenderer {
    private let document: OpenPaneLibreOfficeDocument
    let pageLayout: OfficePageLayout?
    let pdfFile: URL?
    let partNames: [String]
    let pageTops: [CGFloat]

    private init?(document: OpenPaneLibreOfficeDocument, file: URL, format: OfficeFileFormat) {
        self.document = document
        partNames = document.partNames
        pdfFile = format == .pdf ? file : nil
        switch format {
        case .word:
            pageLayout = OfficePageLayout(sourcePages: document.wordPages.map(\.cgRectValue), usesSeparateParts: false)
        case .pdf:
            var sourcePages: [CGRect] = []
            for index in partNames.indices {
                guard !Task.isCancelled else { return nil }
                let size = document.size(forPart: index)
                guard size.width > 0, size.height > 0 else { return nil }
                sourcePages.append(CGRect(origin: .zero, size: size))
            }
            guard let layout = OfficePageLayout(sourcePages: sourcePages, usesSeparateParts: true) else { return nil }
            pageLayout = layout
        case .workbook, .slides:
            pageLayout = nil
        }
        pageTops = pageLayout?.pages.map(\.frame.minY) ?? []
    }

    static func open(_ file: URL, format: OfficeFileFormat) async -> OfficeTileRenderer? {
        let opening = Task.detached(priority: .userInitiated) { () -> OfficeTileRenderer? in
            guard !Task.isCancelled,
                  let document = OpenPaneLibreOfficeDocument.open(file: file, extension: format.rawValue) else { return nil }
            return OfficeTileRenderer(document: document, file: file, format: format)
        }
        return await withTaskCancellationHandler {
            await opening.value
        } onCancel: {
            opening.cancel()
        }
    }

    func size(forPart part: Int) -> CGSize {
        guard !Task.isCancelled else { return .zero }
        if let pageLayout { return pageLayout.size }
        return document.size(forPart: part)
    }

    func render(part: Int, tile: OfficeTile, includesSheetHeaders: Bool) -> (UIImage, OfficeSheetHeaders?)? {
        guard !Task.isCancelled else { return nil }
        if let pageLayout { return renderPages(tile, pages: pageLayout.pages).map { ($0, nil) } }
        guard let image = document.render(part: part, tile: tile.area, pixels: tile.pixels) else { return nil }
        guard includesSheetHeaders, !Task.isCancelled,
              let data = document.headerData(forPart: part, tile: tile.area, pixels: tile.pixels) else {
            return (image, nil)
        }
        return (image, try? JSONDecoder().decode(OfficeSheetHeaders.self, from: data))
    }

    private func renderPages(_ tile: OfficeTile, pages: [OfficePageLayout.Page]) -> UIImage? {
        let xScale = tile.pixels.width / tile.area.width
        let yScale = tile.pixels.height / tile.area.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var failed = false
        let image = UIGraphicsImageRenderer(size: tile.pixels, format: format).image { context in
            for page in pages where page.frame.intersects(tile.area) {
                let region = page.frame.intersection(tile.area)
                guard !region.isEmpty else { continue }
                let destination = region.offsetBy(dx: -tile.area.minX, dy: -tile.area.minY)
                    .applying(CGAffineTransform(scaleX: xScale, y: yScale))
                let pixels = CGSize(width: max(1, destination.width.rounded()),
                                    height: max(1, destination.height.rounded()))
                let sourceArea = region.offsetBy(dx: -page.frame.minX, dy: -page.frame.minY)
                    .applying(CGAffineTransform(scaleX: page.source.width / page.frame.width,
                                                y: page.source.height / page.frame.height))
                    .offsetBy(dx: page.source.minX, dy: page.source.minY)
                guard !Task.isCancelled,
                      let image = document.render(part: page.part, tile: sourceArea, pixels: pixels) else {
                    failed = true
                    return
                }
                context.cgContext.setFillColor(UIColor.white.cgColor)
                context.cgContext.fill(destination)
                image.draw(in: destination)
            }
        }
        return failed ? nil : image
    }

    func thumbnail(part: Int) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let extent = document.size(forPart: part)
        let side = max(extent.width, extent.height)
        guard side > 0 else { return nil }
        let scale = 176 / side
        return document.render(
            part: part,
            tile: CGRect(origin: .zero, size: extent),
            pixels: CGSize(
                width: max(1, (extent.width * scale).rounded()),
                height: max(1, (extent.height * scale).rounded())
            )
        )
    }
}

private struct OfficeSlideThumbnail: View {
    let renderer: OfficeTileRenderer
    let part: Int
    @State private var image: UIImage?

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Color.white
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 66, height: 34)
            Text(verbatim: "\(part + 1)")
                .font(.caption2.monospacedDigit())
        }
        .task {
            let rendered = await renderer.thumbnail(part: part)
            guard !Task.isCancelled else { return }
            image = rendered
        }
    }
}

private struct OfficePosition {
    var zoom: CGFloat = 1
    var origin: CGPoint = .zero
}

private final class OfficeSheetPositions {
    var byPart: [Int: OfficePosition] = [:]
}

private struct OfficeNavigation: Equatable {
    let page: Int?
    private let id = UUID()
}

private struct OfficePartPreview: View {
    let renderer: OfficeTileRenderer
    let format: OfficeFileFormat
    let part: Int
    let startingPosition: OfficePosition
    let command: OfficeNavigation?
    let theme: OfficePreviewTheme
    let onPosition: (OfficePosition, Int) -> Void
    let onSwipe: (Int) -> Void

    @State private var extent: CGSize?
    @State private var firstTile: Bool?

    var body: some View {
        ZStack {
            if let extent, extent.width > 0, extent.height > 0 {
                OfficeViewport(
                    renderer: renderer,
                    format: format,
                    part: part,
                    documentSize: extent,
                    startingPosition: startingPosition,
                    command: command,
                    theme: theme,
                    onPosition: onPosition,
                    onSwipe: onSwipe,
                    onFirstTile: { firstTile = $0 }
                )
            }
            if firstTile == false {
                OfficePreviewFailure()
            } else if firstTile == nil {
                ProgressView().allowsHitTesting(false)
            }
        }
        .task {
            let size = await renderer.size(forPart: part)
            guard !Task.isCancelled else { return }
            if size.width > 0, size.height > 0 {
                extent = size
            } else {
                firstTile = false
            }
        }
    }
}

private struct OfficeViewport: UIViewRepresentable {
    let renderer: OfficeTileRenderer
    let format: OfficeFileFormat
    let part: Int
    let documentSize: CGSize
    let startingPosition: OfficePosition
    let command: OfficeNavigation?
    let theme: OfficePreviewTheme
    let onPosition: (OfficePosition, Int) -> Void
    let onSwipe: (Int) -> Void
    let onFirstTile: (Bool) -> Void

    func makeUIView(context: Context) -> OfficeViewportLayout {
        let headers = format == .workbook ? OfficeSheetHeaderView() : nil
        let scrollView = OfficeScrollView(
            renderer: renderer,
            format: format,
            part: part,
            documentSize: documentSize,
            startingPosition: startingPosition,
            sheetHeaders: headers,
            onFirstTile: onFirstTile
        )
        return OfficeViewportLayout(scrollView: scrollView, sheetHeaders: headers)
    }

    func updateUIView(_ view: OfficeViewportLayout, context: Context) {
        view.applyTheme(theme)
        view.scrollView.onPosition = onPosition
        view.scrollView.onSwipe = onSwipe
        view.scrollView.apply(command)
    }

    static func dismantleUIView(_ view: OfficeViewportLayout, coordinator: ()) {
        view.scrollView.stopRendering()
    }
}

private final class OfficeViewportLayout: UIView {
    let scrollView: OfficeScrollView
    private let sheetHeaders: OfficeSheetHeaderView?

    init(scrollView: OfficeScrollView, sheetHeaders: OfficeSheetHeaderView?) {
        self.scrollView = scrollView
        self.sheetHeaders = sheetHeaders
        super.init(frame: .zero)
        addSubview(scrollView)
        if let sheetHeaders { addSubview(sheetHeaders) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OfficeViewportLayout is configured from an opened document")
    }

    func applyTheme(_ theme: OfficePreviewTheme) {
        if let sheetHeaders, sheetHeaders.theme != theme {
            sheetHeaders.theme = theme
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let sheetHeaders {
            sheetHeaders.frame = bounds
            scrollView.frame = bounds.inset(by: OfficeSheetHeaderView.insets)
        } else {
            scrollView.frame = bounds
        }
    }
}

private final class OfficeSheetHeaderView: UIView {
    static let insets = UIEdgeInsets(top: 23, left: 40, bottom: 0, right: 0)
    var frameHeaders: (headers: OfficeSheetHeaders, tile: OfficeTile)? { didSet { setNeedsDisplay() } }
    var theme: OfficePreviewTheme = .system { didSet { setNeedsDisplay() } }
    private var gridOrigin: CGPoint = .zero
    private var gridScale: CGFloat = 0

    init() {
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OfficeSheetHeaderView is configured programmatically")
    }

    func align(to origin: CGPoint, scale: CGFloat) {
        guard origin != gridOrigin || scale != gridScale else { return }
        gridOrigin = origin
        gridScale = scale
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let left = Self.insets.left
        let top = Self.insets.top
        let line = 1 / contentScaleFactor
        let columns = CGRect(x: left, y: 0, width: bounds.width - left, height: top)
        let rows = CGRect(x: 0, y: top, width: left, height: bounds.height - top)
        context.setFillColor(UIColor(theme.canvas).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: left, height: top))
        context.fill([columns, rows])
        context.setFillColor(UIColor(theme.border).cgColor)
        context.fill(CGRect(x: 0, y: top - line, width: bounds.width, height: line))
        context.fill(CGRect(x: left - line, y: 0, width: line, height: bounds.height))
        guard let (headers, tile) = frameHeaders else { return }

        let fontSize = min(11, max(7, 11 * gridScale * OfficeSheetHeaders.twipsPerPixel))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: UIColor(theme.secondaryForeground),
        ]
        for (axis, strip, horizontal) in [(headers.columns, columns, true), (headers.rows, rows, false)] {
            context.saveGState()
            context.clip(to: strip)
            let pixelScale = horizontal ? tile.area.width / tile.pixels.width : tile.area.height / tile.pixels.height
            let tileStart = horizontal ? tile.area.minX : tile.area.minY
            let tileStartPixel = (tileStart / pixelScale).rounded(.down)
            let gridOffset = horizontal ? strip.minX + gridOrigin.x : strip.minY + gridOrigin.y
            let pointsPerPixel = pixelScale * gridScale
            let origin = gridOffset + tileStart * gridScale - tileStartPixel * pointsPerPixel
            for label in axis.labels {
                let start = origin + CGFloat(label.startPixel) * pointsPerPixel
                let end = origin + CGFloat(label.endPixel) * pointsPerPixel
                let cell = horizontal
                    ? CGRect(x: start, y: strip.minY, width: end - start, height: strip.height)
                    : CGRect(x: strip.minX, y: start, width: strip.width, height: end - start)
                guard cell.intersects(strip) else { continue }
                context.fill(horizontal
                    ? CGRect(x: end - line, y: cell.minY, width: line, height: cell.height)
                    : CGRect(x: cell.minX, y: end - line, width: cell.width, height: line))
                let text = label.text as NSString
                let size = text.size(withAttributes: attributes)
                let textRect = CGRect(x: cell.midX - size.width / 2, y: cell.midY - size.height / 2,
                                      width: size.width, height: size.height)
                if cell.intersection(strip).contains(textRect) {
                    text.draw(at: textRect.origin, withAttributes: attributes)
                }
            }
            context.restoreGState()
        }
    }
}

private final class OfficeScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private static let sharpTileSide: CGFloat = 768
    private static let sharpCachePixels = 48 * 1024 * 1024 / 4
    private let renderer: OfficeTileRenderer
    private let format: OfficeFileFormat
    private let part: Int
    private let documentSize: CGSize
    private let startingPosition: OfficePosition
    private let sheetHeaders: OfficeSheetHeaderView?
    private let onFirstTile: (Bool) -> Void
    private let paper = UIView()
    private let tileView = UIImageView()
    private let pageBackground = CAShapeLayer()
    private let previewViews = [UIImageView(), UIImageView()]
    private var previewTiles: [OfficeTile?] = [nil, nil]
    private var sharpTiles: [(tile: OfficeTile, view: UIImageView)] = []
    private var attemptedPreview: OfficeTile?
    private var pageViewport: CGRect?
    private var pageRasterScale: CGFloat = 1
    private var pageDirection = CGPoint(x: 0, y: 1)
    private var settleTask: Task<Void, Never>?
    private var pdfTextSelection: OfficePDFTextSelection?
    private var layoutSize: CGSize = .zero
    private var baseScale: CGFloat = 0
    private var latestTile: OfficeTile?
    private var attemptedTile: OfficeTile?
    private var renderedTile: OfficeTile?
    private var renderTask: Task<Void, Never>?
    private var hasImage = false
    private var reflowing = false
    private var requestedPage: Int?
    private var pendingCommand: OfficeNavigation?
    private var appliedCommand: OfficeNavigation?
    private var positionUpdateQueued = false

    var onPosition: ((OfficePosition, Int) -> Void)?
    var onSwipe: ((Int) -> Void)?

    init(
        renderer: OfficeTileRenderer,
        format: OfficeFileFormat,
        part: Int,
        documentSize: CGSize,
        startingPosition: OfficePosition,
        sheetHeaders: OfficeSheetHeaderView?,
        onFirstTile: @escaping (Bool) -> Void
    ) {
        self.renderer = renderer
        self.format = format
        self.part = part
        self.documentSize = documentSize
        self.startingPosition = startingPosition
        self.sheetHeaders = sheetHeaders
        self.onFirstTile = onFirstTile
        super.init(frame: .zero)

        delegate = self
        clipsToBounds = true
        contentInsetAdjustmentBehavior = .never
        minimumZoomScale = format == .workbook ? 0.5 : 1
        maximumZoomScale = 5
        isDirectionalLockEnabled = format.isContinuous
        bounces = format != .slides
        paper.backgroundColor = renderer.pageLayout == nil ? .white : .systemGray5
        paper.clipsToBounds = true
        if renderer.pageLayout != nil {
            pageBackground.fillColor = UIColor.white.cgColor
            paper.layer.addSublayer(pageBackground)
            for preview in previewViews { paper.addSubview(preview) }
        }
        tileView.contentMode = .scaleToFill
        paper.addSubview(tileView)
        addSubview(paper)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(zoomAroundTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        if let file = renderer.pdfFile, let layout = renderer.pageLayout {
            pdfTextSelection = OfficePDFTextSelection(file: file, pages: layout.pages.map(\.frame),
                                                      documentWidth: layout.size.width, viewport: self,
                                                      paper: paper, zoomGesture: doubleTap)
        }

        if format == .slides {
            for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(turnSlide(_:)))
                swipe.direction = direction
                swipe.delegate = self
                addGestureRecognizer(swipe)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("OfficeScrollView is configured from an opened document")
    }

    override var canBecomeFirstResponder: Bool {
        if #unavailable(iOS 16), pdfTextSelection?.canCopy == true { return true }
        return super.canBecomeFirstResponder
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if #unavailable(iOS 16), let pdfTextSelection, action == #selector(copy(_:)) {
            return pdfTextSelection.canCopy
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func copy(_ sender: Any?) {
        if #unavailable(iOS 16), let pdfTextSelection, pdfTextSelection.canCopy {
            pdfTextSelection.copyText()
        } else {
            super.copy(sender)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        if !reflowing && layoutSize != bounds.size {
            pdfTextSelection?.clear()
            let position = baseScale == 0 ? startingPosition : currentPosition
            reflowing = true
            layoutSize = bounds.size
            switch format {
            case .word, .pdf: baseScale = max(1, bounds.width - 32) / documentSize.width
            case .workbook: baseScale = 1 / OfficeSheetHeaders.twipsPerPixel
            case .slides: baseScale = min(bounds.width / documentSize.width, bounds.height / documentSize.height)
            }
            setZoomScale(1, animated: false)
            paper.frame = CGRect(
                origin: .zero,
                size: CGSize(width: documentSize.width * baseScale, height: documentSize.height * baseScale)
            )
            contentSize = paper.bounds.size
            setZoomScale(position.zoom, animated: false)
            centerPaper()
            scroll(to: position.origin)
            if let renderedTile { place(renderedTile) }
            for (tile, preview) in zip(previewTiles, previewViews) {
                if let tile { place(tile, in: preview) }
            }
            for (tile, view) in sharpTiles { place(tile, in: view) }
            reflowing = false
        }
        applyPendingCommand()
        requestTile()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paper }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !reflowing { centerPaper() }
        requestTile()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { requestTile() }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        pdfTextSelection?.clear()
        requestedPage = nil
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        pdfTextSelection?.clear()
        requestedPage = nil
    }

    func stopRendering() {
        pdfTextSelection?.clear()
        delegate = nil
        onPosition = nil
        onSwipe = nil
        renderTask?.cancel()
        renderTask = nil
        settleTask?.cancel()
        settleTask = nil
        latestTile = nil
    }

    func apply(_ newCommand: OfficeNavigation?) {
        pendingCommand = newCommand
        applyPendingCommand()
    }

    private func applyPendingCommand() {
        guard let pendingCommand, pendingCommand != appliedCommand, baseScale > 0 else { return }
        appliedCommand = pendingCommand
        pdfTextSelection?.clear()
        if let page = pendingCommand.page, renderer.pageTops.indices.contains(page) {
            requestedPage = page
            scroll(to: CGPoint(x: 0, y: renderer.pageTops[page]))
            requestTile()
        } else if pendingCommand.page == nil {
            setZoomScale(1, animated: true)
        }
    }

    private var visibleArea: CGRect { convert(bounds, to: paper).intersection(paper.bounds) }

    private var currentPosition: OfficePosition {
        let visible = visibleArea
        return OfficePosition(
            zoom: zoomScale,
            origin: visible.isNull ? .zero : CGPoint(x: visible.minX / baseScale, y: visible.minY / baseScale)
        )
    }

    private func centerPaper() {
        let center = CGPoint(
            x: max(bounds.width, contentSize.width) / 2,
            y: format == .slides ? max(bounds.height, contentSize.height) / 2 : contentSize.height / 2
        )
        if paper.center != center { paper.center = center }
    }

    private func scroll(to twips: CGPoint) {
        let factor = zoomScale * baseScale
        let limit = CGPoint(
            x: max(0, contentSize.width - bounds.width),
            y: max(0, contentSize.height - bounds.height)
        )
        setContentOffset(
            CGPoint(x: min(twips.x * factor, limit.x), y: min(twips.y * factor, limit.y)),
            animated: false
        )
    }

    private func reportPosition() {
        guard !positionUpdateQueued else { return }
        positionUpdateQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            positionUpdateQueued = false
            let position = currentPosition
            let pageTops = renderer.pageTops
            let anchor = position.origin.y + visibleArea.height * 0.2 / baseScale
            let current = requestedPage ?? (
                position.origin.y == 0 ? 0 :
                    contentOffset.y >= contentSize.height - bounds.height - 1
                    ? max(0, pageTops.count - 1)
                    : pageTops.lastIndex(where: { $0 <= anchor }) ?? 0
            )
            onPosition?(position, current)
        }
    }

    private func requestTile() {
        guard delegate != nil, !reflowing, baseScale > 0 else { return }
        if let sheetHeaders {
            let origin = paper.convert(CGPoint.zero, to: self)
            sheetHeaders.align(to: CGPoint(x: origin.x - bounds.minX, y: origin.y - bounds.minY),
                               scale: baseScale * zoomScale)
        }
        let visible = visibleArea
        guard !visible.isNull, !visible.isEmpty else { return }
        reportPosition()
        let screenScale = window?.screen.scale ?? traitCollection.displayScale
        if let layout = renderer.pageLayout {
            let viewport = visible.applying(CGAffineTransform(scaleX: 1 / baseScale, y: 1 / baseScale))
            let zoomTier = [1, 1.25, 1.5, 2, 3, 4, 5].first { $0 >= zoomScale } ?? zoomScale
            pageRasterScale = zoomTier * baseScale * screenScale
            if pageViewport != viewport {
                if let previous = pageViewport {
                    if abs(previous.width - viewport.width) < 1 && abs(previous.height - viewport.height) < 1 {
                        let dx = viewport.minX - previous.minX
                        let dy = viewport.minY - previous.minY
                        if abs(dx) > 1 || abs(dy) > 1 {
                            pageDirection = CGPoint(x: abs(dx) > 1 ? (dx > 0 ? 1 : -1) : 0,
                                                    y: abs(dy) > 1 ? (dy > 0 ? 1 : -1) : 0)
                        }
                    }
                    settleTask?.cancel()
                    settleTask = Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 95_000_000)
                        guard !Task.isCancelled, let self else { return }
                        settleTask = nil
                        renderLatest()
                    }
                }
                pageViewport = viewport
                attemptedTile = nil
                updatePageBackground(layout, visible: visible, viewport: viewport)
            }
            renderLatest()
            return
        }

        let overscan = 36 / zoomScale
        let padded = visible.insetBy(dx: -overscan, dy: -overscan).intersection(paper.bounds)
        let area = CGRect(
            x: padded.minX / baseScale,
            y: padded.minY / baseScale,
            width: padded.width / baseScale,
            height: padded.height / baseScale
        ).integral.intersection(CGRect(origin: .zero, size: documentSize))
        let raster = min(
            zoomScale * baseScale * screenScale,
            CGFloat(OPENPANE_LIBRE_OFFICE_TILE_SIDE_LIMIT) / max(area.width, area.height),
            sqrt(3_000_000 / (area.width * area.height))
        )
        let tile = OfficeTile(
            area: area,
            pixels: CGSize(
                width: max(1, (area.width * raster).rounded()),
                height: max(1, (area.height * raster).rounded())
            )
        )
        latestTile = tile
        renderLatest()
    }

    private func updatePageBackground(_ layout: OfficePageLayout, visible: CGRect, viewport: CGRect) {
        let path = CGMutablePath()
        let scale = CGAffineTransform(scaleX: baseScale, y: baseScale)
        for page in layout.pages where page.frame.intersects(viewport) {
            let rect = page.frame.intersection(viewport).applying(scale)
            path.addRect(rect.offsetBy(dx: -visible.minX, dy: -visible.minY))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pageBackground.frame = visible
        pageBackground.path = path
        CATransaction.commit()
    }

    private func previewArea(for viewport: CGRect, ahead: CGFloat, behind: CGFloat) -> CGRect {
        let left = viewport.width * (pageDirection.x < 0 ? ahead : behind)
        let right = viewport.width * (pageDirection.x > 0 ? ahead : behind)
        let top = viewport.height * (pageDirection.y < 0 ? ahead : behind)
        let bottom = viewport.height * (pageDirection.y > 0 ? ahead : behind)
        return CGRect(x: viewport.minX - left, y: viewport.minY - top,
                      width: viewport.width + left + right, height: viewport.height + top + bottom)
            .integral.intersection(CGRect(origin: .zero, size: documentSize))
    }

    private func renderLatest() {
        guard renderTask == nil else { return }
        let tile: OfficeTile
        if let viewport = pageViewport, let layout = renderer.pageLayout {
            let missingVisible = missingSharpTile(in: viewport, layout: layout)
            if let missingVisible {
                if hasImage && settleTask != nil {
                    let cachedAreas = sharpTiles.map { $0.tile.area } + previewTiles.compactMap { $0?.area }
                    let covered = layout.pages.allSatisfy { page in
                        let visiblePage = page.frame.intersection(viewport)
                        return visiblePage.isEmpty || hasTileCoverage(visiblePage, by: cachedAreas)
                    }
                    if !covered { renderPreview(previewArea(for: viewport, ahead: 0.90, behind: 0.35)) }
                    return
                }
                tile = missingVisible
            } else {
                let lookahead = previewArea(for: viewport, ahead: 0.30, behind: 0)
                guard let missingAhead = missingSharpTile(in: lookahead, layout: layout) else { return }
                tile = missingAhead
            }
        } else {
            guard let latestTile else { return }
            tile = latestTile
        }
        guard attemptedTile != tile else { return }
        let includesSheetHeaders = sheetHeaders != nil
        renderTask = Task { [weak self, renderer, part] in
            let frame = await renderer.render(part: part, tile: tile, includesSheetHeaders: includesSheetHeaders)
            guard !Task.isCancelled, let self else { return }
            renderTask = nil
            attemptedTile = tile
            if let (image, headers) = frame {
                if let viewport = pageViewport {
                    let retainedArea = previewArea(for: viewport, ahead: 0.30, behind: 0.35)
                    if tile.area.intersects(retainedArea) { cacheSharpTile(tile, image: image, viewport: viewport) }
                } else {
                    renderedTile = tile
                    tileView.image = image
                    sheetHeaders?.frameHeaders = headers.map { ($0, tile) }
                    place(tile)
                }
            }
            if !hasImage {
                hasImage = frame != nil
                onFirstTile(hasImage)
            }
            renderLatest()
        }
    }

    private func missingSharpTile(in region: CGRect, layout: OfficePageLayout) -> OfficeTile? {
        let scale = pageRasterScale
        let span = max(1, floor(Self.sharpTileSide / scale))
        let sharpAreas = sharpTiles.compactMap { frame in
            frame.tile.rasterScale >= scale * 0.99 ? frame.tile.area : nil
        }
        for page in layout.pages {
            let wanted = page.frame.intersection(region)
            guard !wanted.isEmpty else { continue }
            let firstX = page.frame.minX + floor((wanted.minX - page.frame.minX) / span) * span
            let firstY = page.frame.minY + floor((wanted.minY - page.frame.minY) / span) * span
            for y in stride(from: firstY, to: wanted.maxY, by: span) {
                for x in stride(from: firstX, to: wanted.maxX, by: span) {
                    let area = CGRect(x: x, y: y, width: span, height: span).intersection(page.frame)
                    if hasTileCoverage(area.intersection(wanted), by: sharpAreas) { continue }
                    return OfficeTile(area: area, pixels: CGSize(
                        width: min(Self.sharpTileSide, max(1, ceil(area.width * scale))),
                        height: min(Self.sharpTileSide, max(1, ceil(area.height * scale)))
                    ))
                }
            }
        }
        return nil
    }

    private func hasTileCoverage(_ area: CGRect, by tileAreas: [CGRect]) -> Bool {
        var missing = [area]
        for tileArea in tileAreas where tileArea.intersects(area) {
            if tileArea.contains(area) { return true }
            missing = missing.flatMap { rect in
                let overlap = rect.intersection(tileArea)
                guard !overlap.isEmpty else { return [rect] }
                return [
                    CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: overlap.minY - rect.minY),
                    CGRect(x: rect.minX, y: overlap.maxY, width: rect.width, height: rect.maxY - overlap.maxY),
                    CGRect(x: rect.minX, y: overlap.minY, width: overlap.minX - rect.minX, height: overlap.height),
                    CGRect(x: overlap.maxX, y: overlap.minY, width: rect.maxX - overlap.maxX, height: overlap.height)
                ].filter { !$0.isEmpty }
            }
            if missing.isEmpty { return true }
        }
        return false
    }

    private func cacheSharpTile(_ tile: OfficeTile, image: UIImage, viewport: CGRect) {
        let view = UIImageView(image: image)
        view.contentMode = .scaleToFill
        place(tile, in: view)
        // Keep low-resolution coverage below every sharp tile, even when it arrives later.
        let next = sharpTiles.filter { $0.tile.rasterScale > tile.rasterScale }
            .min { $0.tile.rasterScale < $1.tile.rasterScale }?.view
        paper.insertSubview(view, belowSubview: next ?? tileView)
        sharpTiles.append((tile, view))
        var pixels = sharpTiles.reduce(0) { $0 + $1.tile.pixelCount }
        while pixels > Self.sharpCachePixels {
            let index = sharpTiles.firstIndex { !$0.tile.area.intersects(viewport) }
                ?? sharpTiles.firstIndex { $0.tile.rasterScale < pageRasterScale * 0.99 }
            guard let index else { break }
            let evicted = sharpTiles.remove(at: index)
            evicted.view.removeFromSuperview()
            pixels -= evicted.tile.pixelCount
        }
    }

    private func renderPreview(_ area: CGRect) {
        let scale = min(baseScale * zoomScale, 1200 / max(area.width, area.height),
                        sqrt(500_000 / (area.width * area.height)))
        let tile = OfficeTile(area: area, pixels: CGSize(width: max(1, (area.width * scale).rounded()),
                                                       height: max(1, (area.height * scale).rounded())))
        guard tile != attemptedPreview else { return }
        attemptedPreview = tile
        renderTask = Task { [weak self, renderer, part] in
            let frame = await renderer.render(part: part, tile: tile, includesSheetHeaders: false)
            guard !Task.isCancelled, let self else { return }
            renderTask = nil
            if let (image, _) = frame, let viewport = pageViewport {
                if tile.area.intersects(viewport) {
                    previewTiles[0] = previewTiles[1]
                    previewViews[0].image = previewViews[1].image
                    if let previous = previewTiles[0] { place(previous, in: previewViews[0]) }
                    previewTiles[1] = tile
                    previewViews[1].image = image
                    place(tile, in: previewViews[1])
                } else {
                    attemptedPreview = nil
                }
            }
            renderLatest()
        }
    }

    private func place(_ tile: OfficeTile, in view: UIImageView? = nil) {
        (view ?? tileView).frame = tile.area.applying(CGAffineTransform(scaleX: baseScale, y: baseScale))
    }

    @objc private func zoomAroundTap(_ gesture: UITapGestureRecognizer) {
        pdfTextSelection?.clear()
        if zoomScale != 1 {
            setZoomScale(1, animated: true)
        } else {
            let focus = gesture.location(in: paper)
            let width = bounds.width / 2
            let height = bounds.height / 2
            zoom(to: CGRect(x: focus.x - width / 2, y: focus.y - height / 2, width: width, height: height), animated: true)
        }
    }

    @objc private func turnSlide(_ gesture: UISwipeGestureRecognizer) {
        guard zoomScale == minimumZoomScale else { return }
        onSwipe?(gesture.direction == .left ? 1 : -1)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UISwipeGestureRecognizer {
            return zoomScale == minimumZoomScale
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer is UISwipeGestureRecognizer && other === panGestureRecognizer
    }
}
