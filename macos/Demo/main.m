#import <AppKit/AppKit.h>
#import <OpenPaneMacOS/OpenPaneMacOS.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface OpenPaneDemoDelegate : NSObject <NSApplicationDelegate>
@end

@implementation OpenPaneDemoDelegate {
    NSWindow *_window;
    NSView *_previewContainer;
    OpenPanePreviewController *_preview;
    NSURL *_file;
    NSButton *_comparePDF;
    NSWindow *_pdfWindow;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 680)
                                         styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                   NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                           backing:NSBackingStoreBuffered defer:NO];
    _window.title = @"OpenPane";
    _window.contentMinSize = NSMakeSize(560, 420);
    [_window center];

    NSMenu *mainMenu = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:appItem];
    appItem.submenu = [[NSMenu alloc] initWithTitle:@"OpenPane"];
    [appItem.submenu addItemWithTitle:@"Quit OpenPane" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenuItem *editItem = [mainMenu addItemWithTitle:@"Edit" action:nil keyEquivalent:@""];
    editItem.submenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editItem.submenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    NSApp.mainMenu = mainMenu;

    NSPopUpButton *samples = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [samples addItemsWithTitles:@[
        @"Sample Files",
        @"Insolvency-Annual-Report.docx",
        @"Microsoft-Sales-Dashboard.xlsx",
        @"NASA-IXPE-Mission.pptx",
        @"Insolvency-Annual-Report.pdf",
    ]];
    samples.target = self;
    samples.action = @selector(openSample:);
    NSButton *open = [NSButton buttonWithTitle:@"Open File…" target:self action:@selector(openFile:)];
    open.keyEquivalent = @"o";
    open.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    _comparePDF = [NSButton buttonWithTitle:@"Compare in PDFKit" target:self action:@selector(comparePDF:)];
    _comparePDF.enabled = NO;
    NSStackView *toolbar = [NSStackView stackViewWithViews:@[samples, open, _comparePDF]];
    toolbar.edgeInsets = NSEdgeInsetsMake(8, 12, 8, 12);

    _previewContainer = [[NSView alloc] init];
    NSTextField *help = [NSTextField labelWithString:@"Choose a sample or open a local document."];
    help.textColor = NSColor.secondaryLabelColor;
    help.translatesAutoresizingMaskIntoConstraints = NO;
    [_previewContainer addSubview:help];
    [NSLayoutConstraint activateConstraints:@[
        [help.centerXAnchor constraintEqualToAnchor:_previewContainer.centerXAnchor],
        [help.centerYAnchor constraintEqualToAnchor:_previewContainer.centerYAnchor],
    ]];

    NSStackView *layout = [NSStackView stackViewWithViews:@[toolbar, _previewContainer]];
    layout.orientation = NSUserInterfaceLayoutOrientationVertical;
    layout.alignment = NSLayoutAttributeLeading;
    layout.spacing = 0;
    layout.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *content = _window.contentView;
    [content addSubview:layout];
    [NSLayoutConstraint activateConstraints:@[
        [layout.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [layout.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [layout.topAnchor constraintEqualToAnchor:content.topAnchor],
        [layout.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [_previewContainer.widthAnchor constraintEqualToAnchor:layout.widthAnchor],
    ]];
    [_window makeKeyAndOrderFront:nil];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (void)openSample:(NSPopUpButton *)samples {
    NSURL *file = [NSBundle.mainBundle URLForResource:samples.selectedItem.title withExtension:nil];
    if (file) [self showFile:file];
}

- (void)openFile:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[
        [UTType typeWithFilenameExtension:@"docx"],
        [UTType typeWithFilenameExtension:@"xlsx"],
        [UTType typeWithFilenameExtension:@"pptx"],
        UTTypePDF,
    ];
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK) [self showFile:panel.URL];
    }];
}

- (void)showFile:(NSURL *)file {
    OpenPanePreviewController *preview = [[OpenPanePreviewController alloc] initWithFileURL:file];
    if (!preview) return;
    NSView *view = preview.view;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    _previewContainer.subviews = @[view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:_previewContainer.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:_previewContainer.trailingAnchor],
        [view.topAnchor constraintEqualToAnchor:_previewContainer.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:_previewContainer.bottomAnchor],
    ]];
    _preview = preview;
    _file = file;
    _comparePDF.enabled = [file.pathExtension.lowercaseString isEqualToString:@"pdf"];
    _window.subtitle = file.lastPathComponent;
}

- (void)comparePDF:(id)sender {
    if (!_comparePDF.enabled || !_file) return;
    OpenPanePreviewController *preview = [[OpenPanePreviewController alloc] initWithFileURL:_file
                                                                                 pdfBackend:OpenPanePDFBackendPDFKit];
    if (!preview) return;
    preview.currentPart = _preview.currentPart;

    if (!_pdfWindow) {
        _pdfWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 680)
                                                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                          NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                  backing:NSBackingStoreBuffered defer:NO];
        _pdfWindow.releasedWhenClosed = NO;
        _pdfWindow.title = @"OpenPane · PDFKit Comparison";
        _pdfWindow.contentMinSize = NSMakeSize(560, 420);
        [_pdfWindow center];
    }
    _pdfWindow.contentViewController = preview;
    _pdfWindow.subtitle = _file.lastPathComponent;
    [_pdfWindow makeKeyAndOrderFront:nil];
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        __attribute__((objc_precise_lifetime)) OpenPaneDemoDelegate *delegate = [[OpenPaneDemoDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
