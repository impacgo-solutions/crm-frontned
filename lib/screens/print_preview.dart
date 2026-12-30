import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../models/module.dart';
import 'common.dart';

/// Printable summary of one record. "Print" opens the browser dialog, which
/// can also save a PDF.
Future<void> showPrintPreview(BuildContext context, WidgetRef ref, ModuleDef m, Rec r) {
  final rows = [
    for (final f in m.fields.skip(1))
      if (f.key != 'internal' && display(ref, f, r[f.key]).isNotEmpty) (f.label, display(ref, f, r[f.key])),
  ];
  final title = '${r[m.titleKey]}';
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Print preview'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          // Paper stays white in dark mode too.
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(28),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.black87),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('IMPACGO', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                const SizedBox(height: 12),
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                Text(m.singular),
                const Divider(height: 24, color: Colors.black26),
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 150, child: Text(label, style: const TextStyle(color: Colors.black54))),
                      Expanded(child: Text(value)),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
        ElevatedButton.icon(onPressed: () => _print(title, m.singular, rows), icon: const Icon(Icons.print_outlined, size: 18), label: const Text('Print')),
      ],
    ),
  );
}

void _print(String title, String kind, List<(String, String)> rows) {
  const esc = HtmlEscape();
  final body = [for (final (l, v) in rows) '<tr><th>${esc.convert(l)}</th><td>${esc.convert(v)}</td></tr>'].join();
  final frame = web.HTMLIFrameElement()..style.display = 'none';
  frame.onload = ((web.Event _) {
    frame.contentWindow!.print();
  }).toJS;
  frame.srcdoc = '<!doctype html><meta charset="utf-8"><title>${esc.convert(title)}</title>'
          '<style>body{font-family:sans-serif;margin:32px}th{text-align:left;color:#555;font-weight:400;padding:4px 24px 4px 0;vertical-align:top}</style>'
          '<b>IMPACGO</b><h2>${esc.convert(title)}</h2><p>${esc.convert(kind)}</p><hr><table>$body</table>'
      .toJS;
  web.document.getElementById('crm-print')?.remove();
  web.document.body!.appendChild(frame..id = 'crm-print');
}
