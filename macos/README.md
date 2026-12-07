# OpenPane for macOS

OpenPaneMacOS previews DOCX, XLSX, PPTX, and PDF in native macOS apps. The engine
opens the original document and renders tiles with LibreOfficeKit. The Cocoa
`OpenPanePreviewController` supports page, slide, and worksheet navigation.
Hide its navigation bar to provide controls from your own AppKit interface.

The source build targets Apple Silicon and macOS 12 or later.

## Build the SDK

Use Xcode, XcodeGen, GNU Make 4, Autoconf, gperf 3.1 or later, NASM, Ninja,
and Python 3 with lxml. Start with a separate LibreOffice 26.2.7.3 source tree. The build keeps fonts and ICU and adds the
same Writer pagination, Excel pivot cache, and PDF tile changes as OpenPane's
mobile runtime.

From the OpenPane repository root:

```sh
lo_source=/absolute/path/to/libreoffice-26.2.7.3
scripts/build-macos-office-runtime.sh "$lo_source"
scripts/package-macos-sdk.sh "$lo_source" dist/macos-sdk
```

## Use it in a native project

Add `OpenPaneMacOS.xcframework` to your application target as **Embed & Sign**,
or add this checkout as a local Swift package and select the `OpenPaneMacOS`
product after staging the SDK in `dist/macos-sdk`.

Add `OpenPaneLibreOffice.app` from the SDK directory to your app's
**Frameworks** copy phase. Sign its nested code with your team's signing
identity before signing the host application for distribution. Sandboxed apps
that open user-selected files need the **User Selected File · Read Only**
entitlement.

```objc
#import <OpenPaneMacOS/OpenPaneMacOS.h>

OpenPanePreviewController *preview =
    [[OpenPanePreviewController alloc] initWithFileURL:fileURL];
if (preview) {
    window.contentViewController = preview;
}
```

From Swift, import `OpenPaneMacOS` and use
`OpenPanePreviewController(fileURL: fileURL)` in the same AppKit hierarchy.
The controller exposes `currentPart`, `partCount`, `zoomFactor`, and
`showsNavigationBar` for host controls.

For a custom viewer, `OpenPaneLibreOfficeDocument` exposes the same renderer's
page rectangles, visible sheet names, part dimensions, and tile drawing in
twips. Run document open and rendering calls off the main thread. AppKit
shutdown closes the engine automatically. Command-line clients call
`OpenPaneLibreOfficeDocument.shutdownRuntime()` before process exit.

## Run the demo

```sh
xcodebuild -project macos/OpenPaneMacOS.xcodeproj \
  -scheme OpenPaneMacDemo -configuration Release \
  -derivedDataPath dist/macos-demo \
  OPENPANE_LOK_INCLUDE="$lo_source/include" \
  OPENPANE_MACOS_RUNTIME="$PWD/dist/macos-sdk/OpenPaneLibreOffice.app" \
  CODE_SIGN_IDENTITY=- build
open dist/macos-demo/Build/Products/Release/OpenPaneMacDemo.app
```

Choose one of the four bundled sample documents or open a local file using the
toolbar. The [third-party notices](../THIRD_PARTY_NOTICES.md) cover engine and
sample redistribution.
