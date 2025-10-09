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
    _isLoading = true;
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
    final updatedEntity = entity.copyWith(lastUpdatedAt: DateTime.now().millisecondsSinceEpoch);
    await _repository.update(updatedEntity);
    _notificationService.scheduleNotification(updatedEntity);
    await loadAllData();
    _triggerAutoSync();
  }
  
  // NOVO: Soft delete - marca como deletado sem remover fisicamente
  Future<void> deleteEntity(int id) async {
    final entity = _entities.firstWhere((e) => e.id == id, orElse: () => Entity.newItem(title: '', type: EntityType.inbox));
    if(entity.title.isNotEmpty){
       _notificationService.cancelNotifications(entity);
       // Marca como deletado em vez de excluir
       final deletedEntity = entity.markAsDeleted();
       await _repository.update(deletedEntity);
       await loadAllData();
       _triggerAutoSync();
    }
  }

  // NOVO: Exclusão permanente (apenas para limpeza)
  Future<void> permanentlyDeleteEntity(int id) async {
    await _repository.delete(id);
    await loadAllData();
    _triggerAutoSync();
  }

  // NOVO: Restaurar entidade deletada
  Future<void> restoreEntity(int id) async {
    final entity = _entities.firstWhere((e) => e.id == id, orElse: () => Entity.newItem(title: '', type: EntityType.inbox));
    if(entity.title.isNotEmpty && entity.isDeleted){
       final restoredEntity = entity.restore();
       await _repository.update(restoredEntity);
       await loadAllData();
       _triggerAutoSync();
    }
  }

  void _triggerAutoSync() async {
    if (_syncService != null && await _syncService!.getAutoSyncOnSave()) {
      _syncService!.performSync();
    }
  }
  
  /// Força uma atualização da UI - útil para debugging
  void forceNotifyListeners() {
    print('🔄 GTD_SERVICE: Forçando notificação de listeners...');
    notifyListeners();
  }
}

