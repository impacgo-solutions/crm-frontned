import 'package:flutter/material.dart';

/// One CRM record. `id` is always present; links hold the other record's id.
typedef Rec = Map<String, Object?>;

enum FieldType { text, email, phone, url, number, money, percent, date, dateTime, choice, toggle, multiline, link }

class FieldDef {
  const FieldDef(this.key, this.label, this.type,
      {this.options = const [], this.required = false, this.link, this.list = false, this.filter = false});

  final String key;
  final String label;
  final FieldType type;
  final List<String> options;
  final bool required;

  /// Target module id when [type] is [FieldType.link].
  final String? link;

  /// Shown as a table column / offered as a filter.
  final bool list;
  final bool filter;
}

class ModuleDef {
  const ModuleDef({
    required this.id,
    required this.label,
    required this.singular,
    required this.icon,
    required this.group,
    required this.help,
    required this.fields,
    this.statusField,
    this.nav = true,
  });

  final String id;
  final String label;
  final String singular;
  final IconData icon;
  final String group;
  final String help;
  final List<FieldDef> fields;

  /// Choice field that drives the Kanban board; null means table only.
  final String? statusField;
  final bool nav;

  FieldDef? field(String key) {
    for (final f in fields) {
      if (f.key == key) return f;
    }
    return null;
  }

  String get titleKey => fields.first.key;
}
