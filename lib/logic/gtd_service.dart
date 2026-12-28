import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../data/interfaces.dart';
import '../data/models.dart';
import '../data/repo.dart';

class GtdService extends ChangeNotifier {
  final IGtdRepository _repository;
  final INotificationService _notificationService;
  final ISyncService? _syncService;

  List<Entity> _entities = [];
  bool _isLoading = true;
  String? _lastError;
  
  GtdService({
    required IGtdRepository repository,
    required INotificationService notificationService,
    ISyncService? syncService,
  })  : _repository = repository,
        _notificationService = notificationService,
        _syncService = syncService;


  List<Entity> get entities => List.unmodifiable(_entities);
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;
  
  List<Entity> getEntitiesByType(EntityType type) {
    final result = _entities.where((e) => e.type == type && e.status == EntityStatus.active).toList();
    print('🔍 GTD_SERVICE: getEntitiesByType($type) - Total entities: ${_entities.length}, Type matches: ${result.length}');
    if (_entities.isNotEmpty) {
      print('🔍 GTD_SERVICE: Sample entities: ${_entities.take(3).map((e) => '${e.type}: ${e.title}').join(', ')}');
    }
    return result;
  }
  
  List<Entity> getProjectItems(int projectId) {
    return _entities.where((e) => e.parentId == projectId && e.status == EntityStatus.active).toList();
  }
  
  List<Entity> get calendarItems => _entities.where((e) => e.type == EntityType.calendar && e.status == EntityStatus.active).toList();
  Set<String> get allTags {
    final tags = <String>{};
    for (final entity in _entities) {
      tags.addAll(entity.tags);
    }
    return tags;
  }
  
  Map<String, List<Entity>> get calendarItemsGrouped {
    final Map<String, List<Entity>> grouped = {};
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    
    final items = calendarItems.where((i) => i.dueDate != null).toList();
    items.sort((a,b) => a.dueDate!.compareTo(b.dueDate!));

    for (final item in items) {
        final itemDay = DateTime(item.dueDate!.year, item.dueDate!.month, item.dueDate!.day);
        String groupKey;

        if (itemDay.isBefore(today)) {
            groupKey = 'Passado';
        } else if (itemDay == today) {
            groupKey = 'Hoje';
        } else if (itemDay == today.add(const Duration(days: 1))) {
            groupKey = 'Amanhã';
        } else if (itemDay.isBefore(today.add(const Duration(days: 7)))) {
            groupKey = 'Esta Semana';
        } else if (itemDay.isBefore(today.add(const Duration(days: 14)))) {
            groupKey = 'Próxima Semana';
        } else {
            groupKey = DateFormat.yMMMM('pt_BR').format(item.dueDate!);
        }
        
        if (grouped[groupKey] == null) {
            grouped[groupKey] = [];
        }
        grouped[groupKey]!.add(item);
    }
    return grouped;
  }

  Future<void> loadAllData() async {
    print('📊 GTD_SERVICE: Iniciando loadAllData()...');
    // Recarregar com a lista já na tela não deve escondê-la
    _isLoading = _entities.isEmpty;
    _lastError = null;
    notifyListeners();
    try {
      // Força atualização do schema antes de carregar dados
      await _repository.forceSchemaUpdate();
      
      _entities = await _repository.getAll();
      print('📊 GTD_SERVICE: Carregados ${_entities.length} entities');
      if (_entities.isNotEmpty) {
        final byType = <EntityType, int>{};
        for (final entity in _entities) {
          byType[entity.type] = (byType[entity.type] ?? 0) + 1;
        }
        print('📊 GTD_SERVICE: Entidades por tipo: $byType');
      }
    } catch (e) {
      _lastError = e.toString();
      print('❌ GTD_SERVICE: Erro em loadAllData(): $e');
    }
    _isLoading = false;
    print('📊 GTD_SERVICE: loadAllData() concluído, isLoading = $_isLoading');
    notifyListeners();
  }

  Future<void> createEntity(Entity entity) async {
    await _repository.create(entity);
    _notificationService.scheduleNotification(entity);
    await loadAllData();
    _triggerAutoSync();
  }
  
  Future<void> updateEntity(Entity entity) async {
    final updatedEntity = _stamp(entity);
    if (await _repository.update(updatedEntity) == 0) {
      // A linha não existe mais: grava de novo em vez de perder o conteúdo
      await _repository.create(updatedEntity);
    }
    _notificationService.scheduleNotification(updatedEntity);
    await loadAllData();
    _triggerAutoSync();
  }
  
  /// Marca a alteração como a mais recente. A sincronização fica com a versão
  /// de maior data, então ela precisa superar a anterior mesmo que tenha vindo
  /// de um aparelho com o relógio adiantado.
  Entity _stamp(Entity entity) {
    final previous = _findById(entity.id)?.lastUpdatedAt ?? 0;
    return entity.copyWith(
        lastUpdatedAt: max(generateTimestamp(), previous + 1));
  }

  Entity? findById(int id) => _findById(id);

  Entity? _findById(int id) {
    for (final entity in _entities) {
      if (entity.id == id) return entity;
    }
    return null;
  }

  // NOVO: Soft delete - marca como deletado sem remover fisicamente
  Future<void> deleteEntity(int id) async {
    // Notas podem não ter título, então a busca é só pelo ID.
    final entity = _findById(id);
    if (entity != null) {
       _notificationService.cancelNotifications(entity);
       // Marca como deletado em vez de excluir
       final deletedEntity = entity.markAsDeleted();
       await _repository.update(_stamp(deletedEntity));
       await loadAllData();
       _triggerAutoSync();
    }
  }

  /// Notas na lixeira, da excluída mais recentemente para a mais antiga.
  List<Entity> get deletedNotes => _entities
      .where((e) => e.type == EntityType.reference && e.isDeleted && !e.isPurged)
      .toList()
    ..sort((a, b) => (b.deletedAt ?? b.lastUpdatedAt)
        .compareTo(a.deletedAt ?? a.lastUpdatedAt));

  /// Exclui de vez itens que já estão na lixeira. Não pode ser desfeito.
  Future<void> purgeEntities(Iterable<int> ids) async {
    try {
      for (final id in ids.toList()) {
        final entity = _findById(id);
        if (entity != null && entity.isDeleted) {
          await _repository.update(_stamp(entity.purge()));
        }
      }
    } finally {
      await loadAllData();
    }
    _triggerAutoSync();
  }

  // NOVO: Restaurar entidade deletada
  Future<void> restoreEntity(int id) async {
    final entity = _findById(id);
    if (entity != null && entity.isDeleted) {
       final restoredEntity = entity.restore();
       await _repository.update(_stamp(restoredEntity));
       await loadAllData();
       _triggerAutoSync();
    }
  }

  void _triggerAutoSync() {
    _syncService?.autoSync();
  }
  
  /// Força uma atualização da UI - útil para debugging
  void forceNotifyListeners() {
    print('🔄 GTD_SERVICE: Forçando notificação de listeners...');
    notifyListeners();
  }
}

