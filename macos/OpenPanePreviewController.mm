#import "OpenPanePreviewController.h"
#import "OpenPaneLibreOfficeDocument.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr CGFloat pageInset = 16;
constexpr CGFloat minimumZoom = 1;
constexpr CGFloat maximumZoom = 4;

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
@end

@implementation OpenPanePreviewController {
    NSURL *_fileURL;
    NSString *_fileExtension;
    OpenPaneLibreOfficeDocument *_document;
    NSArray<NSValue *> *_wordPages;
    NSScrollView *_scrollView;
    NSImageView *_imageView;
    NSTextField *_status;
    NSStackView *_navigation;
    NSPopUpButton *_parts;
    NSButton *_previous;
    NSButton *_next;
    NSButton *_zoomOut;
    NSButton *_zoomReset;
    NSButton *_zoomIn;
    NSSize _requestedPixels;
    NSRect _partBounds;
    NSUInteger _renderRevision;
    dispatch_block_t _pendingRender;
}

- (instancetype)initWithFileURL:(NSURL *)fileURL {
    NSString *extension = fileURL.pathExtension.lowercaseString;
    if (!fileURL.isFileURL || ![@[@"docx", @"xlsx", @"pptx", @"pdf"] containsObject:extension]) return nil;
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _fileURL = [fileURL copy];
        _fileExtension = extension;
        _zoomFactor = minimumZoom;
        _showsNavigationBar = YES;
    }
    return self;
}

- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 740, 560)];
    NSView *viewport = [[NSView alloc] init];
    _scrollView = [[NSScrollView alloc] init];
    _scrollView.hasVerticalScroller = YES;
    _scrollView.hasHorizontalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    _scrollView.backgroundColor = NSColor.underPageBackgroundColor;
    _scrollView.documentView = [[NSView alloc] init];
    _imageView = [[NSImageView alloc] init];
    _imageView.imageScaling = NSImageScaleAxesIndependently;
    [_scrollView.documentView addSubview:_imageView];
    pinToEdges(_scrollView, viewport);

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
    [self openDocument];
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
        if (scoped) [file stopAccessingSecurityScopedResource];

        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (!controller) return;
            [controller displayDocument:document];
        });
    });
}

- (void)displayDocument:(OpenPaneLibreOfficeDocument *)document {
    _document = document;
    _wordPages = document.wordPages;
    BOOL word = [_fileExtension isEqualToString:@"docx"];
    self.partCount = word ? _wordPages.count : document.partNames.count;
    if (!document || self.partCount == 0) {
        _status.stringValue = @"Unable to open this document.";
        return;
    }

    BOOL workbook = [_fileExtension isEqualToString:@"xlsx"];
    NSString *unit = [_fileExtension isEqualToString:@"pptx"] ? @"Slide" : @"Page";
    for (NSUInteger part = 0; part < self.partCount; part++) {
        NSString *title = workbook ? document.partNames[part] :
            [NSString stringWithFormat:@"%@ %lu of %lu", unit, (unsigned long)part + 1, (unsigned long)self.partCount];
        [_parts addItemWithTitle:title];
    }
    [self displayPart];
}

- (void)setCurrentPart:(NSUInteger)currentPart {
    if (currentPart >= self.partCount || currentPart == _currentPart) return;
    _currentPart = currentPart;
    [self displayPart];
}

- (void)setZoomFactor:(CGFloat)zoomFactor {
    if (!std::isfinite(zoomFactor)) return;
    _zoomFactor = std::clamp(zoomFactor, minimumZoom, maximumZoom);
    [self updateNavigation];
    [self layoutPage];
}

- (void)setShowsNavigationBar:(BOOL)showsNavigationBar {
    _showsNavigationBar = showsNavigationBar;
    _navigation.hidden = !showsNavigationBar;
}

