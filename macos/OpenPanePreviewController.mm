#import "OpenPanePreviewController.h"
#import "OpenPaneLibreOfficeDocument.h"
#import <PDFKit/PDFKit.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>

namespace {
constexpr CGFloat pageInset = 16;
constexpr CGFloat minimumZoom = 1;
constexpr CGFloat maximumZoom = 4;
constexpr CGFloat tileSidePixels = 768;
constexpr NSUInteger cachePixelLimit = 64 * 1024 * 1024 / 4;

struct PreviewTile {
    NSUInteger page;
    NSRect source;
    NSSize pixels;
    CGFloat density;
    bool sharp;
};

struct PinchAnchor {
    NSUInteger page;
    NSPoint position;
};

void pinToEdges(NSView *view, NSView *container) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [view.topAnchor constraintEqualToAnchor:container.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];
}
}

@interface OpenPanePreviewController ()
@property (nonatomic, readwrite) NSUInteger partCount;
@property (nonatomic, readonly) NSString *selectedPDFText;
- (void)drawPaperInRect:(NSRect)dirtyRect;
- (BOOL)beginPDFSelectionAt:(NSPoint)point word:(BOOL)word;
- (BOOL)extendPDFSelectionTo:(NSPoint)point;
- (void)endPDFSelection;
- (void)clearPDFSelection;
@end

@interface OpenPanePaperView : NSView
@property (nonatomic, weak) OpenPanePreviewController *preview;
@end

@implementation OpenPanePaperView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)dirtyRect { [self.preview drawPaperInRect:dirtyRect]; }

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if ([self.preview beginPDFSelectionAt:point word:event.clickCount > 1]) {
        [self.window makeFirstResponder:self];
    } else {
        [super mouseDown:event];
    }
}

- (void)mouseDragged:(NSEvent *)event {
    if ([self.preview extendPDFSelectionTo:[self convertPoint:event.locationInWindow fromView:nil]]) {
        [self autoscroll:event];
    } else {
        [super mouseDragged:event];
    }
}

- (void)mouseUp:(NSEvent *)event {
    [self.preview endPDFSelection];
}

- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqualToString:@"\033"] && self.preview.selectedPDFText) {
        [self.preview clearPDFSelection];
    } else {
        [super keyDown:event];
    }
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
    return item.action != @selector(copy:) || self.preview.selectedPDFText != nil;
}

- (void)copy:(id)sender {
    NSString *text = self.preview.selectedPDFText;
    if (!text) return;
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    [pasteboard clearContents];
    [pasteboard setString:text forType:NSPasteboardTypeString];
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (!self.preview.selectedPDFText) return [super menuForEvent:event];
    NSMenu *menu = [[NSMenu alloc] init];
    [menu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@""].target = self;
    return menu;
}
@end

@interface OpenPaneRenderedTile : NSObject {
@public
    PreviewTile request;
    NSImage *image;
}
@end

@implementation OpenPaneRenderedTile
@end

@implementation OpenPanePreviewController {
    NSURL *_fileURL;
    NSString *_fileExtension;
    OpenPaneLibreOfficeDocument *_document;
    PDFDocument *_pdfTextDocument;
    OpenPanePDFBackend _pdfBackend;
    PDFView *_nativePDFView;
    CGFloat _nativePDFFitScale;
    NSUInteger _initialPDFPage;
    PDFSelection *_pdfSelection;
    PDFPage *_selectionAnchorPage;
    NSUInteger _selectionAnchorCharacter;
    NSArray<NSValue *> *_pageSources;
    BOOL _continuous;
    NSUInteger _displayedPart;
    NSScrollView *_scrollView;
    OpenPanePaperView *_paper;
    NSTextField *_status;
    NSStackView *_navigation;
    NSPopUpButton *_parts;
    NSButton *_previous;
    NSButton *_next;
    NSButton *_zoomOut;
    NSButton *_zoomReset;
    NSButton *_zoomIn;
    std::vector<NSRect> _pageFrames;
    NSMutableArray<OpenPaneRenderedTile *> *_tiles;
    NSSize _layoutViewport;
    CGFloat _layoutZoom;
    CGFloat _backingScale;
    NSRect _lastViewport;
    NSPoint _scrollDirection;
    BOOL _layingOut;
    BOOL _rendering;
    std::optional<PinchAnchor> _pinchAnchor;
    dispatch_block_t _settleWork;
}

- (instancetype)initWithFileURL:(NSURL *)fileURL {
    return [self initWithFileURL:fileURL pdfBackend:OpenPanePDFBackendLibreOfficeKit];
}

- (instancetype)initWithFileURL:(NSURL *)fileURL pdfBackend:(OpenPanePDFBackend)pdfBackend {
    NSString *extension = fileURL.pathExtension.lowercaseString;
    if (!fileURL.isFileURL || ![@[@"docx", @"xlsx", @"pptx", @"pdf"] containsObject:extension]) return nil;
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _fileURL = [fileURL copy];
        _fileExtension = extension;
        _pdfBackend = [extension isEqualToString:@"pdf"] ? pdfBackend : OpenPanePDFBackendLibreOfficeKit;
        _continuous = [extension isEqualToString:@"docx"] || [extension isEqualToString:@"pdf"];
        _tiles = [NSMutableArray array];
        _zoomFactor = minimumZoom;
        _showsNavigationBar = YES;
    }
    return self;
}

- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 740, 560)];
    NSView *viewport = [[NSView alloc] init];
    if (_pdfBackend == OpenPanePDFBackendPDFKit) {
        _nativePDFView = [[PDFView alloc] initWithFrame:NSZeroRect];
        _nativePDFView.displayMode = kPDFDisplaySinglePageContinuous;
        _nativePDFView.autoScales = YES;
        pinToEdges(_nativePDFView, viewport);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(nativePDFPageChanged:)
                                                   name:PDFViewPageChangedNotification object:_nativePDFView];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(nativePDFScaleChanged:)
                                                   name:PDFViewScaleChangedNotification object:_nativePDFView];
    } else {
        _scrollView = [[NSScrollView alloc] init];
        _scrollView.hasVerticalScroller = YES;
        _scrollView.hasHorizontalScroller = YES;
        _scrollView.autohidesScrollers = YES;
        _scrollView.backgroundColor = NSColor.underPageBackgroundColor;
        _paper = [[OpenPanePaperView alloc] init];
        _paper.preview = self;
        _scrollView.documentView = _paper;
        [_scrollView addGestureRecognizer:[[NSMagnificationGestureRecognizer alloc] initWithTarget:self
                                                                                             action:@selector(pinch:)]];
        _scrollView.contentView.postsBoundsChangedNotifications = YES;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(viewportDidScroll:)
                                                   name:NSViewBoundsDidChangeNotification object:_scrollView.contentView];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(backingDidChange:)
                                                   name:NSWindowDidChangeBackingPropertiesNotification object:nil];
        pinToEdges(_scrollView, viewport);
    }

    _status = [NSTextField labelWithString:@"Opening document…"];
    _status.textColor = NSColor.secondaryLabelColor;
    _status.translatesAutoresizingMaskIntoConstraints = NO;
    [viewport addSubview:_status];
    [NSLayoutConstraint activateConstraints:@[
        [_status.centerXAnchor constraintEqualToAnchor:viewport.centerXAnchor],
        [_status.centerYAnchor constraintEqualToAnchor:viewport.centerYAnchor],
    ]];

    _previous = [NSButton buttonWithTitle:@"‹" target:self action:@selector(previous:)];
    [_previous setAccessibilityLabel:@"Previous"];
    _next = [NSButton buttonWithTitle:@"›" target:self action:@selector(next:)];
    [_next setAccessibilityLabel:@"Next"];
    _parts = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _parts.target = self;
    _parts.action = @selector(selectPart:);
    [_parts setAccessibilityLabel:@"Document position"];

    _zoomOut = [NSButton buttonWithTitle:@"−" target:self action:@selector(zoomOut:)];
    [_zoomOut setAccessibilityLabel:@"Zoom out"];
    _zoomReset = [NSButton buttonWithTitle:@"100%" target:self action:@selector(resetZoom:)];
    _zoomReset.toolTip = @"Reset zoom";
    _zoomIn = [NSButton buttonWithTitle:@"+" target:self action:@selector(zoomIn:)];
    [_zoomIn setAccessibilityLabel:@"Zoom in"];

    _navigation = [NSStackView stackViewWithViews:@[_previous, _parts, _next, _zoomOut, _zoomReset, _zoomIn]];
    _navigation.edgeInsets = NSEdgeInsetsMake(7, 12, 7, 12);
    _navigation.hidden = !_showsNavigationBar;
    NSStackView *layout = [NSStackView stackViewWithViews:@[viewport, _navigation]];
    layout.orientation = NSUserInterfaceLayoutOrientationVertical;
    layout.alignment = NSLayoutAttributeCenterX;
    layout.spacing = 0;
    pinToEdges(layout, root);
    [viewport.widthAnchor constraintEqualToAnchor:layout.widthAnchor].active = YES;
    [viewport setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationVertical];

    self.view = root;
    [self updateNavigation];
    if (_nativePDFView) [self openNativePDF];
    else [self openDocument];
}

- (void)openNativePDF {
    NSURL *file = _fileURL;
    __weak OpenPanePreviewController *owner = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL scoped = [file startAccessingSecurityScopedResource];
        NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
        if (scoped) [file stopAccessingSecurityScopedResource];
        PDFDocument *document = data ? [[PDFDocument alloc] initWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (!controller) return;
            if (!document || document.isLocked || document.pageCount == 0) {
                controller->_status.stringValue = @"Unable to open this document.";
                return;
            }

            controller.partCount = document.pageCount;
            [controller populateParts];
            controller->_nativePDFView.document = document;
            controller->_status.hidden = YES;
            [controller layoutPage];
            const NSUInteger initialPage = controller->_initialPDFPage;
            if (initialPage < document.pageCount) controller.currentPart = initialPage;
            [controller updateNavigation];
        });
    });
}

