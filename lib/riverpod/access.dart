import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Role-based interface demonstration. It only shapes the UI of this preview;
/// real permissions must be enforced by the backend.
class Role {
  const Role(this.sections, {this.write = true, this.delete = false});

  /// Sidebar labels the role may open; null means every section.
  final Set<String>? sections;
  final bool write;
  final bool delete;

  bool sees(String section) => sections?.contains(section) ?? true;
}

const roles = <String, Role>{
  'Sales Manager': Role(null, delete: true),
  'Sales Executive': Role({'Home', 'Leads', 'Deals', 'Customers', 'My work', 'Reports'}),
  'Marketing': Role({'Home', 'Leads', 'Customers', 'My work', 'Campaigns', 'Reports'}),
  'Support Agent': Role({'Home', 'Customers', 'My work', 'Customer Service'}),
  'Read only': Role({'Home', 'Leads', 'Deals', 'Customers', 'My work', 'Campaigns', 'Customer Service', 'Reports'}, write: false),
};

final roleNameProvider = StateProvider<String>((ref) => 'Sales Manager');
final roleProvider = Provider<Role>((ref) => roles[ref.watch(roleNameProvider)]!);

/// Last opened records as "module/id", newest first; shown in the search box.
final recentProvider = StateProvider<List<String>>((ref) => const []);
