package com.openpane.demo

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.Window
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import com.openpane.preview.OfficeFormat
import com.openpane.preview.OfficePreview
import com.openpane.preview.OfficePreviewColors
import com.openpane.preview.OfficePreviewNavigation
import java.io.File
import java.io.IOException
import java.io.InputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkScheme else lightScheme) {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    OpenPaneDemo(window)
                }
            }
        }
    }
}

private val lightScheme = lightColorScheme(
    primary = Color(0xFF2459A9),
    onPrimary = Color.White,
    background = Color(0xFFF5F6F8),
    onBackground = Color(0xFF171B22),
    surface = Color.White,
    onSurface = Color(0xFF171B22),
    surfaceVariant = Color(0xFFE8EBF0),
    onSurfaceVariant = Color(0xFF4B5563),
    outline = Color(0xFF687482),
    outlineVariant = Color(0xFFD9DFE6),
)

private val darkScheme = darkColorScheme(
    primary = Color(0xFFABC9FA),
    onPrimary = Color(0xFF10284C),
    background = Color(0xFF14171D),
    onBackground = Color(0xFFE8EBF1),
    surface = Color(0xFF1D222B),
    onSurface = Color(0xFFE8EBF1),
    surfaceVariant = Color(0xFF2B323E),
    onSurfaceVariant = Color(0xFFB5BFCD),
    outline = Color(0xFF919EAF),
    outlineVariant = Color(0xFF404B5D),
)

private data class SampleFile(
    val name: String,
    val format: OfficeFormat,
    val label: Int,
    val badge: String,
    val accent: Color,
)

private val samples = listOf(
    SampleFile("Insolvency-Annual-Report.docx", OfficeFormat.WORD, R.string.word_document, "W", Color(0xFF1B56AD)),
    SampleFile("Microsoft-Sales-Dashboard.xlsx", OfficeFormat.WORKBOOK, R.string.workbook, "X", Color(0xFF146C45)),
    SampleFile("NASA-IXPE-Mission.pptx", OfficeFormat.SLIDES, R.string.slides, "P", Color(0xFFA0481E)),
    SampleFile("Insolvency-Annual-Report.pdf", OfficeFormat.PDF, R.string.pdf_document, "PDF", Color(0xFFA52D3F)),
)
private val officeMimeTypes = mapOf(
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" to OfficeFormat.WORD,
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" to OfficeFormat.WORKBOOK,
    "application/vnd.openxmlformats-officedocument.presentationml.presentation" to OfficeFormat.SLIDES,
    "application/pdf" to OfficeFormat.PDF,
)

private data class PreviewFile(val name: String, val file: File)

@Composable
private fun OpenPaneDemo(window: Window) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var preview by remember { mutableStateOf<PreviewFile?>(null) }
    var customMode by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }

    fun open(read: () -> PreviewFile) {
        importing = true
        failed = false
        scope.launch {
            try {
                preview = withContext(Dispatchers.IO) { read() }
            } catch (_: IOException) {
                failed = true
            } catch (_: SecurityException) {
                failed = true
            } finally {
                importing = false
            }
        }
    }

    val pickFile = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) open { importDocument(context, uri) }
    }

    val current = preview
    BackHandler(current != null || (customMode && !importing)) {
        if (preview != null) preview = null else customMode = false
    }
    if (current != null) {
        PreviewScreen(window, current, customMode, onClose = { preview = null })
    } else {
        Column(
            Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (customMode) {
                TextButton(onClick = { customMode = false; failed = false }, enabled = !importing) {
                    Text(stringResource(R.string.back_to_samples))
                }
            }
            Text(
                stringResource(if (customMode) R.string.custom_preview else R.string.app_name),
                style = MaterialTheme.typography.headlineMedium,
            )
            Text(
                stringResource(R.string.sample_files),
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface) {
                Column {
                    samples.forEachIndexed { index, sample ->
                        if (index > 0) HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                        SampleRow(sample, enabled = !importing) {
                            open {
                                val file = context.assets.open(sample.name).use {
                                    stageFile(context, sample.format, it)
                                }
                                PreviewFile(sample.name, file)
                            }
                        }
                    }
                }
            }
            Button(
                onClick = { pickFile.launch(officeMimeTypes.keys.toTypedArray()) },
                enabled = !importing,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(stringResource(R.string.open_document))
            }
            if (!customMode) {
                OutlinedButton(
                    onClick = { customMode = true; failed = false },
                    enabled = !importing,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(stringResource(R.string.custom_preview))
                }
            }
            if (failed) Text(stringResource(R.string.file_import_error), color = MaterialTheme.colorScheme.error)
        }
    }
}

