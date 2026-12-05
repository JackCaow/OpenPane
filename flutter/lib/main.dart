import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'office_engine.dart';
import 'office_input.dart';
import 'office_preview.dart';

void main() => runApp(const OpenPaneDemo());

class OpenPaneDemo extends StatelessWidget {
  const OpenPaneDemo({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OpenPane',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2459A9),
        ).copyWith(surface: Colors.white, onSurface: const Color(0xFF171B22)),
        scaffoldBackgroundColor: const Color(0xFFF5F6F8),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFABC9FA),
          brightness: Brightness.dark,
        ),
      ),
      home: const SampleList(),
    );
  }
}

class SampleList extends StatelessWidget {
  const SampleList({super.key, this.custom = false});

  final bool custom;

  static const _samples = [
    (
      name: 'Insolvency-Annual-Report.docx',
      format: OfficeFormat.word,
      badge: 'W',
      color: Color(0xFF1B56AD),
    ),
    (
      name: 'Microsoft-Sales-Dashboard.xlsx',
      format: OfficeFormat.workbook,
      badge: 'X',
      color: Color(0xFF146C45),
    ),
    (
      name: 'NASA-IXPE-Mission.pptx',
      format: OfficeFormat.slides,
      badge: 'P',
      color: Color(0xFFA0481E),
    ),
    (
      name: 'Insolvency-Annual-Report.pdf',
      format: OfficeFormat.pdf,
      badge: 'PDF',
      color: Color(0xFFA52D3F),
    ),
  ];
  static const _fileTypes = XTypeGroup(
    label: 'Office and PDF documents',
    extensions: ['docx', 'xlsx', 'pptx', 'pdf'],
    mimeTypes: [
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/pdf',
    ],
    uniformTypeIdentifiers: [
      'org.openxmlformats.wordprocessingml.document',
      'org.openxmlformats.spreadsheetml.sheet',
      'org.openxmlformats.presentationml.presentation',
      'com.adobe.pdf',
    ],
  );

  void _open(BuildContext context, OfficeInput input) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OfficePreview(input: input, custom: custom),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    try {
      final file = await openFile(acceptedTypeGroups: [_fileTypes]);
      if (file == null || !context.mounted) return;
      _open(context, OfficeInput.imported(file));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Unable to open file')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(custom ? 'Custom Preview' : 'OpenPane')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Sample Files',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, sample) in _samples.indexed) ...[
                    if (index > 0)
                      Divider(height: 1, color: colors.outlineVariant),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      leading: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sample.color.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ExcludeSemantics(
                          child: Text(
                            sample.badge,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.brightness == Brightness.dark
                                  ? Color.lerp(sample.color, Colors.white, .55)
                                  : sample.color,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      title: Text(
                        sample.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(sample.format.label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(
                        context,
                        OfficeInput.sample(sample.name, sample.format),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _pick(context),
              icon: const Icon(Icons.folder_open),
              label: const Text('Open File'),
            ),
            if (!custom)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SampleList(custom: true),
                  ),
                ),
                icon: const Icon(Icons.palette_outlined),
                label: const Text('Custom Preview'),
              ),
          ],
        ),
      ),
    );
  }
}
