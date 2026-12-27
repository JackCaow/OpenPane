# OpenPane

![OpenPane banner showing document, spreadsheet, slide, and PDF previews around a phone](docs/images/openpane-banner.webp)

**Embed Word, Excel, PowerPoint, and PDF previews in your mobile app.**

Choose **Mini** for a small Android app that draws Office pages in its own UI.
Choose **Full** for a ready-made viewer backed by LibreOfficeKit.

| SDK | Platforms | Preview |
| --- | --- | --- |
| [Mini](#android-mini) | Android 7.0+ (API 24), no native ABI requirement | Offline DOCX, XLSX and PPTX pages on Android Canvas |
| [Full](#install-and-open-a-file) | Android 10+ ARM64, iOS 15+ ARM64, macOS 12+ Apple Silicon | Office and PDF viewers for Compose, SwiftUI, Flutter and AppKit |

[Android Mini](#android-mini) ·
[Flutter package](https://pub.dev/packages/openpane) ·
[Install Full](#install-and-open-a-file) ·
[Device preview](#on-device-preview) ·
[SDK releases](https://github.com/JackCaow/OpenPane/releases) ·
[Try the demos](#try-the-demos)

## Android Mini

[Download Mini 0.2.0 AAR](https://github.com/JackCaow/OpenPane/releases/download/mini-v0.2.0/openpane-mini-0.2.0.aar) ·
[Release notes and checksums](https://github.com/JackCaow/OpenPane/releases/tag/mini-v0.2.0) ·
[Integration guide](android/mini/README.md) ·
[中文接入指南](android/mini/README.zh-CN.md)

Put the **67,066-byte** AAR in `app/libs/` and add this to `app/build.gradle.kts`.

```kotlin
dependencies {
    implementation(files("libs/openpane-mini-0.2.0.aar"))
}
```

Open a local file with `MiniDocument.open(file)` on a worker thread. Draw
visible pages with `drawPage(index, canvas)` and close the document on the
same thread. Your app provides navigation, zoom and PDF handling. Mini requires
no network access, additional permissions, native libraries or third-party runtime.

| Mini 0.2.0 | Preview behavior |
| --- | --- |
| DOCX | Reflows text and tables with multilevel numbering, headers, footers and common polygon-based WMF/EMF illustrations. |
| XLSX | Wraps text, formats currency and displays saved chart series on separate pages in the same worksheet. |
| PPTX | Streams shapes and draws tables, supported charts and SmartArt with saved drawing data. |

Mini shows saved values and static slides. It does not recalculate formulas.
For the [supported formats and limits](android/mini/README.md#scope-and-limits),
see the integration guide. Upgrading from Mini 0.1.0 only requires replacing
the AAR and dependency filename. Invalidate cached previews and page counts.

## Full SDK preview features

| Format | What readers can do |
| --- | --- |
| Word `.docx` | Scroll the paginated document, follow its layout, and jump to a page. |
| Excel `.xlsx` | Switch worksheets and pan or zoom the grid with row and column headers. The viewer also renders saved PivotChart series. |
| PowerPoint `.pptx` | Browse slides with their original images, charts, and diagrams. |
| PDF `.pdf` | Scroll and zoom pages. The native iOS view also lets readers long-press to select and copy text. |

The Flutter viewer keeps rendered Word and PDF tiles near the viewport. It
reuses recent detail when you reverse direction and renders fresh tiles at
higher zoom levels.

## On-device preview

Captured on a Xiaomi phone running the Flutter demo. The clip shows the
annual report's Word pages, grid panning and sheet switching in the Excel sales
workbook, thumbnail navigation in NASA's IXPE presentation, and 200% zoom on
a table in the annual report PDF.

![Xiaomi recording of Word page scrolling, Excel worksheets, PowerPoint slide navigation, and PDF zoom](docs/images/openpane-device-preview.gif)

## Install and open a file

The mobile Full SDK examples below target v0.1.8 and support **Android 10+
on ARM64** and **iOS 15+ on ARM64 iPhones**. The host app handles file picking or downloading and keeps the
local file readable while the preview is open.

### macOS · Cocoa/AppKit

OpenPaneMacOS supports Apple Silicon on macOS 12 or later. Install the
prebuilt SDK with CocoaPods and embed the supplied LibreOfficeKit runtime.
See the [macOS installation and demo instructions](macos/README.md).

### Flutter

```sh
flutter pub add openpane
```

```dart
import 'package:openpane/openpane.dart';

OfficePreview reportPreview(String path) {
  return OfficePreview(input: OfficeInput.imported(XFile(path)));
}
```

Android hosts need JitPack in their Gradle repositories and `minSdk` 29 or
higher. iOS hosts enable Flutter's Swift Package Manager integration.
[Flutter host configuration](flutter/packages/openpane/README.md)

### Android · Jetpack Compose

Add JitPack to the project's dependency repositories alongside Google and
Maven Central. Use Android SDK 35 or newer for compilation and set `minSdk`
to 29 or higher.

```kotlin
maven {
    url = uri("https://jitpack.io")
    content { includeGroup("com.github.JackCaow.OpenPane") }
}
```

```kotlin
dependencies {
    implementation("com.github.JackCaow.OpenPane:openpane-preview:v0.1.8")
}
```

Call `OfficePreview(file = localFile)` from Compose after importing
`com.openpane.preview.OfficePreview`.

### iOS · SwiftUI

In Xcode, add the package at `https://github.com/JackCaow/OpenPane.git` from
version `0.1.8` and select **OpenPane**.

```swift
import OpenPane
import SwiftUI

struct ReportPreview: View {
    let file: URL

    var body: some View {
        if let preview = OfficeFilePreview(file: file) {
            preview
        }
    }
}
```

For CocoaPods, use the versioned podspec:

```ruby
pod 'OpenPane', :podspec => 'https://github.com/JackCaow/OpenPane/releases/download/v0.1.8/OpenPane.podspec'
```

#### Optional PDFKit backend

Starting with OpenPane 0.1.8, use `OfficeFilePreview(file: url, pdfBackend: .pdfKit)`
to display a PDF with Apple's system viewer. The `pdfBackend:` initializer also
accepts `theme:` and `bottomControls:`. Page navigation and the controls snapshot
work with either backend. The original initializer defaults to LibreOfficeKit,
and Office formats always use LibreOfficeKit.

## Customize the preview

The native previews expose the theme, current page, slide or sheet, and
navigation actions. Supply your own bottom bar to fit the preview into your
app's interface.

| Platform | Theme | Custom controls |
| --- | --- | --- |
| SwiftUI | `OfficePreviewTheme` | `OfficeFilePreview(..., bottomControls:)` |
| Compose | `OfficePreviewColors` | `OfficePreview(..., bottomBar = ...)` |

The controls expose the zero-based index, total count, sheet name when
available, `goTo(index)`, and `resetZoom()`. Read the next controls snapshot
after scrolling or jumping to keep your page indicator in sync.

## Try the demos

Open **Sample Files** to test real documents. Use **Open File** to preview one
of your own files. **Custom Preview** demonstrates the alternative theme and
bottom controls.

| Sample | What to inspect |
| --- | --- |
| Insolvency Service annual report · Word | Cover graphics, table of contents, and multi-page financial tables |
| Microsoft sales dashboard · Excel | Dense order data, worksheets, filters, and dashboard charts |
| NASA IXPE mission · PowerPoint | Layered imagery, charts, and slide navigation |
| Insolvency Service annual report · PDF | Page jumps, zoom, and rendered text and charts across 137 pages |

Build the [Flutter demo](flutter/README.md), or use the native build steps below.

### iOS demo

Use Xcode, XcodeGen, Python 3.11+, and an iPhone on iOS 15 or later. The runtime
build uses the iPhoneOS toolchain, GNU Make, and the upstream build dependencies.
Start with [LibreOffice 26.2.7.3](https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3).

```sh
./scripts/build-ios-office-runtime.sh /path/to/libreoffice-26.2.7.3
python3 scripts/prepare-ios-office-preview.py /path/to/libreoffice-26.2.7.3
xcodegen generate --spec ios/project.yml
open ios/OpenPane.xcodeproj
```

Select a signing team and a physical iPhone in Xcode, then run `OpenPaneDemo`.
The staged runtime in `ios/Runtime` references the built LibreOffice tree, so
keep that tree at its original path.
To use this build from the local Swift package, run
`scripts/package-apple-sdk.sh dist/apple-ios15`.

### Android demo

Use JDK 17, Android SDK 35, the NDK version declared in
`android/preview/build.gradle.kts`, and an ARM64 device or emulator on Android
10 or later.

```sh
scripts/build-android-office-runtime.sh /path/to/libreoffice-source /path/to/android-sdk /path/to/android-ndk
python3 scripts/prepare-android-office-preview.py /path/to/libreoffice-source runtime/android-api29
cd android
./gradlew :demo:assembleDebug -Popenpane.officeRuntime=../runtime/android-api29
adb install -r demo/build/outputs/apk/debug/demo-debug.apk
```

Keep the engine source tree for incremental builds. The Flutter demo can reuse
the staged API 29 runtime. The build retains the bundled fonts, ICU, Writer
pagination fixes, and resolution-aware PDF tiles.

## Releases and licenses

See the [release workflow](docs/release.md) for preparing runtime bundles and
publishing a version tag. OpenPane code uses [Apache-2.0](LICENSE).
LibreOfficeKit, bundled fonts, and sample files have their own terms.
[Third-party notices](THIRD_PARTY_NOTICES.md)
