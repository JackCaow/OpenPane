#import "OpenPaneRuntime.h"
#include <TargetConditionals.h>

#if TARGET_OS_SIMULATOR

#include <LibreOfficeKit/LibreOfficeKit.h>

extern "C" bool op_ios_runtime_available(void) { return false; }
extern "C" LibreOfficeKit *op_platform_engine() { return nullptr; }

#else

#define IOS 1
#define LOK_USE_UNSTABLE_API 1
#define DISABLE_DYNLOADING 1
#include <LibreOfficeKit/LibreOfficeKitInit.h>
extern "C" {
#include <native-code.h>
}
#include <cstdlib>

@interface OpenPaneRuntimeBundle : NSObject
@end

@implementation OpenPaneRuntimeBundle
@end

namespace {

NSBundle *runtimeBundle() {
    return [NSBundle bundleForClass:OpenPaneRuntimeBundle.class];
}

LibreOfficeKit *startEngine() {
    @autoreleasepool {
        if (!op_ios_runtime_available()) return nullptr;
        NSBundle *bundle = runtimeBundle();
        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *cache = [files URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *profile = [cache URLByAppendingPathComponent:@"OpenPaneLibreOfficeKit" isDirectory:YES];
        if (!profile || ![files createDirectoryAtURL:profile withIntermediateDirectories:YES
                                          attributes:nil error:nil]) {
            return nullptr;
        }
        if (setenv("OPENPANE_RUNTIME_DIR", bundle.bundlePath.fileSystemRepresentation, 1) != 0 ||
            setenv("UserInstallation", profile.absoluteString.UTF8String, 1) != 0 ||
            setenv("PDFIMPORT_RESOLUTION_DPI", "160", 1) != 0 ||
            setenv("LOK_HOST_ALLOWLIST", "a^", 1) != 0 ||
            setenv("LOK_ALLOWED_EXTREF_PATHS", "", 1) != 0) {
            return nullptr;
        }
        return lok_init_2(bundle.bundlePath.fileSystemRepresentation, nullptr);
    }
}

}  // namespace

extern "C" bool op_ios_runtime_available(void) {
    NSString *root = runtimeBundle().bundlePath;
    for (NSString *name in @[@"ICU.dat", @"rc", @"fundamentalrc", @"offapi.rdb", @"services.rdb"]) {
        if (![NSFileManager.defaultManager isReadableFileAtPath:[root stringByAppendingPathComponent:name]]) {
            return false;
        }
    }
    return true;
}

extern "C" __attribute__((visibility("default"))) LibreOfficeKit *op_platform_engine() {
    static LibreOfficeKit *const engine = startEngine();
    return engine;
}

#endif