- (void)nativePDFPageChanged:(NSNotification *)notification {
    PDFPage *page = _nativePDFView.currentPage;
    if (!page) return;
    NSUInteger index = [_nativePDFView.document indexForPage:page];
    if (index >= self.partCount) return;
    _currentPart = index;
    [self updateNavigation];
}

- (void)nativePDFScaleChanged:(NSNotification *)notification {
    if (_layingOut || _nativePDFFitScale <= 0) return;
    CGFloat zoom = _nativePDFView.autoScales ? minimumZoom : _nativePDFView.scaleFactor / _nativePDFFitScale;
    if (!std::isfinite(zoom)) return;
    _zoomFactor = std::clamp(zoom, minimumZoom, maximumZoom);
    [self updateNavigation];
}

- (void)applyNativePDFZoom {
    if (_nativePDFFitScale <= 0) return;
    _layingOut = YES;
    _nativePDFView.autoScales = NO;
    _nativePDFView.maxScaleFactor = _nativePDFFitScale * maximumZoom;
    _nativePDFView.minScaleFactor = _nativePDFFitScale * minimumZoom;
    _nativePDFView.scaleFactor = _nativePDFFitScale * _zoomFactor;
    _nativePDFView.autoScales = _zoomFactor == minimumZoom;
    _layingOut = NO;
}

- (void)openDocument {
    if (![OpenPaneLibreOfficeDocument runtimeAvailable]) {
        _status.stringValue = @"The OpenPane runtime is missing from this app.";
        return;
    }
    NSURL *file = _fileURL;
    NSString *extension = _fileExtension;
    __weak OpenPanePreviewController *owner = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL scoped = [file startAccessingSecurityScopedResource];
        OpenPaneLibreOfficeDocument *document = [OpenPaneLibreOfficeDocument openFile:file extension:extension];
        PDFDocument *pdf = nil;
        if (document && [extension isEqualToString:@"pdf"]) {
            NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
            if (data) pdf = [[PDFDocument alloc] initWithData:data];
        }
        if (scoped) [file stopAccessingSecurityScopedResource];

        NSArray<NSValue *> *sources = document.wordPages;
        if (document && [extension isEqualToString:@"pdf"]) {
            NSMutableArray<NSValue *> *pages = [NSMutableArray arrayWithCapacity:document.partNames.count];
            for (NSUInteger page = 0; page < document.partNames.count && owner; page++) {
                NSSize size = [document sizeForPart:page];
                if (size.width <= 0 || size.height <= 0) break;
                [pages addObject:[NSValue valueWithRect:NSMakeRect(0, 0, size.width, size.height)]];
            }
            if (pages.count == document.partNames.count) sources = pages;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (!controller) return;
            if (pdf.allowsCopying && pdf.pageCount == sources.count) controller->_pdfTextDocument = pdf;
            [controller displayDocument:document pageSources:sources];
        });
    });
}

- (void)displayDocument:(OpenPaneLibreOfficeDocument *)document pageSources:(NSArray<NSValue *> *)sources {
    _document = document;
    self.partCount = _continuous ? sources.count : document.partNames.count;
    if (!document || self.partCount == 0) {
        _status.stringValue = @"Unable to open this document.";
        return;
    }

    [self populateParts];
    if (_continuous) {
        _pageSources = sources;
        [self layoutPage];
    } else {
        [self displayPart];
    }
    [self updateNavigation];
}

- (void)populateParts {
    BOOL workbook = [_fileExtension isEqualToString:@"xlsx"];
    NSString *unit = [_fileExtension isEqualToString:@"pptx"] ? @"Slide" : @"Page";
    for (NSUInteger part = 0; part < self.partCount; part++) {
        NSString *title = workbook ? _document.partNames[part] :
            [NSString stringWithFormat:@"%@ %lu of %lu", unit, (unsigned long)part + 1, (unsigned long)self.partCount];
        [_parts addItemWithTitle:title];
    }
}

- (void)setCurrentPart:(NSUInteger)currentPart {
    if (_pdfBackend == OpenPanePDFBackendPDFKit && self.partCount == 0) {
        _initialPDFPage = currentPart;
        return;
    }
    if (currentPart >= self.partCount || currentPart == _currentPart) return;
    _currentPart = currentPart;
    if (_nativePDFView) {
        PDFPage *page = [_nativePDFView.document pageAtIndex:currentPart];
        if (page) [_nativePDFView goToPage:page];
        [self updateNavigation];
    } else if (_continuous && currentPart < _pageFrames.size()) {
        _layingOut = YES;
        [self scrollToPoint:NSMakePoint(NSMinX(_lastViewport), NSMinY(_pageFrames[currentPart]) - pageInset)];
        _layingOut = NO;
        [self updateNavigation];
        [self refreshViewportMoving:NO];
    } else if (!_continuous) {
        [self displayPart];
    }
}

