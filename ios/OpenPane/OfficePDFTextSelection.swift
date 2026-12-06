import PDFKit
import UIKit

/// Reads the original PDF's text layer over the pages drawn by LibreOfficeKit.
final class OfficePDFTextSelection: NSObject, UIGestureRecognizerDelegate {
    private struct Selection {
        let pageIndex: Int
        let word: NSRange
        var text: PDFSelection
    }

    private let file: URL
    private let pages: [CGRect]
    private let documentWidth: CGFloat
    private weak var viewport: UIScrollView?
    private weak var paper: UIView?
    private lazy var document = PDFDocument(url: file)
    private var editMenu: UIInteraction?
    private let highlight = CAShapeLayer()
    private var selection: Selection?
    private var menuID: UUID?

    init(file: URL, pages: [CGRect], documentWidth: CGFloat, viewport: UIScrollView, paper: UIView,
         zoomGesture: UITapGestureRecognizer) {
        self.file = file
        self.pages = pages
        self.documentWidth = documentWidth
        self.viewport = viewport
        self.paper = paper
        super.init()

        highlight.fillColor = UIColor.systemBlue.withAlphaComponent(0.25).cgColor
        paper.layer.addSublayer(highlight)
        if #available(iOS 16, *) {
            let menu = UIEditMenuInteraction(delegate: self)
            editMenu = menu
            viewport.addInteraction(menu)
        } else {
            NotificationCenter.default.addObserver(self, selector: #selector(legacyMenuDidHide(_:)),
                                                   name: UIMenuController.didHideMenuNotification,
                                                   object: UIMenuController.shared)
        }

        let press = UILongPressGestureRecognizer(target: self, action: #selector(selectText(_:)))
        viewport.addGestureRecognizer(press)
        viewport.panGestureRecognizer.require(toFail: press)

        let tap = UITapGestureRecognizer(target: self, action: #selector(clear))
        tap.delegate = self
        tap.require(toFail: zoomGesture)
        viewport.addGestureRecognizer(tap)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        selection != nil
    }

    private var selectedText: String? {
        guard let text = selection?.text.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    var canCopy: Bool { selectedText != nil }

    func copyText() {
        guard let text = selectedText else { return }
        UIPasteboard.general.string = text
        clear()
    }

    @objc func clear() {
        selection = nil
        highlight.path = nil
        if #available(iOS 16, *) {
            if menuID != nil {
                menuID = nil
                (editMenu as? UIEditMenuInteraction)?.dismissMenu()
            }
        } else if let viewport, viewport.isFirstResponder {
            viewport.resignFirstResponder()
            if UIMenuController.shared.isMenuVisible {
                UIMenuController.shared.hideMenu(from: viewport)
            }
        }
    }

    @objc private func legacyMenuDidHide(_ notification: Notification) {
        guard viewport?.isFirstResponder == true else { return }
        clear()
    }

    @objc private func selectText(_ gesture: UILongPressGestureRecognizer) {
        guard let paper, let viewport else { return }
        let point = gesture.location(in: paper)
        switch gesture.state {
        case .began:
            clear()
            guard let document, document.allowsCopying, document.pageCount == pages.count,
                  documentWidth > 0, paper.bounds.width > 0 else { return }
            let scale = paper.bounds.width / documentWidth
            let logicalPoint = CGPoint(x: point.x / scale, y: point.y / scale)
            guard let index = pages.firstIndex(where: { $0.contains(logicalPoint) }),
                  let page = document.page(at: index), let transform = pageTransform(page, at: index) else { return }
            let pagePoint = point.applying(transform.inverted())
            guard let character = characterIndex(at: pagePoint, on: page),
                  let word = page.selectionForWord(at: pagePoint)
                    ?? page.selection(for: NSRange(location: character, length: 1)),
                  word.numberOfTextRanges(on: page) > 0 else { return }
            let range = word.range(at: 0, on: page)
            guard range.location != NSNotFound, range.length > 0 else { return }
            selection = Selection(pageIndex: index, word: range, text: word)
            drawSelection(word, on: page, transform: transform)
        case .changed:
            guard var selection, let page = document?.page(at: selection.pageIndex),
                  let transform = pageTransform(page, at: selection.pageIndex),
                  let character = characterIndex(at: point.applying(transform.inverted()), on: page) else { return }
            let lower = min(selection.word.location, character)
            let upper = max(NSMaxRange(selection.word), character + 1)
            guard let text = page.selection(for: NSRange(location: lower, length: upper - lower)) else { return }
            selection.text = text
            self.selection = selection
            drawSelection(text, on: page, transform: transform)
        case .ended:
            guard canCopy else {
                clear()
                return
            }
            if #available(iOS 16, *) {
                let id = UUID()
                menuID = id
                (editMenu as? UIEditMenuInteraction)?.presentEditMenu(with: UIEditMenuConfiguration(
                    identifier: id as NSUUID, sourcePoint: gesture.location(in: viewport)
                ))
            } else if viewport.becomeFirstResponder() {
                let rect = selectionRect(in: viewport)
                let anchor = rect.isEmpty || rect.isNull
                    ? CGRect(origin: gesture.location(in: viewport), size: CGSize(width: 1, height: 1))
                    : rect
                UIMenuController.shared.showMenu(from: viewport, rect: anchor)
            }
        case .cancelled, .failed:
            clear()
        default:
            break
        }
    }

    private func characterIndex(at point: CGPoint, on page: PDFPage) -> Int? {
        let index = page.characterIndex(at: point)
        return (0..<page.numberOfCharacters).contains(index) ? index : nil
    }

    private func pageTransform(_ page: PDFPage, at index: Int) -> CGAffineTransform? {
        guard let paper, let reference = page.pageRef else { return nil }
        let scale = paper.bounds.width / documentWidth
        let frame = pages[index].applying(CGAffineTransform(scaleX: scale, y: scale))
        guard !frame.isEmpty else { return nil }
        // Core Graphics maps the cropped, rotated page to a bottom-up rectangle.
        return reference.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: frame.size),
                                             rotate: 0, preserveAspectRatio: false)
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: frame.minX, ty: frame.maxY))
    }

    private func drawSelection(_ text: PDFSelection, on page: PDFPage, transform: CGAffineTransform) {
        let path = CGMutablePath()
        for line in text.selectionsByLine() {
            let bounds = line.bounds(for: page).intersection(page.bounds(for: .cropBox))
            if !bounds.isEmpty { path.addRect(bounds.applying(transform)) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let paper { highlight.frame = paper.bounds }
        highlight.path = path
        CATransaction.commit()
    }

    private func selectionRect(in viewport: UIView) -> CGRect {
        guard let paper, let bounds = highlight.path?.boundingBoxOfPath else { return .null }
        return paper.convert(bounds, to: viewport).intersection(viewport.bounds)
    }
}

@available(iOS 16, *)
extension OfficePDFTextSelection: UIEditMenuInteractionDelegate {
    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let text = selectedText else { return nil }
        return UIMenu(children: [UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
            UIPasteboard.general.string = text
            self?.clear()
        }])
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        guard let viewport else { return .null }
        return selectionRect(in: viewport)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
                             animator: any UIEditMenuInteractionAnimating) {
        if let menuID, configuration.identifier as? UUID == menuID {
            self.menuID = nil
            clear()
        }
    }
}
