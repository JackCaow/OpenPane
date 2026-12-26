# OpenPane Mini for Android

Mini is an independent read-only backend for Android 7.0 (API 24) and newer.
It uses Android Canvas, StaticLayout and the platform ZIP and XML readers. The
AAR has no third-party dependencies, native libraries or manifest permissions.
It does not require a LibreOffice runtime, Compose, network access or a server.

## Build

From the android directory, with JDK 17 and the Android SDK installed, run

```sh
./gradlew -PminiOnly :mini:assembleRelease :mini:checkMiniSize
```

Use mini/build/outputs/aar/mini-release.aar in the host. The check rejects a
missing AAR, any bundled .so or a size above 1,000,000 bytes. To measure the
actual APK cost, build the same host variant with and without Mini. Omitting
-PminiOnly preserves the existing Full modules and their runtime requirements.

## Usage

Use a readable local file with the correct extension. With the system document
picker, copy only the chosen URI to an app-private location with a byte limit.
Keep the original URI or a FileProvider URI for sharing. Opening and drawing
belong on the same worker thread. Reuse the document until the viewer closes.

```kotlin
MiniDocument.open(file).use { doc ->
    require(doc.pageCount > 0)
    val i = 0
    val width = 900
    val scale = width.toFloat() / doc.getWidth(i)
    val height = (doc.getHeight(i) * scale).toInt().coerceAtLeast(1)
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawColor(Color.WHITE)
    canvas.scale(scale, scale)
    doc.drawPage(i, canvas)
    // Pass the bitmap to the UI. For a tile, translate before scaling.
}
```

Pages are zero-based. getSection(i) returns the worksheet name or an empty
string. Host controls can jump to the first page carrying each name. A missing
or invalid local package raises IOException. Mini never fetches linked media,
executes macros or recalculates spreadsheet formulas.

## Scope and limits

- DOCX reflows paragraphs and common run formatting, headings, embedded
  raster pictures and tables to fixed pages. Page breaks and horizontal spans
  are supported. Pagination, floating drawings and nested tables can differ
  from Word.
- XLSX reads visible sheets, sparse cell addresses, shared strings, cached
  values, common numeric formats and merges within a page. The grid is split
  into 40-row by 12-column bands. Long text can be truncated. Charts and
  pivot dashboards are not rendered. A missing formula result shows 未缓存.
- PPTX supports slide order, basic master and layout graphics, shapes, text
  and embedded raster pictures. Some theme styles, animations, SmartArt,
  video and chart detail are omitted. Use Full for complex layouts.
- PDF stays with the host viewer. Legacy binary Office files and encrypted
  packages are unsupported. Keep an external viewer fallback.
- Inputs are limited to 25 MiB, 6,000 entries, 128 MiB total expanded ZIP
  metadata size and 48 MiB XML reads. Parsing and layout have further limits,
  including 2,000 pages and 100,000 populated workbook cells. Layout data
  stays in memory until close. Images are decoded on demand.

## Instrumentation smoke test

Generate fixtures in an empty directory with Python, python-docx, openpyxl,
python-pptx and Pillow. Run on a dedicated test device. The test runner reads
its external files directory and saves first and last page PNGs for review.

```sh
# Run from android/
fixtures=$(mktemp -d)
script="$PWD/mini/src/androidTest/fixtures.py"
(cd "$fixtures" && python3 "$script")
./gradlew -PminiOnly :mini:assembleDebugAndroidTest
adb install -r mini/build/outputs/apk/androidTest/debug/mini-debug-androidTest.apk
d=/sdcard/Android/data/com.openpane.mini.test/files
adb shell mkdir -p "$d"
adb push "$fixtures"/*x ../samples/*x "$d/"
adb shell am instrument -w com.openpane.mini.test/com.openpane.mini.MiniSmoke
```

Inspect the reported file count and failures. The tests exercise the real
renderer, worksheet order, slide count, page breaks, malformed input and
basic nonblank output. They do not certify pixel equivalence with Office.
