#import <Foundation/Foundation.h>

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>

#include <LibreOfficeKit/LibreOfficeKit.h>

namespace {
std::atomic<bool> stopped{false};
LibreOfficeKit* engine = nullptr;

NSURL* runtimeContents() {
    return [NSBundle.mainBundle.privateFrameworksURL
        URLByAppendingPathComponent:@"OpenPaneLibreOffice.app/Contents" isDirectory:YES];
}

NSURL* runtimeLibrary() {
    return [runtimeContents() URLByAppendingPathComponent:@"Frameworks/libmergedlo.dylib"];
}

LibreOfficeKit* loadEngine() {
    @autoreleasepool {
        NSURL* contents = runtimeContents();
        NSURL* library = runtimeLibrary();
        if (!library) return nullptr;
        NSURL* program = [contents URLByAppendingPathComponent:@"MacOS" isDirectory:YES];
        void* handle = dlopen(library.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            NSLog(@"OpenPane could not load LibreOfficeKit: %s", dlerror());
            return nullptr;
        }

        using Hook = LibreOfficeKit* (*)(const char*, const char*);
        auto hook = reinterpret_cast<Hook>(dlsym(handle, "libreofficekit_hook_2"));
        if (!hook) return nullptr;

        // A separate profile keeps concurrent hosts and the desktop editor independent.
        NSString* profileTemplate = [NSTemporaryDirectory()
            stringByAppendingPathComponent:@"org.openpane.libreoffice.XXXXXX"];
        char* profile = strdup(profileTemplate.fileSystemRepresentation);
        if (!profile) return nullptr;
        LibreOfficeKit* engine = nullptr;
        if (mkdtemp(profile)) {
            NSString* path = [[NSFileManager defaultManager]
                stringWithFileSystemRepresentation:profile length:std::strlen(profile)];
            NSURL* url = [NSURL fileURLWithPath:path isDirectory:YES];
            engine = hook(program.fileSystemRepresentation, url.absoluteString.UTF8String);
            if (!engine) [[NSFileManager defaultManager] removeItemAtURL:url error:nil];
        }
        std::free(profile);
        return engine;
    }
}
}  // namespace

extern "C" LibreOfficeKit* op_platform_engine() {
    if (stopped.load()) return nullptr;
    static const bool initialized = (engine = loadEngine()) != nullptr;
    return initialized ? engine : nullptr;
}

extern "C" bool op_macos_runtime_available() {
    if (stopped.load()) return false;
    NSURL* library = runtimeLibrary();
    return library && [NSFileManager.defaultManager isReadableFileAtPath:library.path];
}

// The caller holds the engine lock and has closed all documents.
extern "C" void op_macos_shutdown_engine() {
    if (stopped.exchange(true) || !engine) return;
    engine->pClass->destroy(engine);
    engine = nullptr;
}
