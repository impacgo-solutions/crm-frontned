import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../riverpod/providers.dart';
import 'list_screen.dart';
import 'record_form.dart';

/// Opens the create form over the module list, then lands on the new record.
class QuickCreate extends ConsumerStatefulWidget {
  const QuickCreate({super.key, required this.module});
  final String module;

  @override
  ConsumerState<QuickCreate> createState() => _QuickCreateState();
}

class _QuickCreateState extends ConsumerState<QuickCreate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final router = ref.read(routeProvider.notifier);
      final saved = await showRecordForm(context, widget.module);
      // Closed by Back or a link: the address already moved on, so leave it there.
      if (!web.window.location.hash.endsWith('/new/${widget.module}')) return;
      router.go(saved == null ? widget.module : '${widget.module}/${saved['id']}');
    });
  }

  @override
  Widget build(BuildContext context) => ListScreen(module: widget.module);
}