- (void)setZoomFactor:(CGFloat)zoomFactor {
    if (!std::isfinite(zoomFactor)) return;
    _zoomFactor = std::clamp(zoomFactor, minimumZoom, maximumZoom);
    [self updateNavigation];
    if (_nativePDFView) [self applyNativePDFZoom];
    else [self layoutPage];
}

- (void)pinch:(NSMagnificationGestureRecognizer *)gesture {
    switch (gesture.state) {
        case NSGestureRecognizerStateBegan:
        case NSGestureRecognizerStateChanged: {
            if (_pageFrames.empty()) return;
            NSPoint point = [gesture locationInView:_paper];
            if (!_pinchAnchor || gesture.state == NSGestureRecognizerStateBegan) {
                NSUInteger page = [self pageAtVerticalPosition:point.y];
                NSRect frame = _pageFrames[page];
                // Retain the initial point even when a fit-to-window axis cannot scroll yet.
                _pinchAnchor = PinchAnchor{page, NSMakePoint((point.x - NSMinX(frame)) / NSWidth(frame),
                                                            (point.y - NSMinY(frame)) / NSHeight(frame))};
            }
            CGFloat zoom = std::clamp(_zoomFactor * (1 + gesture.magnification), minimumZoom, maximumZoom);
            gesture.magnification = 0;
            if (!std::isfinite(zoom) || zoom == _zoomFactor) return;
            NSPoint origin = _scrollView.contentView.documentVisibleRect.origin;
            _zoomFactor = zoom;
            [self updateNavigation];
            [self layoutPageAtFocus:NSMakePoint(point.x - origin.x, point.y - origin.y) moving:YES];
            break;
        }
        case NSGestureRecognizerStateEnded:
        case NSGestureRecognizerStateCancelled:
            _pinchAnchor.reset();
            [self refreshViewportMoving:NO];
            break;
        default:
            break;
    }
}

- (void)setShowsNavigationBar:(BOOL)showsNavigationBar {
    _showsNavigationBar = showsNavigationBar;
    _navigation.hidden = !showsNavigationBar;
}

- (void)displayPart {
    _pageSources = nil;
    _pageFrames.clear();
    [_paper setNeedsDisplay:YES];
    _status.hidden = NO;
    _status.stringValue = @"Rendering…";
    [self updateNavigation];

    NSUInteger part = self.currentPart;
    OpenPaneLibreOfficeDocument *document = _document;
    __weak OpenPanePreviewController *owner = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSSize size = [document sizeForPart:part];
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (!controller || controller.currentPart != part) return;
            if (size.width <= 0 || size.height <= 0) {
                controller->_status.stringValue = @"Unable to render this document.";
                return;
            }
            controller->_displayedPart = part;
            controller->_pageSources = @[[NSValue valueWithRect:NSMakeRect(0, 0, size.width, size.height)]];
            [controller layoutPage];
        });
    });
}

- (void)viewDidLayout {
    [super viewDidLayout];
    [self layoutPage];
}

- (void)viewDidAppear {
    [super viewDidAppear];
    [self layoutPage];
}

- (void)backingDidChange:(NSNotification *)notification {
    if (notification.object == _paper.window) [self layoutPage];
}

- (void)scrollToPoint:(NSPoint)point {
    NSClipView *clip = _scrollView.contentView;
    NSRect bounds = clip.bounds;
    bounds.origin = point;
    [clip scrollToPoint:[clip constrainBoundsRect:bounds].origin];
    [_scrollView reflectScrolledClipView:clip];
}

- (void)layoutPage {
    if (_nativePDFView) {
        if (!_nativePDFView.document) return;
        CGFloat fit = _nativePDFView.scaleFactorForSizeToFit;
        if (std::isfinite(fit) && fit > 0 && fabs(fit - _nativePDFFitScale) > 0.001) {
            _nativePDFFitScale = fit;
            [self applyNativePDFZoom];
        }
        return;
    }
    [self layoutPageAtFocus:NSMakePoint(_scrollView.contentSize.width / 2, 0) moving:NO];
}

- (NSUInteger)pageAtVerticalPosition:(CGFloat)y {
    auto next = std::upper_bound(_pageFrames.begin(), _pageFrames.end(), y,
        [](CGFloat position, NSRect frame) { return position < NSMinY(frame); });
    return next == _pageFrames.begin() ? 0 : next - _pageFrames.begin() - 1;
}

