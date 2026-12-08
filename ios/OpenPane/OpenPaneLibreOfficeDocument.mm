#import "OpenPaneLibreOfficeDocument.h"

#if defined(OPENPANE_LIBREOFFICE_ENABLED) && OPENPANE_LIBREOFFICE_ENABLED

#define LOK_USE_UNSTABLE_API
#include <LibreOfficeKit/LibreOfficeKit.h>
#include <LibreOfficeKit/LibreOfficeKitEnums.h>

extern "C" LibreOfficeKit *op_platform_engine();
#if TARGET_OS_OSX
extern "C" bool op_macos_runtime_available(void);
extern "C" void op_macos_shutdown_engine(void);
#else
extern "C" bool op_ios_runtime_available(void);
#endif
extern "C" void op_lock_engine(void);
extern "C" void op_unlock_engine(void);

#include <algorithm>
#include <cerrno>
#include <climits>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <unordered_set>
#include <vector>
#include <zlib.h>

namespace {

constexpr NSUInteger sourceLimit = 25 * 1024 * 1024;
constexpr NSUInteger expandedLimit = 256 * 1024 * 1024;
constexpr NSUInteger metadataEntryLimit = 2 * 1024 * 1024;
constexpr NSUInteger metadataTotalLimit = 16 * 1024 * 1024;
constexpr NSUInteger partLimit = 10000;

enum class OfficeFormat { word, workbook, slides, pdf };
enum class MetadataKind { contentTypes, relationships, spreadsheetLinks };

const void *officeQueueKey = &officeQueueKey;

#if TARGET_OS_OSX
// Accessed only on the office queue under the engine lock.
std::unordered_set<LibreOfficeKitDocument *> openMacDocuments;

void registerMacShutdown() {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillTerminateNotification
                                                        object:nil queue:nil
                                                   usingBlock:^(NSNotification *) {
            [OpenPaneLibreOfficeDocument shutdownRuntime];
        }];
    });
}
#endif

dispatch_queue_t officeQueue() {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("org.openpane.libreoffice", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(queue, officeQueueKey, const_cast<void *>(officeQueueKey), nullptr);
    });
    return queue;
}

struct EngineAccess {
    EngineAccess() { op_lock_engine(); }
    ~EngineAccess() { op_unlock_engine(); }
};

void onOfficeQueue(dispatch_block_t work) {
    dispatch_block_t lockedWork = ^{
        EngineAccess access;
        work();
    };
    if (dispatch_get_specific(officeQueueKey)) {
        lockedWork();
    } else {
        dispatch_sync(officeQueue(), lockedWork);
    }
}

