import OpenPane
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct OpenPaneDemoApp: App {
    var body: some Scene {
        WindowGroup {
            SampleList()
        }
    }
}

private struct DemoNavigation<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { content() }
        } else {
            NavigationView { content() }
                .navigationViewStyle(.stack)
        }
    }
}

private struct SampleList: View {
    private struct Sample: Identifiable {
        let stem: String
        let fileExtension: String
        let icon: String

        var id: String { filename }
        var filename: String { "\(stem).\(fileExtension)" }
    }

    private let samples = [
        Sample(stem: "Insolvency-Annual-Report", fileExtension: "docx", icon: "doc.richtext"),
        Sample(stem: "Microsoft-Sales-Dashboard", fileExtension: "xlsx", icon: "tablecells"),
        Sample(stem: "NASA-IXPE-Mission", fileExtension: "pptx", icon: "rectangle.on.rectangle"),
        Sample(stem: "Insolvency-Annual-Report", fileExtension: "pdf", icon: "doc.text"),
    ]

    @State private var document: PreviewDocument?
    @State private var importDirectory: URL?
    @State private var showingImporter = false
    @State private var importFailed = false

    var body: some View {
        DemoNavigation {
            List {
                Section("Samples") {
                    sampleRows(custom: false)
                    if let pdf = samples.first(where: { $0.fileExtension == "pdf" }) {
                        Button("PDFKit PDF Sample") {
                            openSample(pdf, custom: false, pdfBackend: .pdfKit)
                        }
                    }
                }
                NavigationLink {
                    List {
                        sampleRows(custom: true)
                    }
                    .navigationTitle("Custom Preview")
                } label: {
                    Label("Custom Preview", systemImage: "paintpalette")
                }
                Button {
                    showingImporter = true
                } label: {
                    Label("Open File", systemImage: "folder")
                }
            }
            .navigationTitle("OpenPane")
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: samples.compactMap { UTType(filenameExtension: $0.fileExtension) },
            onCompletion: importFile
        )
        .fullScreenCover(item: $document, onDismiss: removeImport) { document in
            DocumentPreview(document: document) { self.document = nil }
        }
        .alert("Unable to open file", isPresented: $importFailed) {
            Button("OK", role: .cancel) { }
        }
    }

    private func sampleRows(custom: Bool) -> some View {
        ForEach(samples) { sample in
            Button {
                openSample(sample, custom: custom)
            } label: {
                HStack {
                    Label(sample.filename, systemImage: sample.icon)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func openSample(_ sample: Sample, custom: Bool, pdfBackend: OfficePDFBackend = .libreOfficeKit) {
        guard let url = Bundle.main.url(forResource: sample.stem, withExtension: sample.fileExtension) else {
            importFailed = true
            return
        }
        document = PreviewDocument(url: url, custom: custom, pdfBackend: pdfBackend)
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let source = try result.get()
            let hasAccess = source.startAccessingSecurityScopedResource()
            defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString, isDirectory: true
            )
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            importDirectory = directory
            let target = directory.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: target)
            document = PreviewDocument(url: target, custom: false, pdfBackend: .libreOfficeKit)
        } catch {
            removeImport()
            importFailed = true
        }
    }

    private func removeImport() {
        if let importDirectory {
            try? FileManager.default.removeItem(at: importDirectory)
            self.importDirectory = nil
        }
    }
}

private struct PreviewDocument: Identifiable {
    let url: URL
    let custom: Bool
    let pdfBackend: OfficePDFBackend

    var id: URL { url }
}

private struct DocumentPreview: View {
    private static let navy = OfficePreviewTheme(
        canvas: Color(red: 0.05, green: 0.08, blue: 0.15),
        controlsBackground: Color(red: 0.09, green: 0.14, blue: 0.23),
        foreground: Color(red: 0.93, green: 0.96, blue: 0.99),
        secondaryForeground: Color(red: 0.67, green: 0.76, blue: 0.83),
        accent: Color(red: 0.28, green: 0.88, blue: 0.78),
        border: Color(red: 0.19, green: 0.29, blue: 0.39)
    )