- (void)layoutPageAtFocus:(NSPoint)focus moving:(BOOL)moving {
    if (_layingOut || !_pageSources.count) return;
    NSSize viewport = _scrollView.contentSize;
    if (viewport.width <= 2 * pageInset || viewport.height <= 2 * pageInset) return;
    CGFloat backing = _paper.window ? _paper.window.backingScaleFactor : 1;
    if (!_pageFrames.empty() && NSEqualSizes(_layoutViewport, viewport) && _layoutZoom == self.zoomFactor) {
        if (_backingScale != backing) {
            _backingScale = backing;
            [self refreshViewportMoving:NO];
        }
        return;
    }

    _layingOut = YES;
    NSRect visible = _scrollView.contentView.documentVisibleRect;
    const auto pinchAnchor = moving ? _pinchAnchor : std::nullopt;
    NSUInteger anchorPage = pinchAnchor ? pinchAnchor->page : (_continuous ? self.currentPart : 0);
    BOOL keepAnchor = anchorPage < _pageFrames.size();
    NSPoint anchor = NSMakePoint(0.5, 0);
    if (pinchAnchor) {
        anchor = pinchAnchor->position;
    } else if (keepAnchor) {
        NSRect previous = _pageFrames[anchorPage];
        anchor.x = (NSMinX(visible) + focus.x - NSMinX(previous)) / NSWidth(previous);
        anchor.y = (NSMinY(visible) + focus.y - NSMinY(previous)) / NSHeight(previous);
    }

    _layoutViewport = viewport;
    _layoutZoom = self.zoomFactor;
    _backingScale = backing;
    NSRect first = _pageSources.firstObject.rectValue;
    CGFloat fit = std::min((viewport.width - 2 * pageInset) / NSWidth(first),
                           (viewport.height - 2 * pageInset) / NSHeight(first));
    CGFloat width = NSWidth(first) * fit * self.zoomFactor;
    CGFloat paperWidth = std::max(viewport.width, width + 2 * pageInset);
    CGFloat y = pageInset;
    _pageFrames.clear();
    for (NSValue *value in _pageSources) {
        NSRect source = value.rectValue;
        CGFloat height = width * NSHeight(source) / NSWidth(source);
        if (!_continuous) y = std::max(pageInset, (viewport.height - height) / 2);
        _pageFrames.push_back(NSMakeRect((paperWidth - width) / 2, y, width, height));
        y += height + pageInset;
    }
    [_paper setFrameSize:NSMakeSize(paperWidth, std::max(viewport.height, y))];
    NSRect frame = _pageFrames[anchorPage];
    NSPoint destination = NSMakePoint(NSMinX(frame) + anchor.x * NSWidth(frame) - focus.x,
                                      NSMinY(frame) + (keepAnchor ? anchor.y * NSHeight(frame) - focus.y : -pageInset));
    [self scrollToPoint:destination];
    [_paper setNeedsDisplay:YES];
    _layingOut = NO;
    if (moving) [self updateVisiblePage];
    [self refreshViewportMoving:moving];
}

- (void)viewportDidScroll:(NSNotification *)notification {
    if (_layingOut || _pageFrames.empty()) return;
    if (NSEqualRects(_lastViewport, NSIntersectionRect(_scrollView.contentView.documentVisibleRect, _paper.bounds))) return;
    [self updateVisiblePage];
    [self refreshViewportMoving:YES];
}

- (void)updateVisiblePage {
    if (!_continuous) return;
    NSRect visible = _scrollView.contentView.documentVisibleRect;
    NSUInteger page = [self pageAtVerticalPosition:NSMinY(visible) + NSHeight(visible) * 0.20];
    if (page != _currentPart) {
        _currentPart = page;
        [self updateNavigation];
    }
}

- (void)refreshViewportMoving:(BOOL)moving {
    NSRect viewport = NSIntersectionRect(_scrollView.contentView.documentVisibleRect, _paper.bounds);
    if (NSIsEmptyRect(viewport)) return;
    if (_settleWork) {
        dispatch_block_cancel(_settleWork);
        _settleWork = nil;
    }
    if (moving) {
        CGFloat dx = NSMinX(viewport) - NSMinX(_lastViewport);
        CGFloat dy = NSMinY(viewport) - NSMinY(_lastViewport);
        _scrollDirection = NSMakePoint((dx > 0) - (dx < 0), (dy > 0) - (dy < 0));
        __weak OpenPanePreviewController *owner = self;
        _settleWork = dispatch_block_create(DISPATCH_BLOCK_INHERIT_QOS_CLASS, ^{
            OpenPanePreviewController *controller = owner;
            if (!controller) return;
            controller->_settleWork = nil;
            [controller renderViewport];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 95 * NSEC_PER_MSEC), dispatch_get_main_queue(), _settleWork);
    }
    _lastViewport = viewport;
    if (!_status.hidden) {
        for (OpenPaneRenderedTile *tile in _tiles) {
            if (!NSIntersectsRect([self frameForTile:tile->request], viewport)) continue;
            _status.hidden = YES;
            break;
        }
    }
    [self renderViewport];
}

- (NSRect)frameForTile:(const PreviewTile &)tile {
    NSUInteger index = _continuous ? tile.page : 0;
    if (index >= _pageFrames.size() || (!_continuous && tile.page != _displayedPart)) return NSZeroRect;
    NSRect frame = _pageFrames[index];
    NSRect source = _pageSources[index].rectValue;
    CGFloat scale = NSWidth(frame) / NSWidth(source);
    return NSMakeRect(NSMinX(frame) + (NSMinX(tile.source) - NSMinX(source)) * scale,
                      NSMinY(frame) + (NSMinY(tile.source) - NSMinY(source)) * scale,
                      NSWidth(tile.source) * scale, NSHeight(tile.source) * scale);
}