NSData *boundedFile(NSURL *file) {
    if (!file.isFileURL) return nil;
    int descriptor = open(file.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (descriptor < 0) return nil;
    struct stat status;
    if (fstat(descriptor, &status) != 0 || !S_ISREG(status.st_mode) ||
        status.st_size <= 0 || static_cast<uint64_t>(status.st_size) > sourceLimit) {
        close(descriptor);
        return nil;
    }
    NSMutableData *snapshot = [NSMutableData dataWithLength:static_cast<NSUInteger>(status.st_size)];
    uint8_t *destination = static_cast<uint8_t *>(snapshot.mutableBytes);
    NSUInteger offset = 0;
    while (offset < snapshot.length) {
        ssize_t count = read(descriptor, destination + offset, snapshot.length - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) break;
        offset += count;
    }
    close(descriptor);
    return offset == snapshot.length ? snapshot : nil;
}

uint16_t little16(const uint8_t *bytes) {
    return static_cast<uint16_t>(bytes[0] | (bytes[1] << 8));
}

uint32_t little32(const uint8_t *bytes) {
    return little16(bytes) | (static_cast<uint32_t>(little16(bytes + 2)) << 16);
}

bool supportedExtras(const uint8_t *bytes, NSUInteger length) {
    while (length != 0) {
        if (length < 4) return false;
        const uint16_t kind = little16(bytes);
        const NSUInteger size = little16(bytes + 2);
        // ZIP64 and Unicode Path can give a second interpretation to the inspected headers.
        if (kind == 0x0001 || kind == 0x7075 || size > length - 4) return false;
        bytes += 4 + size;
        length -= 4 + size;
    }
    return true;
}

bool safePackagePath(NSString *path) {
    if (path.length == 0 || [path containsString:@"\\"] || [path containsString:@":"]) return false;
    NSArray<NSString *> *components = [path componentsSeparatedByString:@"/"];
    for (NSUInteger index = 0; index < components.count; ++index) {
        NSString *component = components[index];
        if (index > 0 && index == components.count - 1 && component.length == 0) continue;
        if (component.length == 0 || [component isEqualToString:@"."] ||
            [component isEqualToString:@".."]) {
            return false;
        }
    }
    return true;
}

NSData *readMetadata(const uint8_t *compressed, uint16_t method,
                     uint32_t compressedSize, uint32_t length, uint32_t checksum) {
    if (length == 0 || length > metadataEntryLimit) return nil;
    NSMutableData *plain = [NSMutableData dataWithLength:length];
    if (method == 0) {
        if (compressedSize != length) return nil;
        memcpy(plain.mutableBytes, compressed, length);
    } else {
        z_stream stream{};
        stream.next_in = const_cast<Bytef *>(compressed);
        stream.avail_in = compressedSize;
        stream.next_out = static_cast<Bytef *>(plain.mutableBytes);
        stream.avail_out = length;
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return nil;
        const bool valid = inflate(&stream, Z_FINISH) == Z_STREAM_END &&
            stream.total_out == length && stream.total_in == compressedSize;
        inflateEnd(&stream);
        if (!valid) return nil;
    }
    return crc32(0, static_cast<const Bytef *>(plain.bytes), length) == checksum ? plain : nil;
}

} // namespace

@interface DimOfficeMetadata : NSObject <NSXMLParserDelegate>
@property (nonatomic) MetadataKind kind;
@property (nonatomic) BOOL chartRelationships;
@property (nonatomic) BOOL accepted;
@end

@implementation DimOfficeMetadata

