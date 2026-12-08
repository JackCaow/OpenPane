#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A read-only preview of a local DOCX, XLSX, PPTX, or PDF.
@interface OpenPanePreviewController : NSViewController

/// Keep the URL readable while the controller opens the document.
- (nullable instancetype)initWithFileURL:(NSURL *)fileURL NS_SWIFT_NAME(init(fileURL:));

@property (nonatomic, readonly) NSUInteger partCount;
/// Zero-based position. Tracks the visible page for Word and PDF.
/// Assign a valid index to navigate.
@property (nonatomic) NSUInteger currentPart;
/// Relative to the fit-to-window size. Supported values are 1 through 4.
@property (nonatomic) CGFloat zoomFactor;
@property (nonatomic) BOOL showsNavigationBar;

- (instancetype)initWithNibName:(nullable NSNibName)nibNameOrNil
                          bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