- (void)drawPaperInRect:(NSRect)dirtyRect {
    [NSColor.whiteColor setFill];
    for (NSRect page : _pageFrames) {
        if (NSIntersectsRect(dirtyRect, page)) NSRectFill(NSIntersectionRect(page, dirtyRect));
    }
    for (OpenPaneRenderedTile *tile in _tiles) {
        NSRect frame = [self frameForTile:tile->request];
        if (NSIntersectsRect(dirtyRect, frame)) {
            [tile->image drawInRect:frame fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                          fraction:1 respectFlipped:YES hints:nil];
        }
    }
    if (_pdfSelection) [self drawPDFSelectionInRect:dirtyRect];
}

- (CGAffineTransform)transformForPDFPage:(PDFPage *)page frame:(NSRect)frame {
    CGPDFPageRef reference = page.pageRef;
    CGRect bounds = CGRectIntersection(CGPDFPageGetBoxRect(reference, kCGPDFCropBox),
                                       CGPDFPageGetBoxRect(reference, kCGPDFMediaBox));
    if (CGRectIsEmpty(bounds)) return CGAffineTransformIdentity;
    NSSize size = bounds.size;
    if (CGPDFPageGetRotationAngle(reference) % 180 != 0) std::swap(size.width, size.height);
    // Apply crop and rotation at PDF size, then explicitly scale and flip into the AppKit paper.
    CGAffineTransform crop = CGPDFPageGetDrawingTransform(reference, kCGPDFCropBox,
        CGRectMake(0, 0, size.width, size.height), 0, false);
    return CGAffineTransformConcat(crop, CGAffineTransformMake(NSWidth(frame) / size.width, 0, 0,
        -NSHeight(frame) / size.height, NSMinX(frame), NSMaxY(frame)));
}

- (PDFPage *)pdfPageAtPoint:(NSPoint)point pdfPoint:(NSPoint *)pdfPoint {
    if (!_pdfTextDocument || _pageFrames.empty()) return nil;
    NSUInteger index = [self pageAtVerticalPosition:point.y];
    NSRect frame = _pageFrames[index];
    if (!NSPointInRect(point, frame)) return nil;
    PDFPage *page = [_pdfTextDocument pageAtIndex:index];
    if (!page.pageRef) return nil;
    *pdfPoint = CGPointApplyAffineTransform(point, CGAffineTransformInvert([self transformForPDFPage:page frame:frame]));
    return page;
}

- (NSString *)selectedPDFText {
    NSString *text = _pdfSelection.string;
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length ? text : nil;
}

- (void)clearPDFSelection {
    if (_pdfSelection) [_paper setNeedsDisplayInRect:_lastViewport];
    _pdfSelection = nil;
    [self endPDFSelection];
}

- (BOOL)beginPDFSelectionAt:(NSPoint)point word:(BOOL)word {
    [self clearPDFSelection];
    NSPoint pdfPoint;
    PDFPage *page = [self pdfPageAtPoint:point pdfPoint:&pdfPoint];
    if (!page) return NO;
    NSInteger character = [page characterIndexAtPoint:pdfPoint];
    if (character < 0 || static_cast<NSUInteger>(character) >= page.numberOfCharacters) return NO;
    _selectionAnchorPage = page;
    _selectionAnchorCharacter = character;
    if (word) {
        _pdfSelection = [page selectionForWordAtPoint:pdfPoint];
        [_paper setNeedsDisplayInRect:_lastViewport];
    }
    return YES;
}

- (BOOL)extendPDFSelectionTo:(NSPoint)point {
    if (!_selectionAnchorPage) return NO;
    NSPoint pdfPoint;
    PDFPage *page = [self pdfPageAtPoint:point pdfPoint:&pdfPoint];
    if (!page) return YES;
    NSInteger character = [page characterIndexAtPoint:pdfPoint];
    if (character < 0 || static_cast<NSUInteger>(character) >= page.numberOfCharacters) return YES;
    NSUInteger selectionPage = [_pdfTextDocument indexForPage:_selectionAnchorPage];
    NSUInteger endPage = [_pdfTextDocument indexForPage:page];
    if (endPage < selectionPage ||
        (endPage == selectionPage && static_cast<NSUInteger>(character) < _selectionAnchorCharacter)) {
        _pdfSelection = [_pdfTextDocument selectionFromPage:page atCharacterIndex:character
                                                    toPage:_selectionAnchorPage atCharacterIndex:_selectionAnchorCharacter];
    } else {
        _pdfSelection = [_pdfTextDocument selectionFromPage:_selectionAnchorPage atCharacterIndex:_selectionAnchorCharacter
                                                    toPage:page atCharacterIndex:character];
    }
    [_paper setNeedsDisplayInRect:_lastViewport];
    return YES;
}

- (void)endPDFSelection {
    _selectionAnchorPage = nil;
}

