import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/theme/app_theme.dart';
import 'riverpod/providers.dart';
import 'shell/app_shell.dart';
import 'widgets/toast/toast_host.dart';

void main() {
  // The app owns the URL hash (see RouteNotifier).
  setUrlStrategy(null);
  runApp(const ProviderScope(child: CrmApp()));
  // Keeps the DOM accessibility tree on, for screen readers and browser tests.
  SemanticsBinding.instance.ensureSemantics();
}

class CrmApp extends ConsumerWidget {
  const CrmApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(darkProvider);
    // Colours are read from AppColors while building, so a theme switch rebuilds every widget in place. Open filters,
    // half-typed forms and the scroll position stay as they were.
    ref.listen(darkProvider, (_, _) {
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
    return MaterialApp(
      title: 'Impacgo CRM',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.current,
      builder: (context, child) => ToastHost(child: child!),
      home: const AppShell(),
    );
  }
}
