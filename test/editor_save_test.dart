import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/logic/gtd_service.dart';
import 'package:gtd_plus/logic/image_service.dart';
import 'package:gtd_plus/ui/unified_editor.dart';
import 'package:provider/provider.dart';

import 'helpers.dart';

Future<GtdService> openEditor(WidgetTester tester, FakeRepository repository,
    {Entity? existing}) async {
  final service = GtdService(
      repository: repository, notificationService: FakeNotifications());
  await service.loadAllData();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: service),
      Provider.value(value: ImageService()),
    ],
    child: MaterialApp(
      localizationsDelegates: quill.FlutterQuillLocalizations.localizationsDelegates,
      home: Builder(
        builder: (context) => TextButton(
          child: const Text('abrir'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => UnifiedEditor(
              entity: existing ??
                  Entity.newItem(title: '', type: EntityType.reference),
              isNewItem: existing == null,
            ),
          )),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return service;
}

void type(WidgetTester tester, String text) {
  final state = tester.state(find.byType(UnifiedEditor)) as dynamic;
  final controller = state.quillController as quill.QuillController;
  final end = controller.document.length - 1;
  controller.replaceText(
      end, 0, text, TextSelection.collapsed(offset: end + text.length));
}

Future<void> waitAutoSave(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400)); // detecta a mudança
  await tester.pump(const Duration(seconds: 3)); // salvamento automático
  await tester.pump();
}

Future<void> goBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

/// Fecha a tela e deixa terminarem os timers do editor.
Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

String textOf(Entity entity) => quill.Document.fromJson(jsonDecode(entity.description!) as List)
        .toPlainText()
        .trim();