- (void)drawPDFSelectionInRect:(NSRect)dirtyRect {
    [[NSColor.selectedTextBackgroundColor colorWithAlphaComponent:0.35] setFill];
    for (PDFSelection *line in _pdfSelection.selectionsByLine) {
        for (PDFPage *page in line.pages) {
            NSUInteger index = [_pdfTextDocument indexForPage:page];
            if (index >= _pageFrames.size()) continue;
            NSRect frame = _pageFrames[index];
            if (!NSIntersectsRect(frame, dirtyRect) || !page.pageRef) continue;
            NSRect text = CGRectApplyAffineTransform([line boundsForPage:page], [self transformForPDFPage:page frame:frame]);
            NSRect highlight = NSIntersectionRect(frame, text);
            if (!NSIsEmptyRect(highlight)) NSRectFillUsingOperation(highlight, NSCompositingOperationSourceOver);
        }
    }
}

- (CGFloat)sharpDensityForPage:(NSUInteger)index {
    NSRect source = _pageSources[index].rectValue;
    CGFloat scale = NSWidth(_pageFrames[index]) / NSWidth(source) * _backingScale;
    if ([_fileExtension isEqualToString:@"pdf"]) {
        for (CGFloat level : {1.0, 1.25, 1.5, 2.0, 3.0, 4.0}) {
            if (level >= _layoutZoom) return scale * level / _layoutZoom;
        }
    }
    return scale;
}

- (BOOL)hasCoverage:(NSRect)area forTile:(const PreviewTile &)request {
    std::vector<NSRect> missing{area};
    for (OpenPaneRenderedTile *tile in _tiles.reverseObjectEnumerator) {
        if (tile->request.page != request.page || tile->request.density < request.density * 0.99 ||
            !NSIntersectsRect(area, tile->request.source)) continue;
        std::vector<NSRect> remainder;
        for (NSRect rect : missing) {
            NSRect overlap = NSIntersectionRect(rect, tile->request.source);
            if (NSIsEmptyRect(overlap)) {
                remainder.push_back(rect);
                continue;
            }
            for (NSRect strip : {
                NSMakeRect(NSMinX(rect), NSMinY(rect), NSWidth(rect), NSMinY(overlap) - NSMinY(rect)),
                NSMakeRect(NSMinX(rect), NSMaxY(overlap), NSWidth(rect), NSMaxY(rect) - NSMaxY(overlap)),
                NSMakeRect(NSMinX(rect), NSMinY(overlap), NSMinX(overlap) - NSMinX(rect), NSHeight(overlap)),
                NSMakeRect(NSMaxX(overlap), NSMinY(overlap), NSMaxX(rect) - NSMaxX(overlap), NSHeight(overlap))
            }) {
                if (!NSIsEmptyRect(strip)) remainder.push_back(strip);
            }
        }
        if (remainder.empty()) return YES;
        missing = std::move(remainder);
    }
    return NO;
}

- (BOOL)findTileInRect:(NSRect)region sharp:(BOOL)sharp result:(PreviewTile *)result {
    for (NSUInteger index = 0; index < _pageFrames.size(); index++) {
        NSRect frame = _pageFrames[index];
        NSRect nearby = NSIntersectionRect(region, frame);
        if (NSIsEmptyRect(nearby)) continue;
        NSRect page = _pageSources[index].rectValue;
        CGFloat pointsPerTwip = NSWidth(frame) / NSWidth(page);
        CGFloat density = sharp ? [self sharpDensityForPage:index] : pointsPerTwip * _backingScale * 0.4;
        CGFloat span = std::max(CGFloat(1), std::floor(tileSidePixels / density));
        NSRect wanted = NSIntersectionRect(page, NSIntegralRect(NSMakeRect(
            NSMinX(page) + (NSMinX(nearby) - NSMinX(frame)) / pointsPerTwip,
            NSMinY(page) + (NSMinY(nearby) - NSMinY(frame)) / pointsPerTwip,
            NSWidth(nearby) / pointsPerTwip, NSHeight(nearby) / pointsPerTwip)));
        CGFloat firstX = NSMinX(page) + std::floor((NSMinX(wanted) - NSMinX(page)) / span) * span;
        CGFloat firstY = NSMinY(page) + std::floor((NSMinY(wanted) - NSMinY(page)) / span) * span;
        for (CGFloat y = firstY; y < NSMaxY(wanted); y += span) {
            for (CGFloat x = firstX; x < NSMaxX(wanted); x += span) {
                NSRect area = NSIntersectionRect(page, NSMakeRect(x, y, span, span));
                PreviewTile tile{_continuous ? index : _displayedPart, area,
                    NSMakeSize(std::clamp(std::round(NSWidth(area) * density), CGFloat(1), tileSidePixels),
                               std::clamp(std::round(NSHeight(area) * density), CGFloat(1), tileSidePixels)),
                    density, static_cast<bool>(sharp)};
                if (![self hasCoverage:NSIntersectionRect(area, wanted) forTile:tile]) {
                    *result = tile;
                    return YES;
                }
            }
        }
    }
    return NO;
}

