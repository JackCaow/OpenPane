# OpenPane Mini for Android

Mini is an independent read-only backend for Android 7.0 (API 24) and newer.
It uses Android Canvas, StaticLayout and the platform ZIP and XML readers. The
AAR has no third-party dependencies, native libraries or manifest permissions.
It does not require a LibreOffice runtime, Compose, network access or a server.

[中文接入指南](README.zh-CN.md) · [Release 0.1.0](https://github.com/JackCaow/OpenPane/releases/tag/mini-v0.1.0)

## Install the AAR

Download [openpane-mini-0.1.0.aar](https://github.com/JackCaow/OpenPane/releases/download/mini-v0.1.0/openpane-mini-0.1.0.aar)
to `app/libs/`. Alternatively, run these commands from the host project root
with GitHub CLI and `shasum` to verify all release assets before copying the AAR.

```sh
release_dir=$(mktemp -d)
gh release download mini-v0.1.0 --repo JackCaow/OpenPane --dir "$release_dir" &&
  (cd "$release_dir" && shasum -a 256 -c SHA256SUMS) &&
  mkdir -p app/libs &&
  cp "$release_dir/openpane-mini-0.1.0.aar" app/libs/
```

Set `minSdk` to at least 24 and add the dependency in `app/build.gradle.kts`.

```kotlin
dependencies {
    implementation(files("libs/openpane-mini-0.1.0.aar"))
}
```

Mini ships separately from the Full SDK. The 0.1.0 AAR is 36,700 bytes.
No JitPack repository, Full runtime or other OpenPane module is needed.

## Draw a page

Call `firstPage(file)` on a worker thread and display the returned bitmap on
the UI thread. This example limits the bitmap to 1080 × 1600 pixels.

```kotlin
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import com.openpane.mini.MiniDocument
import java.io.File
import kotlin.math.roundToInt

fun renderPage(doc: MiniDocument, index: Int): Bitmap {
    require(index in 0 until doc.pageCount)
    val width = doc.getWidth(index)
    val height = doc.getHeight(index)
    val scale = minOf(1080f / width, 1600f / height)
    val bitmap = Bitmap.createBitmap(
        (width * scale).roundToInt().coerceAtLeast(1),
        (height * scale).roundToInt().coerceAtLeast(1),
        Bitmap.Config.ARGB_8888
    )
    val canvas = Canvas(bitmap)
    canvas.drawColor(Color.WHITE)
    canvas.scale(scale, scale)
    doc.drawPage(index, canvas)
    return bitmap
}

fun firstPage(file: File): Bitmap =
    MiniDocument.open(file).use { doc -> renderPage(doc, 0) }
```

## Reader lifecycle

- `MiniDocument.supports(file.name)` checks the extension only. For a picker
  URI, stream the selection into a private temporary file with a generated
  name and the matching extension. Stop at `MiniDocument.MAX_BYTES` (25 MiB)
  even when the provider omits the length. Discard incomplete copies.
- Keep the file readable. Open, render and close on the same worker thread.
  For multiple pages, reuse the open document and call `renderPage(doc, index)`
  for visible pages. Cache only a few bitmaps. Close before deleting the file.
- Page indexes start at zero. `getSection(index)` returns a worksheet name for
  XLSX and an empty string otherwise. Map each name to its first page to
  implement sheet switching. The page count can exceed the sheet count.
- Handle `IOException` for missing, invalid or oversized files. Offer to open
  the original in another viewer using a read-only URI grant. Mini never
  fetches linked media, executes macros or recalculates formulas.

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
- Inputs are limited to 25 MiB, 6,000 entries, 32 MiB declared expanded size
  per entry, 128 MiB total declared expanded size and 48 MiB XML reads. Parsing and layout have further limits,
  including 2,000 pages and 100,000 populated workbook cells. Layout data
  stays in memory until close. Images are decoded on demand.

## Build

From `android/`, with JDK 17 and Android SDK Platform 34 installed, run

```sh
./gradlew -PminiOnly :mini:assembleRelease :mini:checkMiniSize
```

Copy `mini/build/outputs/aar/mini-release.aar` into `app/libs/` and match the
filename in Gradle. The check rejects a missing AAR, any bundled `.so` or
a size above 1,000,000 bytes. To measure the
actual APK cost, build the same host variant with and without Mini. Omitting
`-PminiOnly` preserves the existing Full modules and their runtime requirements.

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