    let document: PreviewDocument
    let close: () -> Void
    @State private var navyEnabled = true
    @State private var sharing = false

    var body: some View {
        let themed = document.custom && navyEnabled
        let theme = themed ? Self.navy : .system

        DemoNavigation {
            if #available(iOS 16, *) {
                previewContent(theme: theme)
                    .toolbarBackground(theme.controlsBackground, for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
                    .toolbarColorScheme(themed ? .dark : nil, for: .navigationBar)
            } else {
                previewContent(theme: theme)
            }
        }
        .sheet(isPresented: $sharing) { DocumentShareSheet(file: document.url) }
    }

    private func previewContent(theme: OfficePreviewTheme) -> some View {
        Group {
            if document.custom {
                if let preview = OfficeFilePreview(file: document.url, pdfBackend: document.pdfBackend, theme: theme, bottomControls: {
                    CustomPreviewControls(controls: $0, theme: theme)
                }) {
                    preview
                } else {
                    unavailable
                }
            } else if let preview = OfficeFilePreview(file: document.url, pdfBackend: document.pdfBackend) {
                preview
            } else {
                unavailable
            }
        }
        .navigationTitle(document.url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .tint(theme.accent)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: close) {
                    Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if document.custom {
                    Button {
                        navyEnabled.toggle()
                    } label: {
                        Label("Toggle preview theme", systemImage: navyEnabled ? "sun.max" : "moon")
                            .labelStyle(.iconOnly)
                    }
                }
                if #available(iOS 16, *) {
                    ShareLink(item: document.url)
                } else {
                    Button {
                        sharing = true
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var unavailable: some View {
        if #available(iOS 17, *) {
            ContentUnavailableView("Preview unavailable", systemImage: "doc.badge.ellipsis")
        } else {
            Label("Preview unavailable", systemImage: "doc.badge.ellipsis")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct DocumentShareSheet: UIViewControllerRepresentable {
    let file: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct CustomPreviewControls: View {
    let controls: OfficePreviewControls
    let theme: OfficePreviewTheme

    private var isSheet: Bool { controls.sheetName != nil }

    private var position: String {
        isSheet
            ? "Sheet \(controls.index + 1) of \(controls.count)"
            : "Page \(controls.index + 1) of \(controls.count)"
    }

    var body: some View {
        HStack(spacing: 10) {
            navigationButton(
                isSheet ? "Previous sheet" : "Previous page",
                symbol: "arrow.left",
                enabled: controls.canGoPrevious,
                action: controls.previous
            )
            Menu {
                ForEach(0..<controls.count, id: \.self) { index in
                    Button(isSheet ? "Go to sheet \(index + 1)" : "Go to page \(index + 1)") {
                        controls.goTo(index)
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(position).font(.subheadline.weight(.semibold).monospacedDigit())
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.accent)
                    }
                    if let sheetName = controls.sheetName {
                        Text(sheetName)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryForeground)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .lineLimit(1)
                .foregroundStyle(theme.foreground)
                .padding(.horizontal, 8)
            }
            .disabled(controls.count == 0)
            .accessibilityLabel(position)
            navigationButton(
                isSheet ? "Next sheet" : "Next page",
                symbol: "arrow.right",
                enabled: controls.canGoNext,
                action: controls.next
            )
            Button(action: controls.resetZoom) {
                Text("\(Int((controls.zoom * 100).rounded()))%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(controls.zoom == 1 ? theme.secondaryForeground : theme.accent)
                    .frame(minWidth: 48, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(controls.zoom == 1)
            .accessibilityLabel("Reset zoom")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func navigationButton(
        _ title: String,
        symbol: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(enabled ? theme.accent : theme.secondaryForeground)
                .frame(width: 44, height: 44)
                .background(theme.accent.opacity(enabled ? 0.13 : 0.04), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}
