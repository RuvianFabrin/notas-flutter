import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../data/models.dart';
import '../logic/gtd_service.dart';
import 'calendar_settings_dialog.dart';
// NOVO: Importação que faltava
import 'unified_editor.dart';

// Enum para controlar o modo de visualização
enum CalendarView { agenda, list }

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  CalendarView _viewMode = CalendarView.agenda;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  SortOption _sortOption = SortOption.date;
  bool _isAscending = true;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }
  
  Color _getColorForGroup(String groupKey) {
    switch (groupKey) {
      case 'Hoje':
        return Colors.blue.shade700;
      case 'Amanhã':
        return Colors.green.shade700;
      case 'Passado':
        return Colors.red.shade800;
      case 'Esta Semana':
        return Colors.orange.shade800;
      case 'Próxima Semana':
        return Colors.purple.shade600;
    }

    final colors = [
      Colors.teal.shade600,
      Colors.indigo.shade600,
      Colors.brown.shade600,
      Colors.pink.shade400,
      Colors.cyan.shade700,
      Colors.lime.shade800,
    ];
    final index = groupKey.hashCode.abs() % colors.length;
    return colors[index];
  }


  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: SegmentedButton<CalendarView>(
            segments: const [
              ButtonSegment(value: CalendarView.agenda, label: Text('Agenda'), icon: Icon(Icons.view_agenda_outlined)),
              ButtonSegment(value: CalendarView.list, label: Text('Lista'), icon: Icon(Icons.view_list_outlined)),
            ],
            selected: {_viewMode},
            onSelectionChanged: (newSelection) {
              setState(() {
                _viewMode = newSelection.first;
              });
            },
          ),
        ),
        Expanded(
          child: _viewMode == CalendarView.agenda
              ? _buildAgendaView(context)
              : _buildListView(context),
        ),
      ],
    );
  }

  Widget _buildAgendaView(BuildContext context) {
    final service = context.watch<GtdService>();
    final itemsGrouped = service.calendarItemsGrouped;

    if (itemsGrouped.isEmpty) {
      return const Center(child: Text("Nenhum item agendado."));
    }

    final groupKeys = itemsGrouped.keys.toList();

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
      itemCount: groupKeys.length,
      itemBuilder: (context, index) {
        final groupKey = groupKeys[index];
        final itemsInGroup = itemsGrouped[groupKey]!;
        
        return Padding(
          padding: const EdgeInsets.only(bottom: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _getGroupTitle(groupKey),
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(color: _getColorForGroup(groupKey), fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ...itemsInGroup.map((item) => _buildAgendaItemCard(context, item)),
            ],
          ),
        );
      },
    );
  }

  String _getGroupTitle(String groupKey) {
    final now = DateTime.now();
    final today = DateFormat('dd/MM').format(now);
    final tomorrow = DateFormat('dd/MM').format(now.add(const Duration(days: 1)));
    if (groupKey == 'Hoje') {
      return 'Hoje - $today';
    }
    if (groupKey == 'Amanhã') {
      return 'Amanhã - $tomorrow';
    }
    return groupKey;
  }
  
  Widget _buildAgendaItemCard(BuildContext context, Entity item) {
    final service = context.read<GtdService>();
    final plainTextDescription = _getPlainText(item.description);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => UnifiedEditor(entity: item, isNewItem: false)),
          );
          if (result == true && context.mounted) {
            // Recarrega os dados se houver alteração
            await service.loadAllData();
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  InkWell(
                     onTap: () async {
                        final updatedItem = await CalendarSettingsDialog.show(context, item);
                        if (updatedItem != null && context.mounted) {
                          await service.updateEntity(updatedItem);
                        }
                      },
                      customBorder: const CircleBorder(),
                      child: const Padding(
                        padding: EdgeInsets.all(4.0),
                        child: Icon(Icons.alarm),
                      ),
                  )
                ],
              ),
              const SizedBox(height: 8),

              if (plainTextDescription.isNotEmpty) ...[
                Text(
                  plainTextDescription,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
              ],

              if (item.tags.isNotEmpty) ...[
                Wrap(
                  spacing: 6.0,
                  children: item.tags.map((tag) => Chip(
                    label: Text(tag),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  )).toList(),
                ),
                const SizedBox(height: 8),
              ],
              
              const Divider(height: 1),
              const SizedBox(height: 8),
              
              DefaultTextStyle(
                style: Theme.of(context).textTheme.bodySmall!,
                child: Column(
                  children: [
                      Row(
                        children: [
                          const Icon(Icons.calendar_today, size: 14),
                          const SizedBox(width: 6),
                          Text(item.dueDate != null ? DateFormat("'às' HH:mm").format(item.dueDate!) : 'Sem horário'),
                          if (item.recurrence != RecurrenceType.none) ...[
                              const Text(' • '),
                              const Icon(Icons.repeat, size: 14),
                              const SizedBox(width: 4),
                              if (item.recurrence == RecurrenceType.weekly) Text(_getWeeklyRecurrenceDays(item.weeklyRecurrenceDays)),
                              if (item.recurrence != RecurrenceType.weekly) Text(_getRecurrenceLabel(item.recurrence)),
                          ],
                        ],
                      ),
                      if(item.reminderOffsets.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                             const Icon(Icons.notifications_active_outlined, size: 14),
                             const SizedBox(width: 6),
                             Expanded(child: Text(item.reminderOffsets.map(_formatDuration).join(', '))),
                          ],
                        )
                      ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Atualizado: ${DateFormat('dd/MM/yy HH:mm').format(DateTime.fromMillisecondsSinceEpoch(item.lastUpdatedAt))}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListView(BuildContext context) {
    final service = context.watch<GtdService>();
    final items = _getFilteredAndSortedItems(service.calendarItems);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  labelText: 'Pesquisar por título, texto ou tag',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => _searchController.clear(),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SegmentedButton<SortOption>(
                    segments: const [
                      ButtonSegment(value: SortOption.date, label: Text('Data'), icon: Icon(Icons.date_range)),
                      ButtonSegment(value: SortOption.title, label: Text('Título'), icon: Icon(Icons.title)),
                    ],
                    selected: {_sortOption},
                    onSelectionChanged: (newSelection) {
                      setState(() {
                        _sortOption = newSelection.first;
                      });
                    },
                  ),
                  IconButton(
                    icon: Icon(_isAscending ? Icons.arrow_upward : Icons.arrow_downward),
                    onPressed: () {
                      setState(() {
                        _isAscending = !_isAscending;
                      });
                    },
                    tooltip: 'Inverter ordem',
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 80),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: ListTile(
                  title: Text(item.title),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.dueDate != null ? DateFormat("'às' HH:mm").format(item.dueDate!) : 'Sem horário',
                        style: const TextStyle(fontWeight: FontWeight.bold)
                      ),
                      const SizedBox(height: 8),
                      if (item.tags.isNotEmpty)
                        Wrap(
                          spacing: 6.0,
                          runSpacing: 4.0,
                          children: item.tags.map((tag) => Chip(
                            label: Text(tag),
                            labelStyle: const TextStyle(fontSize: 10),
                            padding: EdgeInsets.zero,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          )).toList(),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'Atualizado: ${DateFormat('dd/MM/yy HH:mm').format(DateTime.fromMillisecondsSinceEpoch(item.lastUpdatedAt))}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.alarm),
                    onPressed: () async {
                      final updatedItem = await CalendarSettingsDialog.show(context, item);
                      if (updatedItem != null && context.mounted) {
                        await service.updateEntity(updatedItem);
                      }
                    },
                  ),
                  onTap: () async {
                     final result = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (context) => UnifiedEditor(entity: item, isNewItem: false)),
                    );
                    if (result == true && context.mounted) {
                      await service.loadAllData();
                    }
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
  
  String _getWeeklyRecurrenceDays(Set<int> days) {
    final dayNames = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
    final sortedDays = days.toList()..sort();
    return sortedDays.map((d) => dayNames[d - 1]).join(', ');
  }

  List<Entity> _getFilteredAndSortedItems(List<Entity> allItems) {
    final filteredItems = _searchQuery.isEmpty
        ? allItems
        : allItems.where((item) {
            final titleMatch = item.title.toLowerCase().contains(_searchQuery);
            final contentMatch = _getPlainText(item.description).toLowerCase().contains(_searchQuery);
            final tagMatch = item.tags.any((tag) => tag.toLowerCase().contains(_searchQuery));
            return titleMatch || contentMatch || tagMatch;
          }).toList();

    filteredItems.sort((a, b) {
      int comparison;
      if (_sortOption == SortOption.title) {
        comparison = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      } else {
        comparison = (a.dueDate ?? DateTime(0)).compareTo(b.dueDate ?? DateTime(0));
      }
      return _isAscending ? comparison : -comparison;
    });
    return filteredItems;
  }
  
  String _getPlainText(String? description) {
    if (description == null || description.isEmpty) return '';
    try {
       final doc = quill.Document.fromJson(jsonDecode(description));
       return doc.toPlainText().trim();
    } catch(e) {
      return description.trim();
    }
  }

  // ALTERADO: A função agora aceita RecurrenceType
  String _getRecurrenceLabel(RecurrenceType type) {
    switch (type) {
      case RecurrenceType.none: return 'Não repetir';
      case RecurrenceType.daily: return 'Diariamente';
      case RecurrenceType.weekly: return 'Semanalmente';
      case RecurrenceType.monthly: return 'Mensal';
      case RecurrenceType.yearly: return 'Anual';
    }
  }

  String _formatDuration(Duration d) {
    if (d.inDays > 0) return '${d.inDays}d antes';
    if (d.inHours > 0) return '${d.inHours}h antes';
    return '${d.inMinutes}m antes';
  }
}

// NOVO: Enum para as opções de ordenação da lista
enum SortOption { title, date }

