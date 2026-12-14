import 'package:xml/xml.dart';

const _word = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

bool _enabled(XmlElement? flag) =>
    flag != null &&
    !const {'0', 'false', 'off'}.contains(flag.getAttribute('w:val'));

bool _emptyMark(XmlElement p) =>
    p.name.qualified == 'w:p' &&
    p.childElements.every(
      (element) =>
          element.name.qualified == 'w:pPr' &&
          element.childElements.every(
            (prop) => const {
              'w:rPr',
              'w:spacing',
              'w:jc',
              'w:ind',
            }.contains(prop.name.qualified),
          ),
    );

// XmlName.parts is available only in xml 7. The Flutter adapter also supports 6.
XmlName _wordName(String local) =>
    // ignore: deprecated_member_use
    XmlName(local, 'w');

void _collapseMark(XmlElement p) {
  final properties = p.getElement('w:pPr') ?? XmlElement(_wordName('pPr'));
  if (properties.parent == null) p.children.insert(0, properties);
  properties.children.removeWhere(
    (node) => node is XmlElement && node.name.qualified == 'w:spacing',
  );
  properties.children.insert(
    0,
    XmlElement(_wordName('spacing'), [
      for (final entry in const {
        'before': '0',
        'after': '0',
        'line': '1',
        'lineRule': 'exact',
      }.entries)
        XmlAttribute(_wordName(entry.key), entry.value),
    ]),
  );
}

// Writer can charge a full inherited line for an empty end mark even when
// Word explicitly excluded it from the row measurement (w:hideMark).
// Leave the author's minimum row height, real runs and objects untouched.
bool normalizeWordLayout(XmlDocument document) {
  final root = document.rootElement;
  if (root.getAttribute('xmlns:w') != _word) return false;
  final body = root.getElement('w:body');
  if (body == null) return false;
  var changed = false;
  for (final cell in body.findAllElements('w:tc')) {
    final props = cell.getElement('w:tcPr');
    if (!_enabled(props?.getElement('w:hideMark'))) continue;
    final mark = cell.childElements.lastOrNull;
    if (mark == null || !_emptyMark(mark)) continue;
    _collapseMark(mark);
    changed = true;
  }

  // Some picture-only pages consist solely of floating shapes. They have
  // no inline height to push the paragraph onto its saved page. Do not
  // promote soft breaks inside prose or duplicate an explicit page break.
  final blocks = body.childElements.toList();
  for (var i = 1; i < blocks.length; i++) {
    final p = blocks[i];
    if (p.name.qualified != 'w:p' || !_emptyMark(blocks[i - 1])) continue;
    final firstRun = p.getElement('w:r');
    if (firstRun == null) continue;
    final items = firstRun.childElements
        .where((e) => e.name.qualified != 'w:rPr')
        .toList();
    if (items.length < 2 ||
        items.first.name.qualified != 'w:lastRenderedPageBreak' ||
        items[1].localName != 'AlternateContent' ||
        items[1].findAllElements('wp:anchor').isEmpty ||
        p.findElements('w:r').any((run) => run.getElement('w:t') != null)) {
      continue;
    }
    final props = p.getElement('w:pPr');
    if (props == null || props.getElement('w:pageBreakBefore') != null) {
      continue;
    }
    props.children.insert(0, XmlElement(_wordName('pageBreakBefore')));
    changed = true;
  }

  // Empty padding after a floating end-of-document text box can create a
  // footer-only page. Never remove section breaks, text, or explicit spacing.
  var end = blocks.length;
  if (end > 0 && blocks.last.name.qualified == 'w:sectPr') end--;
  var first = end;
  while (first > 0 &&
      _emptyMark(blocks[first - 1]) &&
      blocks[first - 1].getElement('w:pPr')?.getElement('w:spacing') == null) {
    first--;
  }
  if (first > 0 &&
      first < end &&
      blocks[first - 1].name.qualified == 'w:p' &&
      blocks[first - 1].findAllElements('wp:anchor').isNotEmpty &&
      blocks[first - 1].findAllElements('w:txbxContent').isNotEmpty) {
    for (final p in blocks.getRange(first, end)) {
      _collapseMark(p);
    }
    changed = true;
  }
  return changed;
}
