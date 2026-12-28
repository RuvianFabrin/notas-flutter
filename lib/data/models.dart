import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

// Enum para tipos de entidade
enum EntityType { 
  inbox,          // 0 - Captura
  nextAction,     // 1 - Próximas ações
  project,        // 2 - Projetos  
  projectItem,    // 3 - Itens de projeto
  waiting,        // 4 - Aguardando
  someday,        // 5 - Algum dia/Talvez
  reference,      // 6 - Referências
  calendar        // 7 - Calendário
}

// Enum para status
enum EntityStatus { 
  active,    // 0 - Ativo
  done,      // 1 - Concluído
  archived,  // 2 - Arquivado
  deleted    // 3 - Deletado (soft delete)
}

// NOVO: Enum para Recorrência
enum RecurrenceType {
  none,    // 0
  daily,   // 1
  weekly,  // 2
  monthly, // 3
  yearly,  // 4
}


// Função para gerar ID baseado em data/hora
int generateId() {
  final now = DateTime.now();
  final year = now.year.toString();
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  final hour = now.hour.toString().padLeft(2, '0');
  final minute = now.minute.toString().padLeft(2, '0');
  final second = now.second.toString().padLeft(2, '0');
  final millisecond = now.millisecond.toString().padLeft(3, '0');
  
  return int.parse('$year$month$day$hour$minute$second$millisecond');
}

// Função para gerar timestamp
int generateTimestamp() {
  return DateTime.now().millisecondsSinceEpoch;
}

@immutable
class Entity {
  final int id;
  final String title;
  final String? description;
  final EntityType type;
  final EntityStatus status;
  final int createdAt;
  final int lastUpdatedAt;
  final DateTime? dueDate;
  final int? parentId;  // Para itens de projeto
  final RecurrenceType recurrence;
  final List<Duration> reminderOffsets;
  // ALTERADO: Tipo corrigido para Set<int>
  final Set<int> weeklyRecurrenceDays;
  final List<String> tags;
  final int totalMinutesSpent;
  final int? deletedAt;  // NOVO: Timestamp de quando foi deletado (soft delete)
  final bool isPinned;   // NOVO: Se o item está fixado
  final int? highlightColor; // NOVO: Cor de destaque (valor ARGB)
  final String? passwordHash; // NOVO: Hash da senha para proteção
  final bool isProtected;    // NOVO: Se o item está protegido

  const Entity({
    required this.id,
    required this.title,
    this.description,
    required this.type,
    this.status = EntityStatus.active,
    required this.createdAt,
    required this.lastUpdatedAt,
    this.dueDate,
    this.parentId,
    this.recurrence = RecurrenceType.none,
    this.reminderOffsets = const [],
    this.weeklyRecurrenceDays = const {},
    this.tags = const [],
    this.totalMinutesSpent = 0,
    this.deletedAt,  // NOVO: Timestamp de exclusão
    this.isPinned = false,  // NOVO: Por padrão não fixado
    this.highlightColor,    // NOVO: Cor de destaque opcional
    this.passwordHash,      // NOVO: Hash da senha
    this.isProtected = false, // NOVO: Por padrão não protegido
  });

  factory Entity.newItem({
    required String title, 
    String? description, 
    required EntityType type,
    int? parentId
  }) {
    final now = generateTimestamp();
    return Entity(
      id: generateId(),
      title: title,
      description: description,
      type: type,
      createdAt: now,
      lastUpdatedAt: now,
      parentId: parentId,
    );
  }

