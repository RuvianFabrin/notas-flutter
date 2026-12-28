// Usa o app inteiro, com banco real, em etapas que simulam fechar e reabrir.
// Rodar com `mise run test-pc`, que usa uma pasta de dados temporária.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/interfaces.dart';
import 'package:gtd_plus/logic/pc_discovery.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/main.dart' as app;
import 'package:gtd_plus/ui/home_screen.dart';
import 'package:gtd_plus/ui/unified_editor.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:window_manager/window_manager.dart';

Future<void> waitFor(WidgetTester tester, Finder finder,
    {bool gone = false}) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty == gone) {
      await tester.pump(const Duration(milliseconds: 400));
      return;
    }
  }
  fail('Tempo esgotado: $finder (gone: $gone)');
}

Future<void> tap(WidgetTester tester, Finder finder,
    {int buttons = kPrimaryButton}) async {
  await waitFor(tester, finder);
  await tester.tap(finder.first, buttons: buttons);
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> write(WidgetTester tester, String text) async {
  await waitFor(tester, find.byType(UnifiedEditor));
  final controller = (tester.state(find.byType(UnifiedEditor)) as dynamic)
      .quillController as quill.QuillController;
  for (final char in text.split('')) {
    final end = controller.document.length - 1;
    controller.replaceText(
        end, 0, char, TextSelection.collapsed(offset: end + char.length));
    await tester.pump(const Duration(milliseconds: 15));
  }
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await waitFor(tester, find.byType(UnifiedEditor), gone: true);
}

Future<void> newNote(WidgetTester tester, String text) async {
  await tap(tester, find.byTooltip('Nova Nota'));
  await write(tester, text);
  await back(tester);
  await waitFor(tester, find.text(text.split('\n').first));
}

Future<void> search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> openTrash(WidgetTester tester) async {
  await tap(tester, find.byTooltip('Menu'));
  await tester.ensureVisible(find.text('Lixeira'));
  await tap(tester, find.text('Lixeira'));
  await waitFor(tester, find.widgetWithText(AppBar, 'Lixeira'));
}

Future<void> screenshot(WidgetTester tester, String name) async {
  final dir = Platform.environment['NOTAS_FOTOS'];
  if (dir == null) return;
  await tester.pump(const Duration(seconds: 1));
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final image = await layer.toImage(Offset.zero & view.size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final step = Platform.environment['NOTAS_ETAPA'];

  tearDownAll(() {
    final ok = binding.failureMethodsDetails.isEmpty;
    stdout.writeln('ETAPA $step: ${ok ? 'OK' : 'FALHOU'}');
    Future.delayed(const Duration(seconds: 1), () => exit(ok ? 0 : 1));
  });

  testWidgets('etapa $step', (tester) async {
    app.main();
    await waitFor(tester, find.byTooltip('Nova Nota'));

    switch (step) {
      case '1': // escrever, editar, buscar, excluir e restaurar
        expect(find.textContaining('Nenhuma nota ainda'), findsOneWidget);
        // Por padrão, o servidor de sincronização começa desligado
        final sync = tester
            .element(find.byType(HomeScreen))
            .read<ISyncService>();
        expect(sync.isServerRunning, isFalse);
        await tap(tester, find.byTooltip('Nova Nota'));
        await write(tester, 'Reunião de equipe\num');
        await tester.pump(const Duration(seconds: 4)); // salvamento automático
        await write(tester, ' dois');
        await tester.pump(const Duration(seconds: 4));
        await write(tester, ' três');
        await screenshot(tester, 'editor');
        await back(tester);
        await newNote(tester, 'Compras');
        await newNote(tester, 'Apagar de vez');
        await screenshot(tester, 'lista');

        await search(tester, 'TRES');
        expect(find.text('Reunião de equipe'), findsOneWidget);
        expect(find.text('Compras'), findsNothing);
        await tap(tester, find.byTooltip('Limpar pesquisa'));

        for (final name in ['Compras', 'Apagar de vez']) {
          await tap(tester, find.text(name), buttons: kSecondaryButton);
          await tap(tester, find.text('Excluir'));
          await tap(tester, find.widgetWithText(TextButton, 'Excluir'));
          await waitFor(tester, find.text(name), gone: true);
        }
        await openTrash(tester);
        await screenshot(tester, 'lixeira');
        await tap(
            tester,
            find.descendant(
                of: find.widgetWithText(ListTile, 'Compras'),
                matching: find.byTooltip('Restaurar')));
        await waitFor(tester, find.widgetWithText(ListTile, 'Compras'),
            gone: true);
        await tap(tester, find.byTooltip('Excluir de vez'));
        await tap(tester, find.widgetWithText(TextButton, 'Excluir de vez'));
        await waitFor(tester, find.text('A lixeira está vazia.'));
        await tap(tester, find.byType(BackButton));

        // Ligar o servidor, mostrar o QR Code e desligar
        await tap(tester, find.byTooltip('Menu'));
        await tap(tester, find.text('Status da Sincronização'));
        await tap(tester, find.text('Iniciar Servidor'));

        // Um celular procura pela rede de verdade, pede e é permitido
        FoundPc? pc;
        const PcFinder().find().then((found) => pc = found
            .where((f) => f.port == sync.connectedServerPort)
            .firstOrNull);
        for (var i = 0; i < 50 && pc == null; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(pc?.name, Platform.localHostname);
        http.Response? answer;
        http
            .post(Uri.http('${pc!.host}:${pc!.port}', '/pair'),
                headers: {'Content-Type': 'application/json'},
                body: '{"name":"Celular de teste","number":"4821"}')
            .then((response) => answer = response);
        await waitFor(tester, find.text('Permitir "Celular de teste"?'));
        await screenshot(tester, 'permitir');
        await tap(tester, find.text('Permitir'));
        for (var i = 0; i < 50 && answer == null; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(answer!.body, contains(sync.accessCode!));
        // As próximas etapas começam com o servidor desligado
        await tester
            .element(find.byType(HomeScreen, skipOffstage: false))
            .read<SettingsService>()
            .setAutoStartServer(false);
        await tap(tester, find.text('Mostrar QR Code'));
        await waitFor(tester, find.byType(QrImageView));
        await screenshot(tester, 'qrcode');
        final oldCode = sync.accessCode;
        await tap(tester, find.byTooltip('Gerar código novo'));
        await tap(tester, find.text('Gerar código'));
        await waitFor(tester, find.byType(QrImageView));
        expect(sync.accessCode, isNot(oldCode));
        await tap(tester, find.byType(BackButton));
        await tap(tester, find.text('Parar Servidor'));
        await waitFor(tester, find.text('Iniciar Servidor'));
        expect(sync.isServerRunning, isFalse);

      case '2': // reabrir: tudo continua lá; fechar a janela logo após digitar
        expect(find.text('Reunião de equipe'), findsOneWidget);
        expect(find.text('Compras'), findsOneWidget);
        expect(find.text('Apagar de vez'), findsNothing);
        await tap(tester, find.text('Reunião de equipe'));
        final controller = (tester.state(find.byType(UnifiedEditor)) as dynamic)
            .quillController as quill.QuillController;
        expect(controller.document.toPlainText().trim(),
            'Reunião de equipe\num dois três');
        await write(tester, ' quatro');
        stdout.writeln('ETAPA 2: fechando a janela');
        await windowManager.close();
        await tester.pump(const Duration(seconds: 5));

      case '3': // o texto digitado antes de fechar a janela foi salvo
        await search(tester, 'quatro');
        expect(find.text('Reunião de equipe'), findsOneWidget);
    }
  });
}
