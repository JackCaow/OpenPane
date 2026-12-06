# OpenPane Flutter demo

![OpenPane banner showing document, spreadsheet, slide, and PDF previews around a phone](../docs/images/openpane-banner.webp)

**Try OpenPane's Word, Excel, PowerPoint, and PDF previews in Flutter.**

The demo draws documents on a Flutter canvas. Dart FFI calls the
[shared native bridge](../ffi/native) on a worker isolate to render the local
files with LibreOfficeKit.

[Flutter package](https://pub.dev/packages/openpane) ·
[Device preview](#on-device-preview) ·
[Try the demo](#try-the-demo) ·
[Build](#build)

## Preview features

| Format | What to inspect |
| --- | --- |
| Word `.docx` | Browse the annual report's pages and jump to a specific page. |
| Excel `.xlsx` | Switch sales worksheets, pan the grid, and view the saved PivotChart series on Android. |
| PowerPoint `.pptx` | Browse NASA's IXPE slides and jump with thumbnails. |
| PDF `.pdf` | Jump to a page and zoom into the annual report's tables. |

Word and PDF previews reuse nearby tiles as you scroll and render more detail
at higher zoom levels.

## On-device preview

![Xiaomi recording of the Flutter Word, Excel, PowerPoint, and PDF previews](../docs/images/openpane-device-preview.gif)

## Try the demo

Open **Sample Files** to use the original [sample documents](../samples). Use
**Open File** to select a local document and **Custom Preview** to try alternate
bottom controls and a theme toggle. Tap the position in the bottom bar to
jump. Pinch or double-tap to zoom, and tap the zoom percentage to reset it.

## Build

Use Flutter 3.41.6 or later. Prepare the runtimes with the
[OpenPane build instructions](../README.md#try-the-demos).

### Android

Use an ARM64 device or emulator on Android 10 or later. The demo reads the
staged runtime from `runtime/android-api29` at the repository root. Set
`openpane.officeRuntime` or `openpane.lokIncludeDir` in Gradle when using a
different runtime or LibreOfficeKit header directory.

```sh
cd flutter
flutter pub get
flutter build apk --release --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### iOS

Use an ARM64 iPhone on iOS 15 or later. Run the following from the repository
root with the iPhoneOS runtime built for iOS 15. Select a signing team before
installing the app on the iPhone.

```sh
scripts/package-apple-sdk.sh dist/apple-ios15
ln -s ../../../../../dist/apple-ios15/OpenPaneRuntime.xcframework \
  flutter/packages/openpane/ios/openpane/OpenPaneRuntime.xcframework
cd flutter
flutter pub get
FLUTTER_SWIFT_PACKAGE_MANAGER=true flutter build ios --release --no-codesign
```

## Releases and licenses

See the [Flutter host instructions](packages/openpane/README.md) to integrate
the package and the [release workflow](../docs/release.md) to prepare a tag.
[Third-party notices](../THIRD_PARTY_NOTICES.md) cover LibreOfficeKit, bundled
fonts, and sample files.
