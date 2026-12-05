#include "openpane_ffi.h"

#include <algorithm>
#include <cstddef>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>

#include <sys/stat.h>

#define LOK_USE_UNSTABLE_API
#include <LibreOfficeKit/LibreOfficeKit.h>
#include <LibreOfficeKit/LibreOfficeKitEnums.h>

extern "C" LibreOfficeKit* op_platform_engine();

#define OP_EXPORT __attribute__((visibility("default"), used))

struct OpenPaneDocument {
    LibreOfficeKitDocument* document;
    int view;
    int parts;
    int type;
};

namespace {
constexpr long kFileLimit = 25 * 1024 * 1024;
constexpr int kPixelLimit = 3'000'000;
constexpr int kSideLimit = 2560;
std::mutex engineMutex;

int expectedType(const char* path) {
    if (!path) return LOK_DOCTYPE_OTHER;
    const std::string_view name(path);
    const auto dot = name.rfind('.');
    if (dot == std::string_view::npos) return LOK_DOCTYPE_OTHER;
    const auto suffix = name.substr(dot);
    if (suffix == ".pdf") return LOK_DOCTYPE_DRAWING;
    if (suffix == ".docx") return LOK_DOCTYPE_TEXT;
    if (suffix == ".xlsx") return LOK_DOCTYPE_SPREADSHEET;
    if (suffix == ".pptx") return LOK_DOCTYPE_PRESENTATION;
    return LOK_DOCTYPE_OTHER;
}

bool isLocalDocument(const char* path, int type) {
    if (!path || path[0] != '/') return false;
    struct stat info {};
    if (lstat(path, &info) != 0 || !S_ISREG(info.st_mode) ||
        info.st_size < 5 || info.st_size > kFileLimit) return false;
    auto file = std::unique_ptr<FILE, decltype(&fclose)>(fopen(path, "rb"), &fclose);
    if (!file) return false;
    char header[1025] = {};
    fread(header, 1, sizeof(header) - 1, file.get());
    if (type == LOK_DOCTYPE_DRAWING) return std::strstr(header, "%PDF-") != nullptr;
    return std::memcmp(header, "PK\x03\x04", 4) == 0;
}

std::string fileUrl(const char* path) {
    constexpr char hex[] = "0123456789ABCDEF";
    std::string url = "file://";
    for (; *path; ++path) {
        auto c = static_cast<unsigned char>(*path);
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') || c == '/' || c == '-' ||
            c == '_' || c == '.' || c == '~') {
            url += static_cast<char>(c);
        } else {
            url += '%';
            url += hex[c >> 4];
            url += hex[c & 15];
        }
    }
    return url;
}

struct DestroyDocument {
    void operator()(LibreOfficeKitDocument* document) const {
        document->pClass->destroy(document);
    }
};

bool selectPart(OpenPaneDocument* preview, int part) {
    if (!preview || part < 0 || part >= preview->parts) return false;
    auto* document = preview->document;
    document->pClass->setView(document, preview->view);
    if (preview->type != LOK_DOCTYPE_TEXT && document->pClass->getPart(document) != part) {
        document->pClass->setPart(document, part);
    }
    return true;
}
}  // namespace

extern "C" OP_EXPORT void op_lock_engine() { engineMutex.lock(); }
extern "C" OP_EXPORT void op_unlock_engine() { engineMutex.unlock(); }

