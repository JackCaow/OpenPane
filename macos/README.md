# OpenPane for macOS

OpenPaneMacOS previews DOCX, XLSX, PPTX, and PDF in native macOS apps. The engine
opens the original document and renders tiles with LibreOfficeKit by default. The Cocoa
`OpenPanePreviewController` supports page, slide, and worksheet navigation.
Hide its navigation bar to provide controls from your own AppKit interface.
Word and PDF scroll continuously. The preview renders the visible region at
the window's backing resolution and reuses nearby tiles during scrolling.
Pinch on a trackpad to zoom around the gesture location. In PDFs with a
copyable text layer, drag to select text and use Command-C or the Copy menu.

The SDK targets Apple Silicon and macOS 12 or later.

## Install with CocoaPods

Add the versioned podspec to your macOS app's `Podfile`. Replace `MyMacApp`
with your application target name.

```ruby
platform :osx, '12.0'
use_frameworks!

target 'MyMacApp' do
  pod 'OpenPaneMacOS', :podspec => 'https://github.com/JackCaow/OpenPane/releases/download/v0.1.10/OpenPaneMacOS.podspec'
end
```

Run `pod install`, open the generated `.xcworkspace`, and set the application
target's **Architectures** to `arm64` for all configurations. CocoaPods links
and embeds `OpenPaneMacOS.xcframework`.

Add a **Run Script** build phase to the application target to copy and sign
the LibreOfficeKit runtime. Add `$(PODS_ROOT)/OpenPaneMacOS/OpenPaneLibreOffice.app`
to the phase's **Input Files** and
`$(TARGET_BUILD_DIR)/$(FRAMEWORKS_FOLDER_PATH)/OpenPaneLibreOffice.app` to its
**Output Files**. Clear **Based on dependency analysis** so the runtime is
signed with the current configuration's identity on each build.

```sh
set -eu
runtime="$SCRIPT_INPUT_FILE_0"
destination="$SCRIPT_OUTPUT_FILE_0"
mkdir -p "$destination"
/usr/bin/rsync -a --delete "$runtime/" "$destination/"
/usr/bin/codesign --force --deep --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$destination"
```

For distribution, configure the application target with your signing identity.
Sandboxed apps that open user-selected files need the **User Selected File ·
Read Only** entitlement. See [the pinned SDK release](https://github.com/JackCaow/OpenPane/releases/tag/v0.1.10)
for the binary package and source.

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

## Integrate a locally built SDK

Add `OpenPaneMacOS.xcframework` to your application target as **Embed & Sign**,
or add this checkout as a local Swift package and select the `OpenPaneMacOS`
product after staging the SDK in `dist/macos-sdk`.

Add `OpenPaneLibreOffice.app` from the SDK directory to your app's
**Frameworks** copy phase. Sign its nested code with your team's signing
identity before signing the host application for distribution. Sandboxed apps
that open user-selected files need the **User Selected File · Read Only**
entitlement.

## Show a preview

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

Starting with OpenPane 0.1.8, opt into the system PDFKit viewer with
`initWithFileURL:pdfBackend:` in Objective-C or `init(fileURL:pdfBackend:)` in Swift:

```objc
OpenPanePreviewController *preview = [[OpenPanePreviewController alloc]
    initWithFileURL:fileURL pdfBackend:OpenPanePDFBackendPDFKit];
```

In Swift, pass `pdfBackend: .pdfKit`. The original initializer defaults to
LibreOfficeKit. The backend option only applies to PDF files, and PDFKit supports
the same controller navigation and zoom API.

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
toolbar. With a PDF open, **Compare in PDFKit** opens a second window using the
public backend option. The [third-party notices](../THIRD_PARTY_NOTICES.md)
cover engine and sample redistribution.
