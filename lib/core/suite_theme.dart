import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Light or dark for the whole Impacgo suite: the same `impacgo_theme` cookie the portal and the other apps use
/// (impacgo_ui's IdsSuiteTheme). Switching it here switches it in every app open in this browser, and the CRM follows a
/// switch made in another app within a second.
class SuiteTheme {
  SuiteTheme._();

  static const cookie = 'impacgo_theme';

  static String? _read() {
    for (final part in web.document.cookie.split(';')) {
      final i = part.indexOf('=');
      if (i > 0 && part.substring(0, i).trim() == cookie) return Uri.decodeComponent(part.substring(i + 1).trim());
    }
    return null;
  }

  /// True dark, false light, null when nobody has chosen yet.
  static bool? get saved {
    final v = _read();
    return v == 'dark' ? true : (v == 'light' ? false : null);
  }

  static void save(bool dark) {
    final host = web.window.location.hostname;
    final domain = host.endsWith('impacgo.com') ? '; Domain=.impacgo.com' : '';
    final secure = web.window.location.protocol == 'https:' ? '; Secure' : '';
    web.document.cookie = '$cookie=${dark ? 'dark' : 'light'}; Path=/; Max-Age=31536000; SameSite=Lax$domain$secure';
  }

  /// Calls [apply] whenever the suite's choice differs from [isDark]. Returns a function that stops listening.
  static VoidCallback listen({required bool Function() isDark, required void Function(bool dark) apply}) {
    void check() {
      final s = saved;
      if (s != null && s != isDark()) apply(s);
    }

    final timer = Timer.periodic(const Duration(seconds: 1), (_) => check());
    final life = AppLifecycleListener(onResume: check, onShow: check);
    return () {
      timer.cancel();
      life.dispose();
    };
  }
}