  Entity copyWith({
    int? id,
    String? title,
    String? description,
    EntityType? type,
    EntityStatus? status,
    int? createdAt,
    int? lastUpdatedAt,
    DateTime? dueDate,
    bool clearDueDate = false,
    int? parentId,
    RecurrenceType? recurrence,
    List<Duration>? reminderOffsets,
    Set<int>? weeklyRecurrenceDays,
    List<String>? tags,
    int? totalMinutesSpent,
    int? deletedAt,  // NOVO: Para soft delete
    bool clearDeletedAt = false,
    bool? isPinned,   // NOVO: Fixação
    int? highlightColor, // NOVO: Cor de destaque
    bool clearHighlightColor = false, // NOVO: Para remover cor
    String? passwordHash, // NOVO: Hash da senha
    bool? isProtected,    // NOVO: Proteção
  }) {
    return Entity(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      type: type ?? this.type,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      lastUpdatedAt: lastUpdatedAt ?? generateTimestamp(),
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      parentId: parentId ?? this.parentId,
      recurrence: recurrence ?? this.recurrence,
      reminderOffsets: reminderOffsets ?? this.reminderOffsets,
      weeklyRecurrenceDays: weeklyRecurrenceDays ?? this.weeklyRecurrenceDays,
      tags: tags ?? this.tags,
      totalMinutesSpent: totalMinutesSpent ?? this.totalMinutesSpent,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),  // NOVO: Para soft delete
      isPinned: isPinned ?? this.isPinned,     // NOVO: Fixação
      highlightColor: clearHighlightColor ? null : (highlightColor ?? this.highlightColor), // NOVO: Cor
      passwordHash: passwordHash ?? this.passwordHash, // NOVO: Senha
      isProtected: isProtected ?? this.isProtected,   // NOVO: Proteção
    );
  }

  // NOVO: Métodos para soft delete
  Entity markAsDeleted() {
    return copyWith(
      status: EntityStatus.deleted,
      deletedAt: generateTimestamp(),
    );
  }

  Entity restore() {
    return copyWith(
      status: EntityStatus.active,
      clearDeletedAt: true,
    );
  }

  /// Apaga todo o conteúdo e deixa só uma marca vazia de exclusão.
  /// Sem essa marca, a sincronização traria a nota de volta do outro aparelho.
  Entity purge() {
    return Entity(
      id: id,
      title: '',
      type: type,
      status: EntityStatus.deleted,
      createdAt: createdAt,
      lastUpdatedAt: generateTimestamp(),
      deletedAt: deletedAt ?? generateTimestamp(),
    );
  }

  bool get isDeleted => status == EntityStatus.deleted;

  /// Excluída de vez: restou só a marca, que não deve aparecer na lixeira.
  bool get isPurged =>
      isDeleted && title.isEmpty && (description == null || description!.isEmpty);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'type': type.index,
      'status': status.index,
      'createdAt': createdAt,
      'lastUpdatedAt': lastUpdatedAt,
      'dueDate': dueDate?.toIso8601String(),
      'parentId': parentId,
      'recurrence': recurrence.index,
      'reminderOffsets': jsonEncode(reminderOffsets.map((d) => d.inMinutes).toList()),
      // ALTERADO: Salva como lista de inteiros
      'weeklyRecurrenceDays': jsonEncode(weeklyRecurrenceDays.toList()),
      'tags': jsonEncode(tags),
      'totalMinutesSpent': totalMinutesSpent,
      'deletedAt': deletedAt,  // NOVO: Campo para soft delete
      'isPinned': isPinned ? 1 : 0,        // NOVO: Fixação (boolean como int)
      'highlightColor': highlightColor,    // NOVO: Cor de destaque
      'passwordHash': passwordHash,        // NOVO: Hash da senha
      'isProtected': isProtected ? 1 : 0,  // NOVO: Proteção (boolean como int)
    };
  }

  factory Entity.fromMap(Map<String, dynamic> map) {
    return Entity(
      id: map['id'],
      title: map['title'],
      description: map['description'],
      type: EntityType.values[map['type']],
      status: EntityStatus.values[map['status'] ?? 0],
      createdAt: map['createdAt'],
      lastUpdatedAt: map['lastUpdatedAt'],
      dueDate: map['dueDate'] != null ? DateTime.tryParse(map['dueDate']) : null,
      parentId: map['parentId'],
      recurrence: RecurrenceType.values[map['recurrence'] ?? 0],
      reminderOffsets: map['reminderOffsets'] != null 
        ? (jsonDecode(map['reminderOffsets']) as List).map((mins) => Duration(minutes: mins as int)).toList()
        : [],
      // ALTERADO: Lê como lista de inteiros e converte para Set
      weeklyRecurrenceDays: map['weeklyRecurrenceDays'] != null
        ? (jsonDecode(map['weeklyRecurrenceDays']) as List).cast<int>().toSet()
        : {},
      tags: map['tags'] != null 
        ? (jsonDecode(map['tags']) as List).cast<String>()
        : [],
      totalMinutesSpent: map['totalMinutesSpent'] ?? 0,
      deletedAt: map['deletedAt'],  // NOVO: Campo para soft delete
      isPinned: (map['isPinned'] ?? 0) == 1,  // NOVO: Converte int para boolean
      highlightColor: map['highlightColor'],  // NOVO: Cor de destaque
      passwordHash: map['passwordHash'],      // NOVO: Hash da senha
      isProtected: (map['isProtected'] ?? 0) == 1, // NOVO: Proteção
    );
  }

  bool get isProject => type == EntityType.project;
  bool get isProjectItem => type == EntityType.projectItem;
}

