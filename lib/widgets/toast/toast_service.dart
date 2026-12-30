import 'package:flutter/material.dart';

import 'toast_host.dart';

/// Same surface as the HRMS ToastService, without the HTTP error mapping.
class ToastService {
  static void success(BuildContext context, String m) => ToastController.instance.show(m, ToastKind.success);

  /// A confirmation with an Undo button: [undo] runs if it is pressed before the message goes.
  static void undoable(BuildContext context, String m, VoidCallback undo) => ToastController.instance.show(m, ToastKind.success, action: 'Undo', onAction: undo);
  static void error(BuildContext context, String m) => ToastController.instance.show(m, ToastKind.error);
  static void warning(BuildContext context, String m) => ToastController.instance.show(m, ToastKind.warning);
  static void info(BuildContext context, String m) => ToastController.instance.show(m, ToastKind.info);
  static void show(BuildContext context, String m) => info(context, m);
}