- (void)renderViewport {
    if (_rendering || _pageFrames.empty()) return;
    PreviewTile tile;
    if ((!_settleWork || !_status.hidden) && [self findTileInRect:_lastViewport sharp:YES result:&tile]) {
        [self renderTile:tile];
        return;
    }
    if (!_continuous && !_settleWork) return;
    if ([self findTileInRect:_lastViewport sharp:NO result:&tile]) {
        [self renderTile:tile];
        return;
    }
    if (!_continuous) return;
    NSRect ahead = NSInsetRect(_lastViewport, -24, -24);
    ahead = NSUnionRect(ahead, NSOffsetRect(_lastViewport, _scrollDirection.x * NSWidth(_lastViewport) * 0.75,
                                          _scrollDirection.y * NSHeight(_lastViewport) * 0.75));
    if ([self findTileInRect:ahead sharp:NO result:&tile]) [self renderTile:tile];
}

- (void)renderTile:(PreviewTile)tile {
    _rendering = YES;
    OpenPaneLibreOfficeDocument *document = _document;
    NSUInteger part = [_fileExtension isEqualToString:@"docx"] ? 0 : tile.page;
    __weak OpenPanePreviewController *owner = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageRef image = [document renderPart:part tile:NSRectToCGRect(tile.source) pixels:NSSizeToCGSize(tile.pixels)];
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (controller) {
                controller->_rendering = NO;
                if (image) {
                    if ([controller cacheImage:image forTile:tile]) [controller renderViewport];
                } else if (!controller->_status.hidden) {
                    controller->_status.stringValue = @"Unable to render this document.";
                }
            }
            if (image) CGImageRelease(image);
        });
    });
}

- (BOOL)cacheImage:(CGImageRef)image forTile:(const PreviewTile &)request {
    OpenPaneRenderedTile *tile = [[OpenPaneRenderedTile alloc] init];
    tile->request = request;
    tile->image = [[NSImage alloc] initWithCGImage:image size:request.pixels];
    tile->image.cacheMode = NSImageCacheNever;
    NSUInteger index = [_tiles indexOfObjectPassingTest:^BOOL(OpenPaneRenderedTile *candidate, NSUInteger offset, BOOL *stop) {
        return candidate->request.density > request.density;
    }];
    [_tiles insertObject:tile atIndex:index == NSNotFound ? _tiles.count : index];
    NSRect frame = [self frameForTile:request];
    [_paper setNeedsDisplayInRect:frame];
    if (NSIntersectsRect(frame, _lastViewport)) _status.hidden = YES;

    NSUInteger pixels = 0;
    for (OpenPaneRenderedTile *cached in _tiles) pixels += cached->request.pixels.width * cached->request.pixels.height;
    while (pixels > cachePixelLimit) {
        NSUInteger evict = [_tiles indexOfObjectPassingTest:^BOOL(OpenPaneRenderedTile *candidate, NSUInteger offset, BOOL *stop) {
            return !NSIntersectsRect([self frameForTile:candidate->request], _lastViewport);
        }];
        if (evict == NSNotFound) {
            evict = [_tiles indexOfObjectPassingTest:^BOOL(OpenPaneRenderedTile *candidate, NSUInteger offset, BOOL *stop) {
                NSUInteger page = _continuous ? candidate->request.page : 0;
                return !candidate->request.sharp ||
                    candidate->request.density < [self sharpDensityForPage:page] * 0.99;
            }];
        }
        if (evict == NSNotFound) break;
        OpenPaneRenderedTile *discarded = _tiles[evict];
        [_paper setNeedsDisplayInRect:[self frameForTile:discarded->request]];
        pixels -= discarded->request.pixels.width * discarded->request.pixels.height;
        [_tiles removeObjectAtIndex:evict];
        if (discarded == tile) return NO;
    }
    return YES;
}

- (void)updateNavigation {
    _parts.enabled = self.partCount > 0;
    if (_parts.enabled) [_parts selectItemAtIndex:self.currentPart];
    _previous.enabled = self.currentPart > 0;
    _next.enabled = self.currentPart + 1 < self.partCount;
    _zoomOut.enabled = self.partCount > 0 && self.zoomFactor > minimumZoom;
    _zoomReset.enabled = _zoomOut.enabled;
    _zoomReset.title = [NSString stringWithFormat:@"%.0f%%", self.zoomFactor * 100];
    _zoomIn.enabled = self.partCount > 0 && self.zoomFactor < maximumZoom;
}

- (void)dealloc {
    if (_settleWork) dispatch_block_cancel(_settleWork);
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)previous:(id)sender { if (self.currentPart > 0) self.currentPart -= 1; }
- (void)next:(id)sender { self.currentPart += 1; }
- (void)selectPart:(NSPopUpButton *)sender { self.currentPart = sender.indexOfSelectedItem; }
- (void)zoomOut:(id)sender { self.zoomFactor /= 1.25; }
- (void)zoomIn:(id)sender { self.zoomFactor *= 1.25; }
- (void)resetZoom:(id)sender { self.zoomFactor = minimumZoom; }

@end
