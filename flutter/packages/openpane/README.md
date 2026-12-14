# OpenPane for Flutter

![OpenPane banner showing document, spreadsheet, slide, and PDF previews around a phone](https://raw.githubusercontent.com/JackCaow/OpenPane/v0.1.10/docs/images/openpane-banner.webp)

**Embed Word, Excel, PowerPoint, and PDF previews in your Flutter app.**

OpenPane renders local documents on-device with LibreOfficeKit and displays
them on a Flutter canvas. Give the preview a readable local file from your
app's file picker or download flow.

[Install](#install-and-open-a-file) ·
[Device preview](#on-device-preview) ·
[Try the demo](#try-the-demo) ·
[SDK releases](https://github.com/JackCaow/OpenPane/releases)

## Preview features

| Format | What readers can do |
| --- | --- |
| Word `.docx` | Scroll through the original page layout and jump to a page. |
| Excel `.xlsx` | Switch worksheets and pan or zoom the grid with row and column headers. OpenPane renders saved PivotChart series. |
| PowerPoint `.pptx` | Browse slides and jump with thumbnails. |
| PDF `.pdf` | Scroll, jump to a page, and zoom into text and tables. |

The viewer reuses nearby Word and PDF tiles during scrolling and renders detail
at higher resolutions as you zoom.

Flutter 0.1.11 uses the 0.1.10 native runtime. It adjusts DOCX pagination
in a temporary copy and displays static Excel district maps when the workbook
contains both cached boundaries and complete local values. No map service is
contacted. Unsupported maps retain the native rendering.

## On-device preview

The Flutter demo on a Xiaomi phone shows Word scrolling, Excel worksheet
navigation, PowerPoint thumbnails, and a PDF table at 200% zoom.

![Xiaomi recording of the Flutter Word, Excel, PowerPoint, and PDF previews](https://raw.githubusercontent.com/JackCaow/OpenPane/v0.1.10/docs/images/openpane-device-preview.gif)

## Install and open a file

OpenPane runs on **Android 10+ (API 29) on ARM64** and **iOS 15+ on ARM64
iPhones**. Keep the local file readable while its preview is open.

```sh
flutter pub add openpane
```

```dart
import 'package:flutter/material.dart';
import 'package:openpane/openpane.dart';

void openPreview(BuildContext context, String path) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => OfficePreview(input: OfficeInput.imported(XFile(path))),
    ),
  );
}
```

### Android

Set `minSdk` to 29 or higher in `android/app/build.gradle.kts`. Use Android SDK
35 or newer for compilation. Add JitPack inside the existing
`allprojects { repositories { ... } }` block in `android/build.gradle.kts`,
alongside Google and Maven Central.

```kotlin
maven {
    url = uri("https://jitpack.io")
    content { includeGroup("com.github.JackCaow.OpenPane") }
}
```

For projects that centralize repositories, put that entry in
`dependencyResolutionManagement.repositories` in `android/settings.gradle.kts`.

### iOS

Enable Flutter's Swift Package Manager integration in your app's `pubspec.yaml`.

```yaml
flutter:
  config:
    enable-swift-package-manager: true
```

## Try the demo

The demo includes the Insolvency Service annual report in Word and PDF, a
Microsoft sales workbook, and NASA's IXPE presentation. **Open File** uses
the system file picker. **Custom Preview** shows an alternate theme and
navigation controls.

[Flutter demo build instructions](https://github.com/JackCaow/OpenPane/blob/v0.1.10/flutter/README.md)

## Releases and licenses

OpenPane uses [Apache-2.0](https://github.com/JackCaow/OpenPane/blob/v0.1.10/LICENSE).
[Third-party notices](https://github.com/JackCaow/OpenPane/blob/v0.1.10/THIRD_PARTY_NOTICES.md)
cover LibreOfficeKit, bundled fonts, and sample files.
