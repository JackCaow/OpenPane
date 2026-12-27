# OpenPane Mini 安卓接入指南

[下载 Mini 0.2.0 AAR](https://github.com/JackCaow/OpenPane/releases/download/mini-v0.2.0/openpane-mini-0.2.0.aar) · [发布说明与校验文件](https://github.com/JackCaow/OpenPane/releases/tag/mini-v0.2.0) · [English](README.md)

Mini 在 Android 7.0（API 24）及以上设备上离线预览 DOCX、XLSX 和 PPTX。
它用系统 Canvas 绘制页面，翻页、缩放、文件选择和 PDF 阅读由宿主应用负责。
0.2.0 的 AAR 大小为 67,066 字节，无第三方依赖、原生库和额外权限，也不需要网络或 LibreOffice 运行时。

## 1. 添加依赖

将下载的 `openpane-mini-0.2.0.aar` 放到 `app/libs/`。
如已安装 GitHub CLI 和 `shasum`，可在宿主工程根目录运行以下命令，校验全部附件后再复制。

```sh
release_dir=$(mktemp -d)
gh release download mini-v0.2.0 --repo JackCaow/OpenPane --dir "$release_dir" &&
  (cd "$release_dir" && shasum -a 256 -c SHA256SUMS) &&
  mkdir -p app/libs &&
  cp "$release_dir/openpane-mini-0.2.0.aar" app/libs/
```

确认 `minSdk` 至少为 24，在 `app/build.gradle.kts` 中添加依赖。无需配置 JitPack 或引入 Full 模块。

```kotlin
dependencies {
    implementation(files("libs/openpane-mini-0.2.0.aar"))
}
```

### 从 0.1.0 升级

替换旧版 AAR，更新 Gradle 中的文件名，确保依赖中只保留一份 Mini。
`MiniDocument` 的公开接口保持不变。换行和图表分页会改变页码，升级后请重新生成页码索引，
并在缩略图缓存键中加入渲染器版本。表格书签建议同时保存工作表名称。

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

### 工作表导航

打开文档后，在同一个工作线程建立索引。每项记录工作表名和从 0 开始的起始页。
图表页沿用所属工作表的名称，只在名称改变时创建新标签。

```kotlin
fun sheetStarts(doc: MiniDocument): List<Pair<String, Int>> =
    (0 until doc.pageCount).mapNotNull { page ->
        val name = doc.getSection(page)
        if (name.isEmpty() || (page > 0 && name == doc.getSection(page - 1))) null
        else name to page
    }
```

## 支持范围和限制

| 格式 | 可预览内容 | 限制 |
| --- | --- | --- |
| DOCX | 多级编号、常见页眉页脚、表格列宽、位图和多边形 WMF/EMF | 重新分页，浮动定位、动态域和复杂分节可能有差异 |
| XLSX | 金额、百分比、单元格折行、部分条件高亮、页内合并、图表 | 按 40 行 × 12 列分块。超高行及跨分区合并可能裁切，公式和透视表仅使用保存的结果，不重新计算 |
| PPTX | 逐个形状解析、基础母版、表格、带绘图缓存的 SmartArt 和常见图表 | 静态预览，主题、字体、动画与复杂图形会有差异 |

基础折线、柱条、面积与饼图读取文件内的缓存序列。Excel 在所属工作表下为图表单独分页。
缺少缓存、堆积图和组合图需要完整查看器。坐标轴和图例采用近似排版。

Mini 不执行宏、不加载外链资源。旧版 DOC、XLS、PPT 和加密文件请交给其他查看器。
复杂版式可评估 [Full SDK](../../README.md#install-and-open-a-file)。

单个文件最多 6,000 个 ZIP 条目，每项声明的解压大小上限 32 MiB，总计上限 128 MiB，
XML 累计读取上限 48 MiB。另有排版限制，包括最多 2,000 页、每个工作簿最多 100,000 个非空单元格和 100,000 条合并记录。

## 从源码构建

安装 JDK 17 和 Android SDK Platform 34，在仓库根目录运行以下命令。

```sh
cd android
./gradlew -PminiOnly :mini:assembleRelease :mini:checkMiniSize
```

产物为 `mini/build/outputs/aar/mini-release.aar`，接入时请使文件名与 Gradle 依赖一致。
`checkMiniSize` 检查产物是否存在、是否超过 1,000,000 字节或包含 `.so`。
实际 APK 增量取决于宿主打包和代码压缩配置。可按[设备测试步骤](README.md#instrumentation-smoke-test)复测样张。


## 0.2.0 验证范围

Android 17 真机完成两轮 17 份公开文档的逐页绘制，覆盖 5 万处合并区域的工作簿和包含复杂形状的 28 页演示文稿。
Android 15 的 16 KiB 页大小模拟器通过 22 项测试，其中两份异常文件按预期被拒绝。
测试只覆盖这些样张，字体、分页和图表样式仍可能与桌面 Office 有差异。
