import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/csv.dart';
import '../data/catalog.dart';
import '../data/modules.dart';
import '../data/rules.dart';
import '../models/module.dart';
import '../riverpod/providers.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/toast/toast_service.dart';
import 'common.dart';

// A person's rights under the Digital Personal Data Protection Act: a copy of their data, and erasure.

/// Downloads everything the CRM holds about one lead or contact, as a JSON file they can be sent.
void exportPersonalData(BuildContext context, WidgetRef ref, String module, Rec person) {
  final id = person['id'];
  final email = emailKey(person['email']);
  final m = moduleById[module]!;
  Map<String, Object?> labelled(ModuleDef def, Rec r) => {
        for (final f in def.fields)
          if (r[f.key] != null && r[f.key] != '') f.label: f.type == FieldType.link ? titleOf(ref, f.link, r[f.key]) : r[f.key],
      };
  List<Map<String, Object?>> linked(String mod, bool Function(Rec) where) => [for (final r in ref.read(recordsProvider(mod)).where(where)) labelled(moduleById[mod]!, r)];
  bool mine(Rec r) => r['contactId'] == id || r['leadId'] == id;
  final data = {
    'exported': DateTime.now(),
    'type': m.singular,
    'details': labelled(m, person),
    'notes': [for (final n in ref.read(recordsProvider('notes')).where((n) => n['parent'] == id)) {'date': n['date'], 'note': n['name']}],
    'tasks': linked('tasks', mine),
    'calls': linked('calls', mine),
    'meetings': linked('meetings', mine),
    'deals': linked('opportunities', (o) => o['contactId'] == id),
    'cases': linked('cases', (c) => c['contactId'] == id),
    'emails': [
      for (final e in ref.read(recordsProvider('emails')).where((e) => email.isNotEmpty && (emailKey(e['to']) == email || emailKey(e['from']) == email)))
        {'date': e['date'], 'from': e['from'], 'to': e['to'], 'subject': e['name']},
    ],
  };
  final json = JsonEncoder.withIndent('  ', (o) => o is DateTime ? o.toIso8601String() : '$o').convert(data);
  final safe = '${person['name']}'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  downloadText('personal_data_$safe.json', json, 'application/json');
  ToastService.success(context, 'Downloaded everything held about ${person['name']}.');
}

/// Erases a person's details after a confirmation. Deals, cases and activities stay for the business record.
Future<bool> erasePersonalDataFlow(BuildContext context, WidgetRef ref, String module, Rec person) async {
  final ok = await confirmDestructive(
    context,
    title: 'Erase ${person['name']}\'s personal data?',
    message: 'Name, email, phone, address, job title and consent are removed here, in the history and in emails. '
        'Deals, cases and activities stay, without their details. This cannot be undone.',
    confirmLabel: 'Erase',
  );
  if (!ok || !context.mounted) return false;
  await ref.read(crmStoreProvider.notifier).erasePersonalData(module, person);
  if (context.mounted) ToastService.success(context, 'Personal data erased. The record is now "$erasedName".');
  return true;
}
