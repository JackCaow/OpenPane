#include <LibreOfficeKit/LibreOfficeKit.h>

#include <android/log.h>
#include <dlfcn.h>
#include <jni.h>
#include <stdlib.h>

#include <mutex>
#include <string>

namespace {
constexpr char logTag[] = "OpenPaneFFI";

struct AndroidRuntime {
    JavaVM* vm = nullptr;
    jstring dataDirectory = nullptr;
    jstring cacheDirectory = nullptr;
    jstring apk = nullptr;
    jobject assets = nullptr;
};

AndroidRuntime runtime;
std::mutex runtimeMutex;
std::once_flag initialization;
LibreOfficeKit* engine = nullptr;

LibreOfficeKit* initializeEngine(JNIEnv* env) {
    using Initialize = jboolean (*)(JNIEnv*, jstring, jstring, jstring, jobject);
    using Hook = LibreOfficeKit* (*)(const char*, const char*);

    auto* library = dlopen("liblo-native-code.so", RTLD_NOW | RTLD_NOLOAD);
    if (!library) {
        __android_log_print(ANDROID_LOG_ERROR, logTag, "Cannot locate LibreOfficeKit: %s", dlerror());
        return nullptr;
    }
    const auto initialize = reinterpret_cast<Initialize>(dlsym(library, "libreofficekit_initialize"));
    const auto hook = reinterpret_cast<Hook>(dlsym(library, "libreofficekit_hook_2"));
    if (!initialize || !hook) {
        __android_log_print(ANDROID_LOG_ERROR, logTag, "Required LibreOfficeKit symbols are unavailable");
        dlclose(library);
        return nullptr;
    }

    const char* dataPath = env->GetStringUTFChars(runtime.dataDirectory, nullptr);
    if (!dataPath) {
        env->ExceptionClear();
        dlclose(library);
        return nullptr;
    }
    const std::string program = std::string(dataPath) + "/program";
    env->ReleaseStringUTFChars(runtime.dataDirectory, dataPath);

    setenv("PDFIMPORT_RESOLUTION_DPI", "160", 1);
    setenv("LOK_HOST_ALLOWLIST", "a^", 1);
    setenv("LOK_ALLOWED_EXTREF_PATHS", "", 1);
    auto* result = initialize(env, runtime.dataDirectory, runtime.cacheDirectory, runtime.apk, runtime.assets)
        ? hook(program.c_str(), nullptr)
        : nullptr;
    dlclose(library);
    if (!result) __android_log_print(ANDROID_LOG_ERROR, logTag, "LibreOfficeKit initialization failed");
    return result;
}
}  // namespace

extern "C" JNIEXPORT jboolean JNICALL
Java_org_openpane_ffi_openpane_1flutter_1demo_OpenPaneRuntime_configureNative(
    JNIEnv* env, jobject, jstring dataDirectory, jstring cacheDirectory, jstring apk, jobject assets) {
    std::lock_guard<std::mutex> lock(runtimeMutex);
    if (runtime.vm) return JNI_TRUE;
    AndroidRuntime config;
    if (env->GetJavaVM(&config.vm) != JNI_OK) return JNI_FALSE;

    config.dataDirectory = static_cast<jstring>(env->NewGlobalRef(dataDirectory));
    config.cacheDirectory = static_cast<jstring>(env->NewGlobalRef(cacheDirectory));
    config.apk = static_cast<jstring>(env->NewGlobalRef(apk));
    config.assets = env->NewGlobalRef(assets);
    if (!config.dataDirectory || !config.cacheDirectory || !config.apk || !config.assets) {
        env->DeleteGlobalRef(config.dataDirectory);
        env->DeleteGlobalRef(config.cacheDirectory);
        env->DeleteGlobalRef(config.apk);
        env->DeleteGlobalRef(config.assets);
        return JNI_FALSE;
    }
    runtime = config;
    return JNI_TRUE;
}

extern "C" LibreOfficeKit* op_platform_engine() {
    std::lock_guard<std::mutex> lock(runtimeMutex);
    if (!runtime.vm) return nullptr;
    std::call_once(initialization, [] {
        JNIEnv* env = nullptr;
        const auto status = runtime.vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6);
        const bool attached = status == JNI_EDETACHED && runtime.vm->AttachCurrentThread(&env, nullptr) == JNI_OK;
        if (status != JNI_OK && !attached) {
            __android_log_print(ANDROID_LOG_ERROR, logTag, "Could not attach to Android JVM");
            return;
        }
        engine = initializeEngine(env);
        if (attached) runtime.vm->DetachCurrentThread();
    });
    return engine;
}
