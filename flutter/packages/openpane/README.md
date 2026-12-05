# OpenPane for Flutter

Render local Word, Excel, PowerPoint and PDF documents with LibreOfficeKit.
The host owns the input file and can present the preview in a route or widget.

```dart
import 'package:openpane/openpane.dart';

OfficePreview(input: OfficeInput.imported(XFile('/path/to/document.docx')))
```

OpenPane supports Android 12+ and iOS 17+ on ARM64 physical devices.
The native runtime is linked and packaged at build time. Use Flutter's Swift
Package Manager integration on iOS:

```yaml
flutter:
  config:
    enable-swift-package-manager: true
```

On Android, set `minSdk = 31` or higher. In a default Flutter project, add
JitPack inside the existing `allprojects { repositories { ... } }` block in
`android/build.gradle.kts`, alongside Google and Maven Central:

```kotlin
maven {
    url = uri("https://jitpack.io")
    content { includeGroup("com.github.JackCaow.OpenPane") }
}
```

For projects that centralize repositories, put the same entry in
`dependencyResolutionManagement.repositories` in `android/settings.gradle.kts`.

See the [OpenPane repository](https://github.com/JackCaow/OpenPane) for
installation details, the native runtime sources, and third-party licenses.
