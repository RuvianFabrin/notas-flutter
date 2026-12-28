import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/data/interfaces.dart';
import 'package:gtd_plus/logic/pc_discovery.dart';
import 'package:gtd_plus/ui/find_pc_screen.dart';
import 'package:gtd_plus/ui/pair_request_overlay.dart';
import 'package:provider/provider.dart';

import 'helpers.dart';

class PairSync extends FakeSync {
  List<FoundPc> pcs = [];
  late Completer<PairResult> result;
  String? number;
  PairRequest? request;
  bool? answer;

  @override
  PairRequest? get pendingPairRequest => request;
  @override
  Future<List<FoundPc>> findPcs() async => pcs;
  @override
  Future<PairResult> requestPairing(FoundPc pc, String n) {
    number = n;
    // Criado aqui para usar o relógio simulado do teste
    result = Completer();
    return result.future;
  }

  @override
  void cancelPairing() {
    if (!result.isCompleted) result.complete(PairResult.cancelled);
  }

  @override
  void answerPairRequest(bool allow) {
    answer = allow;
    request = null;
    notifyListeners();
  }

  void ask(PairRequest value) {
    request = value;
    notifyListeners();
  }
}

void main() {
  const pc = FoundPc(id: '1', name: 'PC-Sala', host: '192.168.0.5', port: 8085);
  late PairSync sync;
  setUp(() => sync = PairSync());

  Future<void> open(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(ChangeNotifierProvider<ISyncService>.value(
      value: sync,
      child: MaterialApp(
        builder: (context, child) => PairRequestOverlay(child: child!),
        home: home,
      ),
    ));
    await tester.pump();
  }

  Future<void> openSearch(WidgetTester tester) async {
    await open(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const FindPcScreen())),
                child: const Text('abrir')),
          ),
        ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('celular: escolhe pelo nome, vê o número e conecta',
      (tester) async {
    sync.pcs = [pc];
    await openSearch(tester);
    await tester.tap(find.text('PC-Sala'));
    await tester.pump();
    expect(sync.number, matches(r'^\d{4}$'));
    expect(find.text(sync.number!), findsOneWidget);
    sync.result.complete(PairResult.allowed);
    await tester.pumpAndSettle();
    expect(find.byType(FindPcScreen), findsNothing);
    expect(find.textContaining('Conectado a PC-Sala'), findsOneWidget);
  });

  testWidgets('celular: recusado ou cancelado volta para a lista',
      (tester) async {
    sync.pcs = [pc];
    await openSearch(tester);
    await tester.tap(find.text('PC-Sala'));
    await tester.pump();
    sync.result.complete(PairResult.denied);
    await tester.pumpAndSettle();
    expect(find.text('PC-Sala recusou a conexão.'), findsOneWidget);

    await tester.tap(find.text('PC-Sala'));
    await tester.pump();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('PC-Sala'), findsOneWidget);
  });

  testWidgets('celular: sem PC na rede, explica o que fazer', (tester) async {
    await openSearch(tester);
    expect(find.textContaining('Nenhum PC encontrado'), findsOneWidget);
    expect(find.text('Usar o QR Code'), findsOneWidget);
  });

  for (final (label, expected) in [('Permitir', true), ('Recusar', false)]) {
    testWidgets('PC: $label responde e fecha o aviso', (tester) async {
      await open(tester, const Scaffold(body: Text('nota aberta')));
      sync.ask(PairRequest('Celular do Teste', '4821'));
      await tester.pump();
      expect(find.text('Permitir "Celular do Teste"?'), findsOneWidget);
      expect(find.text('4821'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pump();
      expect(sync.answer, expected);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('nota aberta'), findsOneWidget);
    });
  }
}
