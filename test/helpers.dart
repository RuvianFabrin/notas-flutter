import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/interfaces.dart';
import 'package:gtd_plus/data/models.dart';

class FakeRepository implements IGtdRepository {
  FakeRepository(List<Entity> items) : items = {for (final e in items) e.id: e};
  final Map<int, Entity> items;

  /// Simula falha de gravação no banco.
  bool failWrites = false;

  /// Simula um banco lento.
  Duration writeDelay = Duration.zero;

  Future<void> _write() async {
    if (writeDelay > Duration.zero) await Future.delayed(writeDelay);
    if (failWrites) throw Exception('falha simulada');
  }

  @override
  Future<List<Entity>> getAll() async => items.values.toList();
  @override
  Future<Entity?> getById(int id) async => items[id];
  @override
  Future<Entity> create(Entity entity) async {
    await _write();
    // Como no SQLite, criar duas vezes o mesmo ID é erro.
    if (items.containsKey(entity.id)) throw Exception('UNIQUE constraint failed');
    return items[entity.id] = entity;
  }

  @override
  Future<int> update(Entity entity) async {
    await _write();
    if (!items.containsKey(entity.id)) return 0;
    items[entity.id] = entity;
    return 1;
  }

  @override
  Future<int> delete(int id) async => items.remove(id) == null ? 0 : 1;
  @override
  Future<void> clearAndInsert(List<Entity> entities) async {}
  @override
  Future<void> forceSchemaUpdate() async {}
}

class FakeNotifications implements INotificationService {
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermissions() async => true;
  @override
  Future<void> scheduleNotification(Entity entity) async {}
  @override
  Future<void> cancelNotifications(Entity entity) async {}
  @override
  Future<void> cancelAllNotifications() async {}
}

class FakeSync extends ChangeNotifier implements ISyncService {
  @override
  bool get isServerRunning => false;
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Entity note(int id, String text,
        {EntityType type = EntityType.reference, bool pinned = false, int? color}) =>
    Entity(
      id: id,
      title: '',
      description: jsonEncode([
        {'insert': '$text\n'}
      ]),
      type: type,
      createdAt: id,
      lastUpdatedAt: id,
      isPinned: pinned,
      highlightColor: color,
    );

Future<void> until(Future<bool> Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (await condition()) return;
    await Future.delayed(const Duration(milliseconds: 50));
  }
  fail('A condição não aconteceu a tempo.');
}
