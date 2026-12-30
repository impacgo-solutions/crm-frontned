import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

String _cell(String v) {
  // Guard against spreadsheet formula injection.
  var s = v.isNotEmpty && '=+-@'.contains(v[0]) && num.tryParse(v) == null ? "'$v" : v;
  if (s.contains(RegExp('[,"\r\n]'))) s = '"${s.replaceAll('"', '""')}"';
  return s;
}

void downloadCsv(String name, List<String> headers, List<List<String>> rows) {
  final text = [headers, ...rows].map((r) => r.map(_cell).join(',')).join('\r\n');
  downloadText('$name.csv', '\uFEFF$text', 'text/csv;charset=utf-8');
}

/// Saves [text] as a file called [fileName] in the browser's downloads.
void downloadText(String fileName, String text, String type) {
  final blob = web.Blob([utf8.encode(text).toJS].toJS, web.BlobPropertyBag(type: type));
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..click();
  web.URL.revokeObjectURL(url);
}
