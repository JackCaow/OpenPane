#import <Foundation/Foundation.h>
#include <TargetConditionals.h>

#if TARGET_OS_SIMULATOR

#include <LibreOfficeKit/LibreOfficeKit.h>

extern "C" LibreOfficeKit *op_platform_engine() {
    return nullptr;
}

#else

#define IOS 1
#define LOK_USE_UNSTABLE_API 1
#define DISABLE_DYNLOADING 1
#include <LibreOfficeKit/LibreOfficeKitInit.h>
extern "C" {
#include <native-code.h>
}
#include <cstdlib>

namespace {

LibreOfficeKit *startEngine() {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        NSFileManager *files = NSFileManager.defaultManager;
        for (NSString *name in @[@"ICU.dat", @"rc", @"fundamentalrc", @"offapi.rdb", @"services.rdb"]) {
            if (![files isReadableFileAtPath:[bundle.bundlePath stringByAppendingPathComponent:name]]) {
                return nullptr;
            }
        }
        NSURL *cache = [files URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *profile = [cache URLByAppendingPathComponent:@"OpenPaneLibreOfficeKit" isDirectory:YES];
        if (!profile || ![files createDirectoryAtURL:profile withIntermediateDirectories:YES
                                          attributes:nil error:nil]) {
            return nullptr;
        }
        // The iOS bootstrap resolves its registries, fonts, and ICU data in the app bundle.
        // Passing a profile path to lok_init_2 would also override BRAND_BASE_DIR.
        if (setenv("UserInstallation", profile.absoluteString.UTF8String, 1) != 0 ||
            setenv("PDFIMPORT_RESOLUTION_DPI", "160", 1) != 0 ||
            setenv("LOK_HOST_ALLOWLIST", "a^", 1) != 0 ||
            setenv("LOK_ALLOWED_EXTREF_PATHS", "", 1) != 0) {
            return nullptr;
        }
        return lok_init_2(nullptr, nullptr);
    }
}

}  // namespace

extern "C" LibreOfficeKit *op_platform_engine() {
    static LibreOfficeKit *const engine = startEngine();
    return engine;
}

#endif