- (void)displayPart {
    if (_pendingRender) dispatch_block_cancel(_pendingRender);
    NSUInteger revision = ++_renderRevision;
    _imageView.image = nil;
    _status.hidden = NO;
    _status.stringValue = @"Rendering…";
    _partBounds = NSZeroRect;
    _requestedPixels = NSZeroSize;
    [self updateNavigation];

    NSUInteger part = self.currentPart;
    if (_wordPages.count) {
        [self showPartBounds:_wordPages[part].rectValue];
        return;
    }
    OpenPaneLibreOfficeDocument *document = _document;
    __weak OpenPanePreviewController *owner = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSSize size = [document sizeForPart:part];
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (controller && controller->_renderRevision == revision) {
                [controller showPartBounds:NSMakeRect(0, 0, size.width, size.height)];
            }
        });
    });
}

- (void)showPartBounds:(NSRect)bounds {
    if (NSIsEmptyRect(bounds)) {
        _status.stringValue = @"Unable to render this document.";
        return;
    }
    _partBounds = bounds;
    [self layoutPage];
    NSClipView *clip = _scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(0, NSHeight(clip.documentRect) - NSHeight(clip.bounds))];
    [_scrollView reflectScrolledClipView:clip];
}

- (void)viewDidLayout {
    [super viewDidLayout];
    [self layoutPage];
}

- (void)layoutPage {
    NSSize viewport = _scrollView.contentSize;
    if (NSIsEmptyRect(_partBounds) || viewport.width <= 2 * pageInset || viewport.height <= 2 * pageInset) return;
    CGFloat fit = std::min((viewport.width - 2 * pageInset) / _partBounds.size.width,
                           (viewport.height - 2 * pageInset) / _partBounds.size.height);
    CGFloat scale = fit * self.zoomFactor;
    NSSize points = NSMakeSize(_partBounds.size.width * scale, _partBounds.size.height * scale);
    NSSize content = NSMakeSize(std::max(viewport.width, points.width + 2 * pageInset),
                                std::max(viewport.height, points.height + 2 * pageInset));
    [_scrollView.documentView setFrameSize:content];
    _imageView.frame = NSMakeRect((content.width - points.width) / 2, (content.height - points.height) / 2,
                                  points.width, points.height);

    CGFloat displayScale = self.view.window ? self.view.window.backingScaleFactor : 1;
    CGFloat density = std::min({displayScale, 2560 / std::max(points.width, points.height),
                               std::sqrt(3000000 / (points.width * points.height))});
    NSSize pixels = NSMakeSize(std::max(CGFloat(1), std::floor(points.width * density)),
                               std::max(CGFloat(1), std::floor(points.height * density)));
    if (NSEqualSizes(_requestedPixels, pixels)) return;
    _requestedPixels = pixels;
    [self renderWithPixels:pixels];
}

- (void)renderWithPixels:(NSSize)pixels {
    if (_pendingRender) dispatch_block_cancel(_pendingRender);
    NSUInteger revision = ++_renderRevision;
    OpenPaneLibreOfficeDocument *document = _document;
    NSUInteger part = _wordPages.count ? 0 : self.currentPart;
    NSRect region = _partBounds;
    __weak OpenPanePreviewController *owner = self;
    _pendingRender = dispatch_block_create(DISPATCH_BLOCK_INHERIT_QOS_CLASS, ^{
        CGImageRef image = [document renderPart:part tile:NSRectToCGRect(region) pixels:NSSizeToCGSize(pixels)];
        dispatch_async(dispatch_get_main_queue(), ^{
            OpenPanePreviewController *controller = owner;
            if (controller && controller->_renderRevision == revision) {
                controller->_imageView.image = image ? [[NSImage alloc] initWithCGImage:image size:NSZeroSize] : nil;
                controller->_status.hidden = image != nullptr;
                controller->_status.stringValue = @"Unable to render this document.";
            }
            if (image) CGImageRelease(image);
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC),
                   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), _pendingRender);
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
    if (_pendingRender) dispatch_block_cancel(_pendingRender);
}

- (void)previous:(id)sender { if (self.currentPart > 0) self.currentPart -= 1; }
- (void)next:(id)sender { self.currentPart += 1; }
- (void)selectPart:(NSPopUpButton *)sender { self.currentPart = sender.indexOfSelectedItem; }
- (void)zoomOut:(id)sender { self.zoomFactor /= 1.25; }
- (void)zoomIn:(id)sender { self.zoomFactor *= 1.25; }
- (void)resetZoom:(id)sender { self.zoomFactor = minimumZoom; }

@end