void main() {
  testWidgets('continuar escrevendo em nota nova salva tudo', (tester) async {
    final repository = FakeRepository([]);
    await openEditor(tester, repository);
    for (final part in ['um', ' dois', ' três']) {
      type(tester, part);
      await waitAutoSave(tester);
    }
    expect(repository.items, hasLength(1));
    expect(textOf(repository.items.values.single), 'um dois três');
    expect(find.byIcon(Icons.check), findsOneWidget);
    await close(tester);
  });

  testWidgets('voltar logo após digitar salva e fecha', (tester) async {
    final repository = FakeRepository([]);
    await openEditor(tester, repository);
    type(tester, 'rápido');
    await goBack(tester);
    expect(find.byType(UnifiedEditor), findsNothing);
    expect(textOf(repository.items.values.single), 'rápido');
    await close(tester);
  });

  testWidgets('texto digitado durante um salvamento lento não se perde',
      (tester) async {
    final repository = FakeRepository([])
      ..writeDelay = const Duration(milliseconds: 500);
    await openEditor(tester, repository);
    type(tester, 'antes');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 2100)); // começa a gravar
    type(tester, ' durante');
    await goBack(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(textOf(repository.items.values.single), 'antes durante');
    await close(tester);
  });

  testWidgets('sair do app salva na hora', (tester) async {
    final repository = FakeRepository([]);
    await openEditor(tester, repository);
    type(tester, 'app fechado');
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.idle();
    expect(repository.items, hasLength(1));
    expect(textOf(repository.items.values.single), 'app fechado');
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await close(tester);
  });

  testWidgets('tela removida sem voltar ainda salva', (tester) async {
    final repository = FakeRepository([]);
    await openEditor(tester, repository);
    type(tester, 'removida');
    await close(tester);
    expect(textOf(repository.items.values.single), 'removida');
  });

  testWidgets('falha ao salvar avisa e tenta de novo', (tester) async {
    final repository = FakeRepository([])..failWrites = true;
    await openEditor(tester, repository);
    type(tester, 'importante');
    await waitAutoSave(tester);
    expect(repository.items, isEmpty);
    expect(find.textContaining('Não foi possível salvar'), findsOneWidget);

    repository.failWrites = false;
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(textOf(repository.items.values.single), 'importante');
    await close(tester);
  });

  testWidgets('voltar com falha não descarta o texto sem perguntar',
      (tester) async {
    final repository = FakeRepository([])..failWrites = true;
    await openEditor(tester, repository);
    type(tester, 'importante');
    await goBack(tester);
    expect(find.byType(UnifiedEditor), findsOneWidget);
    await tester.tap(find.text('Continuar editando'));
    await tester.pump(const Duration(seconds: 1));

    repository.failWrites = false;
    await goBack(tester);
    expect(find.byType(UnifiedEditor), findsNothing);
    expect(textOf(repository.items.values.single), 'importante');
    await close(tester);
  });

  testWidgets('abrir e fechar sem mudar nada não grava', (tester) async {
    final existing = note(7, 'original');
    final repository = FakeRepository([existing]);
    await openEditor(tester, repository, existing: existing);
    await waitAutoSave(tester);
    await goBack(tester);
    expect(identical(repository.items[7], existing), isTrue);
    await close(tester);

    final empty = FakeRepository([]);
    await openEditor(tester, empty);
    await waitAutoSave(tester);
    await goBack(tester);
    expect(empty.items, isEmpty);
    await close(tester);
  });

  testWidgets('digitar sem parar também salva', (tester) async {
    final repository = FakeRepository([]);
    await openEditor(tester, repository);
    for (var i = 0; i < 60; i++) {
      type(tester, 'a');
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(repository.items, hasLength(1));
    await close(tester);
    expect(textOf(repository.items.values.single), 'a' * 60);
  });

  testWidgets('nota aberta recebe o que veio da sincronização', (tester) async {
    final existing = note(7, 'original');
    final repository = FakeRepository([existing]);
    final service = await openEditor(tester, repository, existing: existing);

    repository.items[7] = note(7, 'original e celular', pinned: true);
    await service.loadAllData();
    await tester.pump();
    type(tester, ' e PC');
    await waitAutoSave(tester);
    expect(textOf(repository.items[7]!), 'original e celular e PC');
    expect(repository.items[7]!.isPinned, isTrue);
    await close(tester);
  });

  testWidgets('sincronizar não apaga o que está sendo digitado',
      (tester) async {
    final existing = note(7, 'original');
    final repository = FakeRepository([existing]);
    final service = await openEditor(tester, repository, existing: existing);
    type(tester, ' digitando');
    repository.items[7] = note(7, 'do celular', pinned: true);
    await service.loadAllData();
    await waitAutoSave(tester);
    expect(textOf(repository.items[7]!), 'original digitando');
    expect(repository.items[7]!.isPinned, isTrue);

    // A versão recebida fica guardada, uma vez só
    type(tester, ' mais');
    await waitAutoSave(tester);
    expect(textOf(repository.items[7]!), 'original digitando mais');
    final copies = repository.items.values.where((e) => e.id != 7);
    expect(textOf(copies.single), startsWith('Cópia de conflito'));
    expect(textOf(copies.single), endsWith('do celular'));
    await close(tester);
  });

  testWidgets('nota que sumiu do banco é gravada de novo', (tester) async {
    final existing = note(7, 'original');
    final repository = FakeRepository([existing]);
    await openEditor(tester, repository, existing: existing);
    repository.items.clear();
    type(tester, ' mais');
    await waitAutoSave(tester);
    expect(textOf(repository.items[7]!), 'original mais');
    await close(tester);
  });

  test('alteração nova vence mesmo após um relógio adiantado', () async {
    final future = DateTime.now().add(const Duration(days: 2));
    final repository = FakeRepository(
        [note(7, 'x').copyWith(lastUpdatedAt: future.millisecondsSinceEpoch)]);
    final service = GtdService(
        repository: repository, notificationService: FakeNotifications());
    await service.loadAllData();
    await service.updateEntity(service.findById(7)!);
    expect(repository.items[7]!.lastUpdatedAt,
        future.millisecondsSinceEpoch + 1);
    await service.deleteEntity(7);
    expect(repository.items[7]!.lastUpdatedAt,
        future.millisecondsSinceEpoch + 2);
  });

  testWidgets('editar mantém as tags antigas e acompanha as hashtags',
      (tester) async {
    final existing = note(7, 'texto').copyWith(tags: ['antiga']);
    final repository = FakeRepository([existing]);
    await openEditor(tester, repository, existing: existing);
    type(tester, ' #nova');
    await waitAutoSave(tester);
    expect(repository.items[7]!.tags, unorderedEquals(['antiga', 'nova']));
    expect(textOf(repository.items[7]!), 'texto #nova');
    await close(tester);
  });
}
