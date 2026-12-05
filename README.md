# OpenPane

OpenPane renders local Word (`.docx`), Excel (`.xlsx`), PowerPoint (`.pptx`), and PDF files on iOS and Android. The apps render the original documents with LibreOfficeKit. The host supplies a readable local file and owns its lifetime.

```text
OpenPane Demo
  Samples                 Open File
  Word · Excel · PPT · PDF     |
                  \           /
                   Local file
                       |
              OpenPane preview
                       |
                LibreOfficeKit
```

The demo uses the same four original documents on both platforms:

| Format | Sample | What to inspect |
| --- | --- | --- |
| Word | Insolvency Service annual report | Cover graphics, table of contents, multi-page layout, and financial tables |
| Excel | Microsoft sales dashboard | Dense order data, filters, worksheets, and dashboard charts |
| PowerPoint | NASA IXPE mission | Layered imagery, diagrams, charts, and slide thumbnails |
| PDF | Insolvency Service annual report | 137 pages, rendered text and charts, page jumps, and zoom |

On iOS, long-press text in the PDF to select and copy it.

The [Flutter demo](flutter/README.md) uses the same four sample files and LibreOfficeKit engine through Dart FFI and a Flutter canvas.

## Customize the preview

In either demo, choose **Custom Preview** and open a bundled document. The demo supplies the theme and draws its own bottom bar. Tap the page counter to jump directly to a page, then scroll the document to see the displayed page follow the viewport. The theme button in the toolbar changes the preview appearance while keeping the current reading position.

```text
Host screen     [ Close           File name           Theme ]
OpenPane        [        Original document and gestures    ]
Host bottom bar [ Previous          Page 1 of 3         Next ]
                                   | read position
                                   | send navigation actions
                                   v
                            OpenPane preview
```

The built-in previews remain available through the standard sample list.

On iOS, pass an `OfficePreviewTheme` and the `bottomControls` view builder to
`OfficeFilePreview`. On Android, pass `OfficePreviewColors` and the
`bottomBar` composable to `OfficePreview`. Both control values expose the
current zero-based index, item count, current sheet name when applicable,
`goTo(index)`, and `resetZoom()`. Treat the control value as a snapshot of the
same preview and read the new value after a gesture or command updates it.

## Install the SDK

- **Flutter** — `flutter pub add openpane`. Enable Swift Package Manager in
  the Flutter host for iOS. Follow the [Flutter Android setup](flutter/packages/openpane/README.md)
  to add JitPack and set the minimum SDK.
- **Android / Jetpack Compose** — add
  `implementation("com.github.JackCaow.OpenPane:openpane-preview:v0.1.1")`
  with [JitPack](https://jitpack.io/#JackCaow/OpenPane) and Google in your dependency repositories.
- **iOS / SwiftPM** — add `https://github.com/JackCaow/OpenPane.git` from
  version `0.1.1` and select the `OpenPane` library product.
- **iOS / CocoaPods** — use the versioned podspec hosted on GitHub.

```ruby
pod 'OpenPane', :podspec => 'https://raw.githubusercontent.com/JackCaow/OpenPane/v0.1.1/OpenPane.podspec'
```

The distributed engine supports ARM64 iPhones on iOS 17+ and ARM64 Android
devices on Android 12+. See [registry setup and release status](docs/release.md)
and the [versioned downloads](https://github.com/JackCaow/OpenPane/releases).

## iOS Demo

Use Xcode, XcodeGen, Python 3.11 or later, and an iPhone running iOS 17 or later. The engine build uses the LibreOffice iPhoneOS toolchain, GNU Make, and the upstream build dependencies. Start with [LibreOffice 26.2.7.3](https://github.com/LibreOffice/core/tree/libreoffice-26.2.7.3).

```sh
./scripts/build-ios-office-runtime.sh /path/to/libreoffice-26.2.7.3
python3 scripts/prepare-ios-office-preview.py /path/to/libreoffice-26.2.7.3
xcodegen generate --spec ios/project.yml
open ios/OpenPane.xcodeproj
```

In Xcode, select a signing team for the `OpenPaneDemo` target, select the physical iPhone, and run the `OpenPaneDemo` scheme. The staged runtime in `ios/Runtime` references the built LibreOffice source tree. Keep that tree at its original location while building the app.

The `OpenPane` framework exposes `OfficeFilePreview(file: localURL)` as a SwiftUI view. It links the `OpenPaneRuntime` framework, which contains the engine and its resources. The shipped engine configuration targets iPhoneOS ARM64.

## Android Demo

Use JDK 17, Android SDK 35, the Android NDK version declared in `android/preview/build.gradle.kts`, and an ARM64 phone or emulator running Android 12 or later.

Build and stage the patched Android runtime from the LibreOffice 26.2.7.3 source tree, then build the demo:

```sh
scripts/build-android-office-runtime.sh /path/to/libreoffice-source /path/to/android-sdk /path/to/android-ndk
python3 scripts/prepare-android-office-preview.py /path/to/libreoffice-source runtime/android-pdf-tiled
cd android
./gradlew :demo:assembleDebug -Popenpane.officeRuntime=../runtime/android-pdf-tiled
adb install -r demo/build/outputs/apk/debug/demo-debug.apk
```

Open **OpenPane** on the device. The Android library module `:preview` exposes the Compose function `OfficePreview(file)`. Its host can copy a document picked through Android's file picker into the app cache before passing it to the view.

The source build provides complete Writer pagination before page navigation and renders PDF tiles at the requested resolution. Keep the source build directory for incremental engine builds and reuse the staged runtime for Flutter. The preparation script also accepts the [pinned LibreOffice Viewer APK](https://f-droid.org/repo/org.documentfoundation.libreoffice_135.apk) and checks its SHA-256 before extraction.

See [third-party notices](THIRD_PARTY_NOTICES.md) for runtime and sample provenance.