@Composable
private fun SampleRow(sample: SampleFile, enabled: Boolean, onClick: () -> Unit) {
    val badgeColor = if (isSystemInDarkTheme()) lerp(sample.accent, Color.White, 0.55f) else sample.accent
    Row(
        Modifier.fillMaxWidth().heightIn(min = 62.dp)
            .semantics { contentDescription = sample.name }
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(36.dp).background(badgeColor.copy(alpha = 0.12f), RoundedCornerShape(8.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                sample.badge,
                modifier = Modifier.clearAndSetSemantics {},
                color = badgeColor,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
            )
        }
        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            Text(sample.name, style = MaterialTheme.typography.bodyLarge)
            Text(
                stringResource(sample.label),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Icon(
            Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun PreviewScreen(window: Window, file: PreviewFile, custom: Boolean, onClose: () -> Unit) {
    var dark by remember { mutableStateOf(true) }
    if (custom) {
        DisposableEffect(window, dark) {
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            val previousStatus = controller.isAppearanceLightStatusBars
            val previousNavigation = controller.isAppearanceLightNavigationBars
            controller.isAppearanceLightStatusBars = !dark
            controller.isAppearanceLightNavigationBars = !dark
            onDispose {
                controller.isAppearanceLightStatusBars = previousStatus
                controller.isAppearanceLightNavigationBars = previousNavigation
            }
        }
    }
    val colors = if (dark) darkPreviewColors else lightPreviewColors
    val toggleTheme = stringResource(R.string.toggle_preview_theme)
    val headerColor = if (custom) colors.surface else MaterialTheme.colorScheme.surface
    val titleColor = if (custom) colors.content else MaterialTheme.colorScheme.onSurface
    val headerButtons = ButtonDefaults.textButtonColors(
        contentColor = if (custom) colors.accent else MaterialTheme.colorScheme.primary,
    )
    Column(Modifier.fillMaxSize().background(headerColor).safeDrawingPadding()) {
        Box(Modifier.fillMaxWidth().height(54.dp)) {
            IconButton(modifier = Modifier.align(Alignment.CenterStart).padding(start = 4.dp), onClick = onClose) {
                Icon(Icons.Filled.Close, stringResource(R.string.close_preview), tint = titleColor)
            }
            Text(
                file.name,
                modifier = Modifier.align(Alignment.Center).fillMaxWidth()
                    .padding(horizontal = if (custom) 72.dp else 52.dp),
                color = titleColor,
                style = MaterialTheme.typography.titleMedium,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (custom) {
                TextButton(
                    modifier = Modifier.align(Alignment.CenterEnd)
                        .padding(end = 4.dp).semantics { contentDescription = toggleTheme },
                    colors = headerButtons,
                    onClick = { dark = !dark },
                ) {
                    Text(stringResource(if (dark) R.string.light_theme else R.string.dark_theme))
                }
            }
        }
        HorizontalDivider(color = if (custom) colors.divider else MaterialTheme.colorScheme.outlineVariant)
        val modifier = Modifier.fillMaxWidth().weight(1f)
        if (custom) {
            OfficePreview(file.file, modifier, colors = colors) { navigation ->
                CustomPreviewBottomBar(navigation, colors)
            }
        } else {
            OfficePreview(file.file, modifier)
        }
    }
}

private val darkPreviewColors = OfficePreviewColors(
    canvas = Color(0xFF10182E),
    surface = Color(0xFF1A2640),
    content = Color(0xFFF2F7FE),
    secondaryContent = Color(0xFFA9B8CB),
    accent = Color(0xFF65E3CC),
    divider = Color(0xFF3C536C),
)

private val lightPreviewColors = OfficePreviewColors(
    canvas = Color(0xFFDCECEB),
    surface = Color(0xFFF2FBFA),
    content = Color(0xFF163B44),
    secondaryContent = Color(0xFF476D75),
    accent = Color(0xFF00675E),
    divider = Color(0xFFA4C1C2),
)

@Composable
private fun CustomPreviewBottomBar(navigation: OfficePreviewNavigation, colors: OfficePreviewColors) {
    if (navigation.count == 0) return
    var jumping by remember { mutableStateOf(false) }
    val workbook = navigation.format == OfficeFormat.WORKBOOK
    val previous = stringResource(if (workbook) R.string.previous_sheet else R.string.previous_page)
    val next = stringResource(if (workbook) R.string.next_sheet else R.string.next_page)
    val current = stringResource(
        if (workbook) R.string.sheet_position else R.string.page_position,
        navigation.index + 1,
        navigation.count,
    )
    val buttonColors = ButtonDefaults.textButtonColors(
        contentColor = colors.accent,
        disabledContentColor = colors.secondaryContent,
    )
    Row(
        Modifier.fillMaxWidth().background(colors.surface).padding(horizontal = 8.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        TextButton(
            modifier = Modifier.semantics { contentDescription = previous },
            enabled = navigation.index > 0,
            colors = buttonColors,
            onClick = { navigation.goTo(navigation.index - 1) },
        ) {
            Text(stringResource(R.string.previous))
        }
        Box {
            TextButton(colors = buttonColors, onClick = { jumping = true }) {
                Text(current)
            }
            DropdownMenu(expanded = jumping, onDismissRequest = { jumping = false }) {
                for (index in 0 until navigation.count) {
                    DropdownMenuItem(
                        text = { Text(stringResource(if (workbook) R.string.go_to_sheet else R.string.go_to_page, index + 1)) },
                        onClick = {
                            jumping = false
                            navigation.goTo(index)
                        },
                    )
                }
            }
        }
        TextButton(
            modifier = Modifier.semantics { contentDescription = next },
            enabled = navigation.index < navigation.count - 1,
            colors = buttonColors,
            onClick = { navigation.goTo(navigation.index + 1) },
        ) {
            Text(stringResource(R.string.next))
        }
    }
}

private fun importDocument(context: Context, uri: Uri): PreviewFile {
    val resolver = context.contentResolver
    val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
        if (it.moveToFirst()) it.getString(0) else null
    }
    val format = name?.let(OfficeFormat::fromFilename) ?: officeMimeTypes[resolver.getType(uri)]
        ?: throw IOException("Unsupported document format")
    val stream = resolver.openInputStream(uri) ?: throw IOException("The file provider returned no document")
    return PreviewFile(name ?: "Document.${format.extension}", stream.use { stageFile(context, format, it) })
}

private fun stageFile(context: Context, format: OfficeFormat, input: InputStream): File {
    val destination = File.createTempFile("openpane-", ".${format.extension}", context.cacheDir)
    try {
        destination.outputStream().buffered().use { output ->
            val buffer = ByteArray(32 * 1024)
            var written = 0L
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                written += count
                if (written > 25L * 1024 * 1024) throw IOException("Document exceeds the preview size limit")
                output.write(buffer, 0, count)
            }
            if (written == 0L) throw IOException("The file is empty")
        }
        return destination
    } catch (error: IOException) {
        destination.delete()
        throw error
    }
}
