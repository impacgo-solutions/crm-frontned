import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../core/theme/app_colors.dart';
import '../riverpod/access.dart';
import '../widgets/section_card.dart';
import '../widgets/toast/toast_service.dart';

class Attachment {
  const Attachment(this.name, this.bytes, {this.shared = false});
  final String name;
  final int bytes;

  /// Visible to the customer in the portal preview.
  final bool shared;
  String get size => bytes < 1024 ? '$bytes B' : (bytes < 1048576 ? '${(bytes / 1024).round()} KB' : '${(bytes / 1048576).toStringAsFixed(1)} MB');
}

/// Mock file store: record id -> file names and sizes. Contents are never read.
final attachmentsProvider = StateProvider<Map<String, List<Attachment>>>((ref) => {});

class AttachmentsCard extends ConsumerWidget {
  const AttachmentsCard({super.key, required this.recordId});
  final String recordId;

  void _set(WidgetRef ref, List<Attachment> files) => ref.read(attachmentsProvider.notifier).update((s) => {...s, recordId: files});

  void _pick(BuildContext context, WidgetRef ref) {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = true;
    input.onchange = ((web.Event _) {
      final picked = input.files!;
      if (!context.mounted) return;
      _set(ref, [
        ...ref.read(attachmentsProvider)[recordId] ?? const [],
        for (var i = 0; i < picked.length; i++) Attachment(picked.item(i)!.name, picked.item(i)!.size),
      ]);
      ToastService.success(context, '${picked.length} file(s) attached (demo only, nothing is uploaded).');
    }).toJS;
    input.click();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = ref.watch(attachmentsProvider)[recordId] ?? const [];
    final write = ref.watch(roleProvider).write;
    return SectionCard(
      title: 'Attachments (${files.length})',
      action: write ? TextButton.icon(onPressed: () => _pick(context, ref), icon: const Icon(Icons.attach_file, size: 16), label: const Text('Attach file')) : null,
      child: files.isEmpty
          ? Text('No files yet.', style: TextStyle(color: AppColors.textFaint))
          : Column(children: [
              for (final f in files)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.insert_drive_file_outlined),
                  title: Text(f.name, overflow: TextOverflow.ellipsis),
                  subtitle: Text(f.shared ? '${f.size} · shared with customer' : f.size),
                  trailing: !write
                      ? null
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: f.shared ? 'Stop sharing ${f.name}' : 'Share ${f.name} with customer',
                            icon: Icon(f.shared ? Icons.visibility : Icons.visibility_off_outlined, size: 18),
                            onPressed: () => _set(ref, [for (final o in files) o == f ? Attachment(f.name, f.bytes, shared: !f.shared) : o]),
                          ),
                          IconButton(tooltip: 'Remove ${f.name}', icon: const Icon(Icons.close, size: 18), onPressed: () => _set(ref, [...files]..remove(f))),
                        ]),
                ),
            ]),
    );
  }
}
