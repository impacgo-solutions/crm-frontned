import '../models/module.dart';
import 'mock_data.dart';

/// The only data boundary the UI knows about. Replace [MockCrmService] with an
/// HTTP implementation when the backend exists.
abstract class CrmService {
  Future<Map<String, List<Rec>>> loadAll();
  Future<Rec> save(String module, Rec record);
  Future<void> delete(String module, Set<String> ids);
}

class MockCrmService implements CrmService {
  int _next = 1000;

  @override
  Future<Map<String, List<Rec>>> loadAll() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return buildMockData();
  }

  @override
  Future<Rec> save(String module, Rec record) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return record['id'] != null ? record : {...record, 'id': '$module-${_next++}', 'createdAt': DateTime.now()};
  }

  @override
  Future<void> delete(String module, Set<String> ids) => Future<void>.delayed(const Duration(milliseconds: 150));
}
