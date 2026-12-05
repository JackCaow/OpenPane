# OpenPane Flutter demo

This demo uses a Flutter canvas and Dart gestures. It calls the shared C ABI in
[`ffi/native`](../ffi/native) through a dedicated Dart worker isolate. Its host
projects link and initialize LibreOfficeKit without the SwiftUI or Compose
preview modules.

The sample list uses the same original DOCX, XLSX, PPTX, and PDF files in
[`samples/`](../samples) as both native demos. Word and PDF use continuous
scrolling. Excel displays visible sheets and row and column headers. PowerPoint
fits one slide at a time. Tap the position in the bottom bar to jump, drag to
scroll, and pinch or double-tap to zoom. Tap the zoom percentage to reset it.

**Custom Preview** uses the same samples with a replaceable bottom bar and a
theme toggle. **Open File** opens a local document through the system picker.

Word and PDF reuse page-aligned, high-resolution tiles while scrolling. The
renderer fills the viewport and pre-renders a short band in the scroll
direction. During fast motion or pinch zoom, a low-resolution preview can fill
gaps until the requested scale catches up. Tiles near the viewport stay cached
on both sides so reversing direction can reuse recent detail.

## Build

Prepare the LibreOfficeKit runtimes using the
[OpenPane runtime instructions](../README.md). This demo uses the same build
inputs and bundles the engine resources in its own app.

```sh
scripts/package-apple-sdk.sh dist/apple
ln -s ../../../../../dist/apple/OpenPaneRuntime.xcframework \
  flutter/packages/openpane/ios/openpane/OpenPaneRuntime.xcframework
cd flutter
flutter pub get
flutter build apk --release --target-platform android-arm64
FLUTTER_SWIFT_PACKAGE_MANAGER=true flutter build ios --release --no-codesign
```

Android defaults to `../runtime/android-pdf-tiled` and accepts the Gradle
`openpane.officeRuntime` and `openpane.lokIncludeDir` properties. iOS uses
the locally packaged runtime XCFramework through the plugin. Sign the iPhoneOS app
before installation. Supported devices are Android 12+ ARM64 and iOS 17+
ARM64. The iPhone Simulator engine is outside this demo.

Build both runtimes using the linked source instructions to get the Writer
pagination fixes and resolution-aware PDF zoom. Set `openpane.officeRuntime`
if the Android runtime is staged outside the default directory.

Long-press PDF text selection is currently available in the native iOS preview.
