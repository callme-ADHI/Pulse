import 'package:drift/drift.dart';
import '../database.dart';

/// DAO for project bugs, issues, and feature requests.
class ProjectItemDao {
  ProjectItemDao(this._db);
  final PulseDatabase _db;

  Stream<List<ProjectItem>> watchItemsForProject(String projectId) {
    return (_db.select(_db.projectItems)
          ..where((t) => t.projectId.equals(projectId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  Future<List<ProjectItem>> getItemsForProject(String projectId) {
    return (_db.select(_db.projectItems)
          ..where((t) => t.projectId.equals(projectId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  Future<void> insertItem(ProjectItemsCompanion item) async {
    await _db.into(_db.projectItems).insert(item);
  }

  Future<void> updateItem(ProjectItemsCompanion item) async {
    await (_db.update(_db.projectItems)
          ..where((t) => t.id.equals(item.id.value)))
        .write(item);
  }

  Future<void> updateStatus(String id, String status) async {
    await (_db.update(_db.projectItems)..where((t) => t.id.equals(id))).write(
      ProjectItemsCompanion(
        status: Value(status),
        resolvedAt: status == 'resolved'
            ? Value(DateTime.now())
            : const Value(null),
      ),
    );
  }

  Future<void> deleteItem(String id) async {
    await (_db.delete(_db.projectItems)..where((t) => t.id.equals(id))).go();
  }
}
