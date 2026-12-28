import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/data/repo.dart';
import 'package:gtd_plus/logic/gtd_service.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/logic/unified_sync_service.dart';
import 'package:gtd_plus/ui/trash_page.dart';
import 'package:provider/provider.dart';

import 'helpers.dart';

Entity deleted(int id, String text, {EntityType type = EntityType.reference}) =>
    note(id, text, type: type)
        .copyWith(status: EntityStatus.deleted, deletedAt: id, tags: ['segredo']);

Future<GtdService> pumpTrash(
    WidgetTester tester, FakeRepository repository) async {
  final service = GtdService(
      repository: repository, notificationService: FakeNotifications());
  await service.loadAllData();
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: service,
    child: const MaterialApp(home: TrashPage()),
  ));
  await tester.pumpAndSettle();
  return service;
}

FakeRepository sample() => FakeRepository([
      note(1, 'Ativa'),
      deleted(2, 'Velha'),
      deleted(3, 'Recente'),
      deleted(4, 'Projeto GTD', type: EntityType.project),
    ]);

void expectPurged(Entity entity) {
  expect(entity.isPurged, isTrue);
  expect(entity.description, isNull);
  expect(entity.tags, isEmpty);
}

void main() {
  testWidgets('mostra só notas excluídas, a mais recente primeiro',
      (tester) async {
    await pumpTrash(tester, sample());
    expect(find.text('Ativa'), findsNothing);
    expect(find.text('Projeto GTD'), findsNothing);
    expect(tester.getTopLeft(find.text('Recente')).dy,
        lessThan(tester.getTopLeft(find.text('Velha')).dy));
  });

  testWidgets('restaurar devolve a nota inteira para a lista', (tester) async {
    final repository = sample();
    final original = repository.items[3]!;
    final service = await pumpTrash(tester, repository);
    await tester.tap(find.byTooltip('Restaurar').first);
    await tester.pumpAndSettle();

    final restored = repository.items[3]!;
    expect(restored.status, EntityStatus.active);
    expect(restored.deletedAt, isNull);
    expect(restored.description, original.description);
    expect(restored.tags, original.tags);
    expect(service.getEntitiesByType(EntityType.reference).map((e) => e.id),
        containsAll([1, 3]));
    expect(find.text('Recente'), findsNothing);
  });

  testWidgets('excluir de vez pede confirmação e apaga o conteúdo',
      (tester) async {
    final repository = sample();
    await pumpTrash(tester, repository);
    await tester.tap(find.byTooltip('Excluir de vez').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repository.items[3]!.description, isNotNull);

    await tester.tap(find.byTooltip('Excluir de vez').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Excluir de vez'));
    await tester.pumpAndSettle();
    expectPurged(repository.items[3]!);
    expect(find.text('Recente'), findsNothing);
    expect(find.text('Velha'), findsOneWidget);
  });

  testWidgets('esvaziar não mexe em notas ativas nem em itens GTD',
      (tester) async {
    final repository = sample();
    await pumpTrash(tester, repository);
    await tester.tap(find.text('Esvaziar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 notas serão excluídas'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Excluir de vez'));
    await tester.pumpAndSettle();

    expectPurged(repository.items[2]!);
    expectPurged(repository.items[3]!);
    expect(repository.items[1]!.status, EntityStatus.active);
    expect(repository.items[4]!.description, isNotNull);
    expect(find.text('A lixeira está vazia.'), findsOneWidget);
  });

  testWidgets('falha ao excluir avisa e mantém a nota', (tester) async {
    final repository = sample()..failWrites = true;
    await pumpTrash(tester, repository);
    await tester.tap(find.text('Esvaziar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Excluir de vez'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Não foi possível concluir'), findsOneWidget);
    expect(find.text('Recente'), findsOneWidget);
  });

  test('nota excluída de vez não volta na sincronização', () {
    final sync = UnifiedSyncService(GtdRepository(), SettingsService());
    final onPc = note(1, 'cópia ativa no PC');
    final purged = onPc.markAsDeleted().purge();
    // Passa pelo mesmo formato usado na rede e no banco
    final received = Entity.fromMap(purged.toMap());
    for (final merged in [
      sync.mergeEntities([onPc], [received]),
      sync.mergeEntities([received], [onPc]),
    ]) {
      expectPurged(merged.single);
    }
  });
}