extern "C" OP_EXPORT OpenPaneDocument* op_open_document(const char* absolute_path) {
    const int type = expectedType(absolute_path);
    if (type == LOK_DOCTYPE_OTHER || !isLocalDocument(absolute_path, type)) return nullptr;
    try {
        const auto url = fileUrl(absolute_path);
        std::lock_guard<std::mutex> lock(engineMutex);
        auto* engine = op_platform_engine();
        if (!engine || !LIBREOFFICEKIT_HAS(engine, documentLoadWithOptions)) return nullptr;
        std::unique_ptr<LibreOfficeKitDocument, DestroyDocument> document(
            engine->pClass->documentLoadWithOptions(
                engine, url.c_str(), "EnableMacrosExecution=false,Batch=true"));
        if (!document || document->pClass->getDocumentType(document.get()) != type ||
            !LIBREOFFICEKIT_DOCUMENT_HAS(document.get(), setViewReadOnly)) return nullptr;

        document->pClass->initializeForRendering(document.get(), nullptr);
        const int view = document->pClass->getView(document.get());
        const int parts = type == LOK_DOCTYPE_TEXT ? 1 : document->pClass->getParts(document.get());
        if (view < 0 || parts < 1 || parts > 10'000) return nullptr;
        document->pClass->setViewReadOnly(document.get(), view, true);
        auto* preview = new OpenPaneDocument{document.get(), view, parts, type};
        document.release();
        return preview;
    } catch (...) {
        return nullptr;
    }
}

extern "C" OP_EXPORT int32_t op_document_part_count(const OpenPaneDocument* preview) {
    return preview ? preview->parts : 0;
}

extern "C" OP_EXPORT int32_t op_document_part_size(OpenPaneDocument* preview, int32_t part,
                                                   int32_t* width_and_height) {
    std::lock_guard<std::mutex> lock(engineMutex);
    if (!width_and_height || !selectPart(preview, part)) return 0;
    long width = 0;
    long height = 0;
    auto* document = preview->document;
    document->pClass->getDocumentSize(document, &width, &height);
    if (width <= 0 || width > INT32_MAX || height <= 0 || height > INT32_MAX) return 0;
    width_and_height[0] = static_cast<int32_t>(width);
    width_and_height[1] = static_cast<int32_t>(height);
    return 1;
}

extern "C" OP_EXPORT int32_t op_render_tile(
    OpenPaneDocument* preview, int32_t part, int32_t left, int32_t top, int32_t width, int32_t height,
    int32_t pixel_width, int32_t pixel_height, uint8_t* rgba, int32_t capacity) {
    const int64_t pixel_count = static_cast<int64_t>(pixel_width) * pixel_height;
    if (!rgba || left < 0 || top < 0 || width <= 0 || height <= 0 ||
        left > INT32_MAX - width || top > INT32_MAX - height ||
        pixel_width < 1 || pixel_width > kSideLimit || pixel_height < 1 || pixel_height > kSideLimit ||
        pixel_count > kPixelLimit || capacity < pixel_count * 4) return 0;

    std::lock_guard<std::mutex> lock(engineMutex);
    if (!selectPart(preview, part)) return 0;
    auto* document = preview->document;
    const auto mode = document->pClass->getTileMode(document);
    if (mode != LOK_TILEMODE_RGBA && mode != LOK_TILEMODE_BGRA) return 0;
    document->pClass->paintTile(document, rgba, pixel_width, pixel_height, left, top, width, height);
    if (mode == LOK_TILEMODE_BGRA) {
        for (int64_t offset = 0; offset < pixel_count * 4; offset += 4) {
            std::swap(rgba[offset], rgba[offset + 2]);
        }
    }
    return 1;
}

extern "C" OP_EXPORT char* op_word_page_rectangles(OpenPaneDocument* preview) {
    std::lock_guard<std::mutex> lock(engineMutex);
    if (!preview || preview->type != LOK_DOCTYPE_TEXT || !selectPart(preview, 0)) return nullptr;
    auto* doc = preview->document;
    return LIBREOFFICEKIT_DOCUMENT_HAS(doc, getPartPageRectangles)
        ? doc->pClass->getPartPageRectangles(doc) : nullptr;
}

extern "C" OP_EXPORT char* op_workbook_part_info(OpenPaneDocument* preview, int32_t part) {
    std::lock_guard<std::mutex> lock(engineMutex);
    if (!preview || preview->type != LOK_DOCTYPE_SPREADSHEET || part < 0 ||
        part >= preview->parts) return nullptr;
    auto* doc = preview->document;
    doc->pClass->setView(doc, preview->view);
    return LIBREOFFICEKIT_DOCUMENT_HAS(doc, getPartInfo)
        ? doc->pClass->getPartInfo(doc, part) : nullptr;
}

extern "C" OP_EXPORT char* op_sheet_headers(
    OpenPaneDocument* preview, int32_t part, int32_t left, int32_t top, int32_t width,
    int32_t height, int32_t pixel_width, int32_t pixel_height) {
    if (left < 0 || top < 0 || width < 1 || height < 1 || left > INT32_MAX - width ||
        top > INT32_MAX - height || pixel_width < 1 || pixel_width > kSideLimit ||
        pixel_height < 1 || pixel_height > kSideLimit) return nullptr;
    std::lock_guard<std::mutex> lock(engineMutex);
    if (!preview || preview->type != LOK_DOCTYPE_SPREADSHEET || !selectPart(preview, part)) return nullptr;
    auto* doc = preview->document;
    if (!LIBREOFFICEKIT_DOCUMENT_HAS(doc, setClientZoom) ||
        !LIBREOFFICEKIT_DOCUMENT_HAS(doc, getCommandValues)) return nullptr;
    char command[128];
    std::snprintf(command, sizeof(command), ".uno:ViewRowColumnHeaders?x=%d&y=%d&width=%d&height=%d",
                  left, top, width, height);
    doc->pClass->setClientZoom(doc, pixel_width, pixel_height, width, height);
    auto* headers = doc->pClass->getCommandValues(doc, command);
    doc->pClass->setClientZoom(doc, 1, 1, 15, 15);
    return headers;
}

extern "C" OP_EXPORT void op_free_text(char* text) {
    std::free(text);
}

extern "C" OP_EXPORT void op_close_document(OpenPaneDocument* preview) {
    if (!preview) return;
    std::lock_guard<std::mutex> lock(engineMutex);
    DestroyDocument{}(preview->document);
    delete preview;
}

extern "C" OP_EXPORT OpenPanePdf* op_open_pdf(const char* absolute_path) {
    return expectedType(absolute_path) == LOK_DOCTYPE_DRAWING
        ? op_open_document(absolute_path) : nullptr;
}

extern "C" OP_EXPORT int32_t op_page_count(const OpenPanePdf* pdf) {
    return op_document_part_count(pdf);
}

extern "C" OP_EXPORT int32_t op_page_size(OpenPanePdf* pdf, int32_t page, int32_t* size) {
    return op_document_part_size(pdf, page, size);
}

extern "C" OP_EXPORT int32_t op_render_pdf(
    OpenPanePdf* pdf, int32_t page, int32_t left, int32_t top, int32_t width, int32_t height,
    int32_t pixel_width, int32_t pixel_height, uint8_t* rgba, int32_t capacity) {
    return op_render_tile(pdf, page, left, top, width, height, pixel_width, pixel_height, rgba, capacity);
}

extern "C" OP_EXPORT void op_close_pdf(OpenPanePdf* pdf) {
    op_close_document(pdf);
}
