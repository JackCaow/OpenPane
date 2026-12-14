## 0.1.11-dev.1

- Improve DOCX pagination for hidden table end marks and pages with floating shapes in the temporary Flutter preview copy.
- Draw a static Excel region map when the workbook includes cached district boundaries and a complete local data range. Unsupported maps keep their original drawing.
- Accept xml 6.6.1 and 7.x. The native runtime remains at 0.1.10.

## 0.1.10

- Ship the corrected iOS preview framework with the LibreOfficeKit bridge enabled.
- Fix blank regions during rapid scrolling in the native Android and iOS Word and PDF previews.

## 0.1.9

- Fix blank regions during rapid scrolling in the native Android and iOS Word and PDF previews. Cached high-resolution and fallback tiles now cover the visible content before rendering is deferred.
- Align the Flutter package with the 0.1.9 native SDKs.

## 0.1.8

- Align the Flutter package with the 0.1.8 native SDKs and matching runtimes.
- Add an opt-in PDFKit backend to the native iOS and macOS SDKs.
- Reuse fixed high-resolution tiles when revisiting Word and PDF pages in the native iOS and Android previews.

## 0.1.7

- Align the Flutter package with the 0.1.7 iOS and Android SDKs.
- Release the companion macOS SDK with sharp viewport rendering, PDF text copying, and trackpad pinch zoom.

## 0.1.6

- Run Android release staging on older Python versions used by JitPack's default build image.
- Publish the Flutter package alongside the matching native Apple and Android SDKs.

## 0.1.5

- Publish the Flutter package alongside the matching native iOS, Android, and macOS SDK versions.
- Use the ARM64 Android AARs and iOS runtime published for v0.1.5.

## 0.1.4

- Lower the ARM64 iPhone deployment target to iOS 15 and retain the bundled fonts and ICU data.
- Render saved Excel PivotChart series on iOS.

The builds were exercised on iOS 27.2.1. Runtime validation on iOS 15 is pending.

## 0.1.3

- Support Android 10 (API 29) on ARM64.
- Restore missing Excel PivotChart series in Android previews when Excel stores the values in the chart cache.

## 0.1.2

- Enable tag-triggered publishing to pub.dev with the existing ARM64 runtime.

## 0.1.1

- Distribute the Android ARM64 runtime and bridge through JitPack.

## 0.1.0

- Render local DOCX, XLSX, PPTX and PDF files on ARM64 Android and iOS.
- Keep PDF and Word previews sharp while scrolling and revisiting recent pages.
