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
  final blob = web.Blob(
    [utf8.encode('\uFEFF$text').toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = '$name.csv'
    ..click();
  web.URL.revokeObjectURL(url);
}