- (void)reject:(NSXMLParser *)parser {
    self.accepted = NO;
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser foundInternalEntityDeclarationWithName:(NSString *)name
          value:(NSString *)value {
    [self reject:parser];
}

- (void)parser:(NSXMLParser *)parser foundExternalEntityDeclarationWithName:(NSString *)name
       publicID:(NSString *)publicID systemID:(NSString *)systemID {
    [self reject:parser];
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name
    namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qualifiedName
      attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *tag = name.lowercaseString;
    switch (self.kind) {
        case MetadataKind::contentTypes: {
            NSString *type = attributes[@"ContentType"].lowercaseString;
            if ([type containsString:@"macroenabled"] || [type containsString:@"vbaproject"] ||
                [type containsString:@"activex"] || [type containsString:@"oleobject"]) {
                [self reject:parser];
            }
            break;
        }
        case MetadataKind::relationships:
            if ([tag isEqualToString:@"relationship"]) {
                NSString *type = [attributes[@"Type"].lowercaseString componentsSeparatedByString:@"/"].lastObject;
                BOOL external = [attributes[@"TargetMode"].lowercaseString isEqualToString:@"external"];
                if ([type isEqualToString:@"oleobject"] || [type isEqualToString:@"control"] ||
                    [type hasPrefix:@"activexcontrol"] || [type hasPrefix:@"vba"] ||
                    ([type isEqualToString:@"package"] && (!self.chartRelationships || external)) ||
                    (external && ![type isEqualToString:@"hyperlink"])) {
                    [self reject:parser];
                }
            }
            break;
        case MetadataKind::spreadsheetLinks:
            if ([tag isEqualToString:@"ddelink"] || [tag isEqualToString:@"olelink"]) {
                [self reject:parser];
            }
            break;
    }
}

@end

namespace {

bool inspectPackage(NSData *snapshot, OfficeFormat format) {
    const uint8_t *bytes = static_cast<const uint8_t *>(snapshot.bytes);
    const NSUInteger length = snapshot.length;
    if (length < 22) return false;

    // Locate the end record without allowing an appended payload or multi-disk archive.
    const NSUInteger earliest = length > 22 + UINT16_MAX ? length - 22 - UINT16_MAX : 0;
    NSUInteger end = length - 22;
    while (little32(bytes + end) != 0x06054b50 || little16(bytes + end + 20) != length - end - 22) {
        if (end == earliest) return false;
        --end;
    }
    const NSUInteger entries = little16(bytes + end + 10);
    const NSUInteger central = little32(bytes + end + 16);
    if (little32(bytes + end + 4) != 0 || little16(bytes + end + 8) != entries ||
        entries == 0 || entries > partLimit || central > end || little32(bytes + end + 12) != end - central) {
        return false;
    }

    NSMutableSet<NSString *> *paths = [NSMutableSet setWithCapacity:entries];
    std::vector<std::pair<NSUInteger, NSUInteger>> ranges;
    ranges.reserve(entries);
    NSUInteger metadataBytes = 0;
    NSUInteger expandedBytes = 0;
    NSUInteger cursor = central;
    for (NSUInteger entry = 0; entry < entries; ++entry) {
        if (end - cursor < 46 || little32(bytes + cursor) != 0x02014b50) return false;
        const uint8_t *header = bytes + cursor;
        const uint16_t flags = little16(header + 8);
        const uint16_t method = little16(header + 10);
        const uint32_t checksum = little32(header + 16);
        const uint32_t compressedSize = little32(header + 20);
        const uint32_t expandedSize = little32(header + 24);
        const uint16_t nameSize = little16(header + 28);
        const uint16_t extraSize = little16(header + 30);
        const NSUInteger entrySize = 46 + nameSize + extraSize + little16(header + 32);
        const NSUInteger local = little32(header + 42);
        if ((flags & 0x2041) != 0 || (method != 0 && method != 8) || little16(header + 34) != 0 ||
            nameSize == 0 || entrySize > end - cursor || local > central || central - local < 30 ||
            expandedSize > expandedLimit - expandedBytes || (method == 0 && compressedSize != expandedSize) ||
            !supportedExtras(header + 46 + nameSize, extraSize)) {
            return false;
        }
        expandedBytes += expandedSize;
        cursor += entrySize;
        const uint8_t *localHeader = bytes + local;
        const uint16_t localExtraSize = little16(localHeader + 28);
        const NSUInteger dataOffset = local + 30 + nameSize + localExtraSize;
        if (little32(localHeader) != 0x04034b50 || little16(localHeader + 6) != flags ||
            little16(localHeader + 8) != method || little16(localHeader + 26) != nameSize ||
            dataOffset > central || compressedSize > central - dataOffset ||
            memcmp(header + 46, localHeader + 30, nameSize) != 0 || memchr(header + 46, 0, nameSize) ||
            !supportedExtras(localHeader + 30 + nameSize, localExtraSize)) {
            return false;
        }
        // Matching local and central sizes prevents the two parser views from disagreeing.
        if ((flags & 8) == 0 && (little32(localHeader + 14) != checksum ||
            little32(localHeader + 18) != compressedSize || little32(localHeader + 22) != expandedSize)) {
            return false;
        }
        ranges.emplace_back(local, dataOffset + compressedSize);
        NSString *path = [[[NSString alloc] initWithBytes:header + 46
                                                  length:nameSize encoding:NSUTF8StringEncoding] lowercaseString];
        if (!path || !safePackagePath(path) || [paths containsObject:path] ||
            [path containsString:@"/activex/"] || [path.lastPathComponent hasPrefix:@"vbaproject"] ||
            [path.lastPathComponent isEqualToString:@"vbadata.xml"]) {
            return false;
        }
        [paths addObject:path];

        MetadataKind kind;
        if ([path isEqualToString:@"[content_types].xml"]) {
            kind = MetadataKind::contentTypes;
        } else if ([path hasSuffix:@".rels"]) {
            kind = MetadataKind::relationships;
        } else if ([path hasPrefix:@"xl/externallinks/"] && [path hasSuffix:@".xml"]) {
            kind = MetadataKind::spreadsheetLinks;
        } else {
            continue;
        }
        if (expandedSize > metadataTotalLimit - metadataBytes) return false;
        metadataBytes += expandedSize;
        NSData *metadata = readMetadata(bytes + dataOffset, method, compressedSize, expandedSize, checksum);
        if (!metadata) return false;
        DimOfficeMetadata *reader = [DimOfficeMetadata new];
        reader.kind = kind;
        reader.chartRelationships = [path containsString:@"/charts/_rels/"];
        reader.accepted = YES;
        NSXMLParser *parser = [[NSXMLParser alloc] initWithData:metadata];
        parser.delegate = reader;
        parser.shouldProcessNamespaces = YES;
        parser.shouldResolveExternalEntities = NO;
        if (![parser parse] || !reader.accepted) return false;
    }
    if (cursor != end || ![paths containsObject:@"[content_types].xml"] || ![paths containsObject:@"_rels/.rels"]) {
        return false;
    }
    std::sort(ranges.begin(), ranges.end());
    for (NSUInteger index = 1; index < ranges.size(); ++index) {
        if (ranges[index - 1].second > ranges[index].first) return false;
    }
    NSString *mainPart = format == OfficeFormat::word ? @"word/document.xml" :
        format == OfficeFormat::workbook ? @"xl/workbook.xml" : @"ppt/presentation.xml";
    return [paths containsObject:mainPart];
}

bool visibleWorkbookParts(LibreOfficeKitDocument *document, int count,
                          NSMutableArray<NSNumber *> *indexes, NSMutableArray<NSString *> *names) {
    if (!LIBREOFFICEKIT_DOCUMENT_HAS(document, getPartInfo)) return false;
    for (int index = 0; index < count; ++index) {
        char *raw = document->pClass->getPartInfo(document, index);
        if (!raw) return false;
        const size_t length = strnlen(raw, metadataEntryLimit);
        NSData *json = [NSData dataWithBytesNoCopy:raw length:length freeWhenDone:YES];
        id metadata = length < metadataEntryLimit ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
        if (![metadata isKindOfClass:NSDictionary.class] || ![metadata[@"visible"] isKindOfClass:NSNumber.class]) {
            return false;
        }
        if (![metadata[@"visible"] boolValue]) continue;
        NSString *name = metadata[@"name"];
        if (![name isKindOfClass:NSString.class] || name.length == 0) return false;
        [indexes addObject:@(index)];
        [names addObject:name];
    }
    return true;
}

NSArray<NSValue *> *wordPageRectangles(LibreOfficeKitDocument *document) {
    char *raw = document->pClass->getPartPageRectangles(document);
    NSString *rectangles = raw ? [NSString stringWithUTF8String:raw] : nil;
    free(raw);
    NSMutableArray<NSValue *> *pages = [NSMutableArray array];
    for (NSString *rectangle in [rectangles componentsSeparatedByString:@";"]) {
        NSArray<NSString *> *fields = [rectangle componentsSeparatedByString:@","];
        if (fields.count != 4 || pages.count >= partLimit) return @[];
        const long long x = fields[0].longLongValue, y = fields[1].longLongValue;
        const long long width = fields[2].longLongValue, height = fields[3].longLongValue;
        if (x < 0 || y < 0 || width <= 0 || height <= 0 || width > INT_MAX || height > INT_MAX ||
            x > INT_MAX - width || y > INT_MAX - height) return @[];
#if TARGET_OS_OSX
        [pages addObject:[NSValue valueWithRect:NSMakeRect(x, y, width, height)]];
#else
        [pages addObject:[NSValue valueWithCGRect:CGRectMake(x, y, width, height)]];
#endif
    }
    return pages;
}

int positivePixels(CGFloat value) {
    return std::isfinite(value) && value >= 1 && value <= OPENPANE_LIBRE_OFFICE_TILE_SIDE_LIMIT
        ? static_cast<int>(std::llround(value)) : 0;
}

bool tileAxis(CGFloat origin, CGFloat length, int &first, int &extent) {
    if (!std::isfinite(origin) || !std::isfinite(length) || origin < 0 || length <= 0 || origin + length > INT_MAX) {
        return false;
    }
    first = static_cast<int>(std::llround(origin));
    extent = std::max(1, static_cast<int>(std::llround(origin + length)) - first);
    return first <= INT_MAX - extent;
}

} // namespace

@interface OpenPaneLibreOfficeDocument ()
@property (nonatomic, readwrite, copy) NSArray<NSString *> *partNames;
@property (nonatomic, readwrite, copy) NSArray<NSValue *> *wordPages;
- (instancetype)initWithDocument:(LibreOfficeKitDocument *)document
                       directory:(NSURL *)directory
                         indexes:(NSArray<NSNumber *> *)indexes
                           names:(NSArray<NSString *> *)names
                        wordPages:(NSArray<NSValue *> *)wordPages;
@end

@implementation OpenPaneLibreOfficeDocument {
    LibreOfficeKitDocument *_document;
    NSURL *_directory;
    NSArray<NSNumber *> *_partIndexes;
    int _view;
}

+ (BOOL)runtimeAvailable {
#if TARGET_OS_OSX
    return op_macos_runtime_available();
#else
    return op_ios_runtime_available();
#endif
}

#if TARGET_OS_OSX
+ (void)shutdownRuntime {
    onOfficeQueue(^{
        for (auto *document : openMacDocuments) {
            document->pClass->destroy(document);
        }
        openMacDocuments.clear();
        op_macos_shutdown_engine();
    });
}
#endif

+ (instancetype)openFile:(NSURL *)file extension:(NSString *)suffix {
    if (![self runtimeAvailable]) return nil;
    OfficeFormat format;
    LibreOfficeKitDocumentType type;
    if ([suffix isEqualToString:@"docx"]) {
        format = OfficeFormat::word;
        type = LOK_DOCTYPE_TEXT;
    } else if ([suffix isEqualToString:@"xlsx"]) {
        format = OfficeFormat::workbook;
        type = LOK_DOCTYPE_SPREADSHEET;
    } else if ([suffix isEqualToString:@"pptx"]) {
        format = OfficeFormat::slides;
        type = LOK_DOCTYPE_PRESENTATION;
    } else if ([suffix isEqualToString:@"pdf"]) {
        format = OfficeFormat::pdf;
        type = LOK_DOCTYPE_DRAWING;
    } else {
        return nil;
    }
    NSData *snapshot = boundedFile(file);
    if (!snapshot) return nil;
    if (format == OfficeFormat::pdf) {
        if (!memmem(snapshot.bytes, std::min(snapshot.length, NSUInteger{1024}), "%PDF-", 5)) return nil;
    } else if (!inspectPackage(snapshot, format)) {
        return nil;
    }
    NSURL *directory = [NSFileManager.defaultManager.temporaryDirectory
        URLByAppendingPathComponent:[@"office-preview-" stringByAppendingString:NSUUID.UUID.UUIDString]
                      isDirectory:YES];
    NSURL *source = [directory URLByAppendingPathComponent:[@"document." stringByAppendingString:suffix]];
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory
                                   withIntermediateDirectories:NO attributes:nil error:nil]) {
        return nil;
    }
    if (![snapshot writeToURL:source options:NSDataWritingAtomic error:nil]) {
        [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
        return nil;
    }

    __block OpenPaneLibreOfficeDocument *result;
    onOfficeQueue(^{
        LibreOfficeKit *engine = op_platform_engine();
        if (!engine || !LIBREOFFICEKIT_HAS(engine, documentLoadWithOptions)) return;
#if TARGET_OS_OSX
        registerMacShutdown();
#endif
        LibreOfficeKitDocument *document = engine->pClass->documentLoadWithOptions(
            engine, source.absoluteString.UTF8String, "EnableMacrosExecution=false,Batch=true");
        if (!document) return;
        if (document->pClass->getDocumentType(document) != type) {
            document->pClass->destroy(document);
            return;
        }
#if TARGET_OS_OSX
        document->pClass->initializeForRendering(
            document, R"({".uno:SpellOnline":{"type":"boolean","value":"false"}})");
#else
        document->pClass->initializeForRendering(document, nullptr);
#endif
        int view = document->pClass->getView(document);
        if (view < 0 || !LIBREOFFICEKIT_DOCUMENT_HAS(document, setViewReadOnly)) {
            document->pClass->destroy(document);
            return;
        }
        document->pClass->setViewReadOnly(document, view, true);
        NSMutableArray<NSNumber *> *indexes = [NSMutableArray array];
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        bool partsValid = true;
        if (format == OfficeFormat::word) {
            [indexes addObject:@0];
            [names addObject:@""];
        } else {
            int count = document->pClass->getParts(document);
            if (count <= 0 || static_cast<NSUInteger>(count) > partLimit) {
                partsValid = false;
            } else if (format == OfficeFormat::workbook) {
                // Calc's part metadata binds each visible name to its original native index.
                partsValid = visibleWorkbookParts(document, count, indexes, names);
            } else {
                for (int index = 0; index < count; ++index) {
                    [indexes addObject:@(index)];
                    [names addObject:@""];
                }
            }
        }
        if (!partsValid || indexes.count == 0) {
            document->pClass->destroy(document);
            return;
        }
        result = [[self alloc] initWithDocument:document directory:directory indexes:indexes names:names
                                     wordPages:format == OfficeFormat::word ? wordPageRectangles(document) : @[]];
#if TARGET_OS_OSX
        openMacDocuments.insert(document);
#endif
    });
    if (!result) [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
    return result;
}

- (instancetype)initWithDocument:(LibreOfficeKitDocument *)document
                       directory:(NSURL *)directory
                         indexes:(NSArray<NSNumber *> *)indexes
                           names:(NSArray<NSString *> *)names
                        wordPages:(NSArray<NSValue *> *)wordPages {
    self = [super init];
    if (self) {
        _document = document;
        _directory = directory;
        _view = document->pClass->getView(document);
        _partIndexes = [indexes copy];
        _partNames = [names copy];
        _wordPages = [wordPages copy];
    }
    return self;
}

- (void)dealloc {
    LibreOfficeKitDocument *document = _document;
    NSURL *directory = _directory;
    dispatch_block_t closeDocument = ^{
#if TARGET_OS_OSX
        if (openMacDocuments.erase(document))
#endif
            document->pClass->destroy(document);
        [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
    };
#if TARGET_OS_OSX
    // A desktop host can exit immediately after releasing its last document.
    onOfficeQueue(closeDocument);
#else
    dispatch_async(officeQueue(), ^{
        EngineAccess access;
        closeDocument();
    });
#endif
}

- (BOOL)selectPart:(NSInteger)part {
#if TARGET_OS_OSX
    if (openMacDocuments.find(_document) == openMacDocuments.end()) return NO;
#endif
    _document->pClass->setView(_document, _view);
    int nativePart = _partIndexes[part].intValue;
    if (_document->pClass->getPart(_document) != nativePart) {
        _document->pClass->setPart(_document, nativePart);
    }
    return YES;
}

- (CGSize)sizeForPart:(NSInteger)part {
    if (part < 0 || static_cast<NSUInteger>(part) >= _partIndexes.count) return CGSizeZero;
    __block CGSize size = CGSizeZero;
    onOfficeQueue(^{
        if (![self selectPart:part]) return;
        long width = 0;
        long height = 0;
        self->_document->pClass->getDocumentSize(self->_document, &width, &height);
        if (width > 0 && height > 0 && width <= INT_MAX && height <= INT_MAX) {
            size = CGSizeMake(width, height);
        }
    });
    return size;
}

- (NSData *)headerDataForPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels {
    if (part < 0 || static_cast<NSUInteger>(part) >= _partIndexes.count) return nil;
    int pixelWidth = positivePixels(pixels.width);
    int pixelHeight = positivePixels(pixels.height);
    int x, y, width, height;
    if (pixelWidth == 0 || pixelHeight == 0 ||
        !tileAxis(tile.origin.x, tile.size.width, x, width) ||
        !tileAxis(tile.origin.y, tile.size.height, y, height)) return nil;
    NSString *command = [NSString stringWithFormat:@".uno:ViewRowColumnHeaders?x=%d&y=%d&width=%d&height=%d",
                                                   x, y, width, height];
    __block NSData *data;
    onOfficeQueue(^{
        if (![self selectPart:part]) return;
        // Calc rounds each cell at the raster scale. Query at that same scale after painting.
        self->_document->pClass->setClientZoom(self->_document, pixelWidth, pixelHeight, width, height);
        char *json = self->_document->pClass->getCommandValues(self->_document, command.UTF8String);
        self->_document->pClass->setClientZoom(self->_document, 1, 1, 15, 15);
        if (json) {
            data = [NSData dataWithBytes:json length:std::strlen(json)];
            std::free(json);
        }
    });
    return data;
}

#if TARGET_OS_OSX
- (CGImageRef)renderPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels {
#else
- (UIImage *)renderPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels {
#endif
    if (part < 0 || static_cast<NSUInteger>(part) >= _partIndexes.count) return nullptr;
    int pixelWidth = positivePixels(pixels.width);
    int pixelHeight = positivePixels(pixels.height);
    int x, y, width, height;
    if (pixelWidth == 0 || pixelHeight == 0 ||
        !tileAxis(tile.origin.x, tile.size.width, x, width) || !tileAxis(tile.origin.y, tile.size.height, y, height)) {
        return nullptr;
    }
    NSUInteger bytesPerRow = static_cast<NSUInteger>(pixelWidth) * 4;
    NSMutableData *buffer = [NSMutableData dataWithLength:bytesPerRow * pixelHeight];
    __block int mode = -1;
    onOfficeQueue(^{
        if (![self selectPart:part]) return;
        mode = self->_document->pClass->getTileMode(self->_document);
        self->_document->pClass->paintTile(self->_document, static_cast<unsigned char *>(buffer.mutableBytes),
            pixelWidth, pixelHeight, x, y, width, height);
    });
    if (mode != LOK_TILEMODE_RGBA && mode != LOK_TILEMODE_BGRA) return nullptr;
    const auto order = static_cast<CGBitmapInfo>(
        mode == LOK_TILEMODE_RGBA ? kCGBitmapByteOrder32Big : kCGBitmapByteOrder32Little);
    const auto alpha = static_cast<CGBitmapInfo>(
        mode == LOK_TILEMODE_RGBA ? kCGImageAlphaPremultipliedLast : kCGImageAlphaPremultipliedFirst);
    const CGBitmapInfo layout = order | alpha;
    CGColorSpaceRef colors = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)buffer);
    CGImageRef image = colors && provider ? CGImageCreate(pixelWidth, pixelHeight, 8, 32, bytesPerRow, colors,
        layout, provider, nullptr, false, kCGRenderingIntentDefault) : nullptr;
    if (provider) CGDataProviderRelease(provider);
    if (colors) CGColorSpaceRelease(colors);
#if TARGET_OS_OSX
    return image;
#else
    UIImage *output = image ? [UIImage imageWithCGImage:image] : nil;
    if (image) CGImageRelease(image);
    return output;
#endif
}

@end

#else

@implementation OpenPaneLibreOfficeDocument

+ (BOOL)runtimeAvailable { return NO; }
#if TARGET_OS_OSX
+ (void)shutdownRuntime {}
#endif
+ (instancetype)openFile:(NSURL *)file extension:(NSString *)suffix { return nil; }
- (NSArray<NSString *> *)partNames { return @[]; }
- (NSArray<NSValue *> *)wordPages { return @[]; }
- (CGSize)sizeForPart:(NSInteger)part { return CGSizeZero; }
- (NSData *)headerDataForPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels { return nil; }
#if TARGET_OS_OSX
- (CGImageRef)renderPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels { return nullptr; }
#else
- (UIImage *)renderPart:(NSInteger)part tile:(CGRect)tile pixels:(CGSize)pixels { return nil; }
#endif

@end

#endif
