import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/models.dart';
import '../logic/gtd_service.dart';
import 'calendar_settings_dialog.dart';

void startClarifyFlow(BuildContext context, Entity item) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(item.title),
      content: const Text('Isto exige alguma ação?'),
      actions: [
        TextButton(
          child: const Text('Não'),
          onPressed: () {
            Navigator.pop(ctx);
            _showNonActionableOptions(context, item);
          },
        ),
        TextButton(
          child: const Text('Sim'),
          onPressed: () {
            Navigator.pop(ctx);
            _showIsProjectDialog(context, item);
          },
        ),
      ],
    ),
  );
}

void _showNonActionableOptions(BuildContext context, Entity item) {
  final service = context.read<GtdService>();
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('O que fazer com isto?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Lixo'),
            onTap: () {
              service.deleteEntity(item.id);
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            title: const Text('Algum dia / Talvez'),
            onTap: () {
              service.updateEntity(item.copyWith(type: EntityType.someday));
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            title: const Text('Referência'),
            onTap: () {
              service.updateEntity(item.copyWith(type: EntityType.reference));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    ),
  );
}

void _showIsProjectDialog(BuildContext context, Entity item) {
  final service = context.read<GtdService>();
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Qual o próximo passo?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
           ListTile(
            title: const Text('Agendar no Calendário'),
            onTap: () async {
              Navigator.pop(ctx);
              final updatedItem = await showDialog<Entity>(
                context: context,
                builder: (context) => CalendarSettingsDialog(
                  item: item.copyWith(type: EntityType.calendar),
                ),
              );
              if (updatedItem != null) {
                service.updateEntity(updatedItem);
              }
            },
          ),
          ListTile(
            title: const Text('É uma Próxima Ação'),
            onTap: () {
              service.updateEntity(item.copyWith(type: EntityType.nextAction));
              Navigator.pop(ctx);
            },
          ),
          ListTile(
            title: const Text('É um Projeto'),
            onTap: () {
              service.updateEntity(item.copyWith(type: EntityType.project));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    ),
  );
}

