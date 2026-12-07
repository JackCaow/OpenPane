#import <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
#else
#import <UIKit/UIKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

#define OPENPANE_LIBRE_OFFICE_TILE_SIDE_LIMIT 2560

#if TARGET_OS_OSX && defined(NS_SWIFT_SENDABLE)
NS_SWIFT_SENDABLE
#endif
@interface OpenPaneLibreOfficeDocument : NSObject

@property (nonatomic, readonly, copy) NSArray<NSString *> *partNames;
@property (nonatomic, readonly, copy) NSArray<NSValue *> *wordPages;

+ (BOOL)runtimeAvailable NS_SWIFT_NAME(runtimeAvailable());
#if TARGET_OS_OSX
/// Stops the in-process renderer and invalidates any open preview documents.
+ (void)shutdownRuntime NS_SWIFT_NAME(shutdownRuntime());
#endif
+ (nullable instancetype)openFile:(NSURL *)file
                        extension:(NSString *)extension NS_SWIFT_NAME(open(file:extension:));
- (CGSize)sizeForPart:(NSInteger)part NS_SWIFT_NAME(size(forPart:));
- (nullable NSData *)headerDataForPart:(NSInteger)part
                                 tile:(CGRect)tile
                               pixels:(CGSize)pixels NS_SWIFT_NAME(headerData(forPart:tile:pixels:));
#if TARGET_OS_OSX
- (nullable CGImageRef)renderPart:(NSInteger)part
                            tile:(CGRect)tile
                          pixels:(CGSize)pixels CF_RETURNS_RETAINED NS_SWIFT_NAME(render(part:tile:pixels:));
#else
- (nullable UIImage *)renderPart:(NSInteger)part
                            tile:(CGRect)tile
                          pixels:(CGSize)pixels NS_SWIFT_NAME(render(part:tile:pixels:));
#endif

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
