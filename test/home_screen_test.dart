import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/app_theme.dart';
import 'package:gtd_plus/data/interfaces.dart';
import 'package:gtd_plus/data/models.dart';
import 'package:gtd_plus/logic/gtd_service.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/logic/theme_controller.dart';
import 'package:gtd_plus/ui/home_screen.dart';
import 'package:gtd_plus/ui/unified_list_page.dart';
import 'package:provider/provider.dart';

import 'helpers.dart';

Future<FakeRepository> pumpHome(WidgetTester tester, List<Entity> items,
    {ThemeData? theme}) async {
  final repository = FakeRepository(items);
  final service = GtdService(
      repository: repository, notificationService: FakeNotifications());
  await service.loadAllData();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: service),
      ChangeNotifierProvider(create: (_) => ThemeController(SettingsService())),
      ChangeNotifierProvider<ISyncService>(create: (_) => FakeSync()),
    ],
    child: MaterialApp(theme: theme, home: const HomeScreen()),
  ));
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  final notes = [
    note(1, 'Reunião de equipe\nlevar o relatório'),
    note(2, 'Compras do mercado'),
    note(3, 'Abacate'),
    note(4, 'Projeto GTD', type: EntityType.project),
    note(5, 'Evento GTD', type: EntityType.calendar),
  ];

  testWidgets('abre na lista só com notas e mantém os itens GTD no banco',
      (tester) async {
    final repository = await pumpHome(tester, notes);
    expect(find.text('Reunião de equipe'), findsOneWidget);
    expect(find.text('Compras do mercado'), findsOneWidget);
    expect(find.textContaining('GTD'), findsNothing);
    expect(repository.items.length, 5);
  });

  testWidgets('busca no conteúdo sem exigir acentos e pode ser limpa',
      (tester) async {
    await pumpHome(tester, notes);
    for (final query in ['REUNIAO', 'relatorio']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('Reunião de equipe'), findsOneWidget);
      expect(find.text('Compras do mercado'), findsNothing);
    }
    await tester.enterText(find.byType(TextField), 'inexistente');
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma nota encontrada.'), findsOneWidget);

    await tester.tap(find.byTooltip('Limpar pesquisa'));
    await tester.pumpAndSettle();
    expect(find.text('Compras do mercado'), findsOneWidget);
    expect(find.byTooltip('Limpar pesquisa'), findsNothing);
  });

  testWidgets('mostra orientação quando não há notas', (tester) async {
    await pumpHome(tester, []);
    expect(find.textContaining('Nenhuma nota ainda'), findsOneWidget);
    expect(find.byTooltip('Nova Nota'), findsOneWidget);
  });

  testWidgets('ordena notas sem título pelo texto mostrado', (tester) async {
    await pumpHome(tester, notes);
    final state = tester.state(find.byType(UnifiedListPage)) as dynamic;
    state.setSortOption(SortOption.title, true);
    await tester.pumpAndSettle();
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Abacate'), lessThan(top('Compras do mercado')));
    expect(top('Compras do mercado'), lessThan(top('Reunião de equipe')));
  });

  testWidgets('exclui nota sem título e a mantém recuperável', (tester) async {
    final repository = await pumpHome(tester, notes);
    // Os testes rodam no desktop, onde o menu abre com o botão direito.
    await tester.tap(find.text('Compras do mercado'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Excluir'));
    await tester.pumpAndSettle();
    expect(find.text('Compras do mercado'), findsNothing);
    expect(repository.items[2]!.isDeleted, isTrue);
  });

  testWidgets('o menu abre a lixeira', (tester) async {
    await pumpHome(tester, notes);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lixeira'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lixeira'));
    await tester.pumpAndSettle();
    expect(find.text('A lixeira está vazia.'), findsOneWidget);
  });

  testWidgets('tema escuro usa texto claro, menos nas notas coloridas',
      (tester) async {
    await pumpHome(tester, [note(1, 'Comum'), note(2, 'Colorida', color: 0xFFFFEBEE)],
        theme: AppTheme.darkTheme);
    Color color(String text) => tester.widget<Text>(find.text(text)).style!.color!;
    expect(color('Comum').computeLuminance(), greaterThan(0.5));
    expect(color('Colorida').computeLuminance(), lessThan(0.1));
  });
}
