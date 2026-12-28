import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../logic/gtd_service.dart';
import '../utils/note_text.dart';

/// Notas excluídas, que podem ser restauradas ou excluídas de vez.
class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.watch<GtdService>();
    final notes = service.deletedNotes;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lixeira'),
        actions: [
          if (notes.isNotEmpty)
            TextButton(
              onPressed: () => _purge(
                context,
                notes,
                title: 'Esvaziar a lixeira?',
                message: notes.length == 1
                    ? '1 nota será excluída de vez.'
                    : '${notes.length} notas serão excluídas de vez.',
                done: 'Lixeira esvaziada',
              ),
              child: const Text('Esvaziar'),
            ),
        ],
      ),
      body: notes.isEmpty
          ? Center(
              child: service.isLoading
                  ? const CircularProgressIndicator()
                  : const Text('A lixeira está vazia.'),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 32),
              itemCount: notes.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) => _buildTile(context, notes[index]),
            ),
    );
  }

  Widget _buildTile(BuildContext context, Entity note) {
    final text = noteDisplayText(note);
    final deletedAt = DateTime.fromMillisecondsSinceEpoch(
        note.deletedAt ?? note.lastUpdatedAt);

    return ListTile(
      title: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          'Excluída em ${DateFormat('dd/MM/yyyy HH:mm').format(deletedAt)}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.restore),
            tooltip: 'Restaurar',
            onPressed: () => _run(
              context,
              (service) => service.restoreEntity(note.id),
              done: '"$text" foi restaurada',
            ),
          ),
          IconButton(
            icon: Icon(Icons.delete_forever,
                color: Theme.of(context).colorScheme.error),
            tooltip: 'Excluir de vez',
            onPressed: () => _purge(
              context,
              [note],
              title: 'Excluir de vez?',
              message: '"$text" será excluída de vez.',
              done: '"$text" foi excluída de vez',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _purge(
    BuildContext context,
    List<Entity> notes, {
    required String title,
    required String message,
    required String done,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text('$message Isso não pode ser desfeito.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Excluir de vez'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _run(
      context,
      (service) => service.purgeEntities(notes.map((note) => note.id)),
      done: done,
    );
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function(GtdService service) action, {
    required String done,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      await action(context.read<GtdService>());
      message = done;
    } catch (e) {
      message = 'Não foi possível concluir: $e';
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
