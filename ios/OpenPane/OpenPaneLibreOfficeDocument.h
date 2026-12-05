#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#define OPENPANE_LIBRE_OFFICE_TILE_SIDE_LIMIT 2560

@interface OpenPaneLibreOfficeDocument : NSObject

@property (nonatomic, readonly, copy) NSArray<NSString *> *partNames;
@property (nonatomic, readonly, copy) NSArray<NSValue *> *wordPages;

+ (BOOL)runtimeAvailable NS_SWIFT_NAME(runtimeAvailable());
+ (nullable instancetype)openFile:(NSURL *)file
                        extension:(NSString *)extension NS_SWIFT_NAME(open(file:extension:));
- (CGSize)sizeForPart:(NSInteger)part NS_SWIFT_NAME(size(forPart:));
- (nullable NSData *)headerDataForPart:(NSInteger)part
                                 tile:(CGRect)tile
                               pixels:(CGSize)pixels NS_SWIFT_NAME(headerData(forPart:tile:pixels:));
- (nullable UIImage *)renderPart:(NSInteger)part
                            tile:(CGRect)tile
                          pixels:(CGSize)pixels NS_SWIFT_NAME(render(part:tile:pixels:));

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
