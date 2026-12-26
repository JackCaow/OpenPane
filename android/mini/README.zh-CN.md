# OpenPane Mini 安卓接入指南

[下载 Mini 0.1.0 AAR](https://github.com/JackCaow/OpenPane/releases/download/mini-v0.1.0/openpane-mini-0.1.0.aar) · [发布说明与校验文件](https://github.com/JackCaow/OpenPane/releases/tag/mini-v0.1.0) · [English](README.md)

Mini 在 Android 7.0（API 24）及以上设备上离线预览 DOCX、XLSX 和 PPTX。
它用系统 Canvas 绘制页面，翻页、缩放、文件选择和 PDF 阅读由宿主应用负责。
0.1.0 的 AAR 大小为 36,700 字节，无第三方依赖、原生库和额外权限，也不需要网络或 LibreOffice 运行时。

## 1. 添加依赖

将下载的 `openpane-mini-0.1.0.aar` 放到 `app/libs/`。
如已安装 GitHub CLI 和 `shasum`，可在宿主工程根目录运行以下命令，校验全部附件后再复制。

```sh
release_dir=$(mktemp -d)
gh release download mini-v0.1.0 --repo JackCaow/OpenPane --dir "$release_dir" &&
  (cd "$release_dir" && shasum -a 256 -c SHA256SUMS) &&
  mkdir -p app/libs &&
  cp "$release_dir/openpane-mini-0.1.0.aar" app/libs/
```

确认 `minSdk` 至少为 24，在 `app/build.gradle.kts` 中添加依赖。无需配置 JitPack 或引入 Full 模块。

```kotlin
dependencies {
    implementation(files("libs/openpane-mini-0.1.0.aar"))
}
```

## 2. 绘制第一页

在工作线程调用 `firstPage(file)`，将返回的位图交给主线程显示。示例按比例缩放，位图最大为 1080 × 1600 像素。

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

## 3. 接入阅读页

- **选择文件**　`MiniDocument.supports(file.name)` 仅检查扩展名。通过系统文件选择器获得 `content://` URI 后，用 `ContentResolver` 流式复制到应用私有目录。生成临时文件名并保留正确的扩展名，复制过程中累计字节数，超过 `MiniDocument.MAX_BYTES`（25 MiB）立即停止并删除不完整的副本。
- **浏览多页**　在同一个工作线程打开、绘制和关闭文档。阅读期间复用 `MiniDocument`，仅为可见页调用 `renderPage(doc, index)`，限制位图缓存。页码从 0 开始，最后一页为 `doc.pageCount - 1`。
- **切换工作表**　`doc.getSection(index)` 对 XLSX 返回工作表名称，其他格式返回空字符串。记录每个名称第一次出现的页码，点击工作表标签时跳转到对应页。一张工作表可能分成多页。
- **退出与异常**　图片按需解码，阅读期间须保持文件可读。退出时先关闭文档，再删除临时文件。文件损坏、超限或无法读取时捕获 `IOException`，提示用户改用其他应用打开原件。分享时使用带临时只读授权的 URI。

## 支持范围和限制

| 格式 | 可预览内容 | 限制 |
| --- | --- | --- |
| DOCX | 段落、标题、常见文字样式、内嵌位图、表格、分页符 | 文字会重新排版，分页、浮动对象和嵌套表格可能与 Word 不同 |
| XLSX | 可见工作表、稀疏单元格、常见数字格式、页内合并 | 按 40 行 × 12 列分块。公式仅显示已缓存结果，缺失时显示“未缓存”。长文本可能截断，图表和透视仪表板不显示 |
| PPTX | 幻灯片顺序、基础母版和版式、形状、文字、内嵌位图 | 静态预览，部分主题、动画、SmartArt、视频和图表细节会省略 |

Mini 不执行宏、不加载外链资源。旧版 DOC、XLS、PPT 和加密文件请交给其他查看器。
复杂版式可评估 [Full SDK](../../README.md#install-and-open-a-file)。

单个文件最多 6,000 个 ZIP 条目，每项声明的解压大小上限 32 MiB，总计上限 128 MiB，
XML 累计读取上限 48 MiB。另有排版限制，包括最多 2,000 页、每个工作簿最多 100,000 个非空单元格。

## 从源码构建

安装 JDK 17 和 Android SDK Platform 34，在仓库根目录运行以下命令。

```sh
cd android
./gradlew -PminiOnly :mini:assembleRelease :mini:checkMiniSize
```

产物为 `mini/build/outputs/aar/mini-release.aar`，接入时请使文件名与 Gradle 依赖一致。
`checkMiniSize` 检查产物是否存在、是否超过 1,000,000 字节或包含 `.so`。
实际 APK 增量取决于宿主打包和代码压缩配置。可按[设备测试步骤](README.md#instrumentation-smoke-test)复测样张。
