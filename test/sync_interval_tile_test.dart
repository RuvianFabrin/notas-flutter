import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/ui/settings_sync_screen.dart';

import 'helpers.dart';

class IntervalSync extends FakeSync {
  int minutes = 0;

  @override
  Future<int> getSyncInterval() async => minutes;

  @override
  Future<void> setSyncInterval(int value) async {
    minutes = value;
    notifyListeners();
  }
}

void main() {
  testWidgets('escolher o intervalo na tela guarda e mostra o valor',
      (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = IntervalSync();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: sync,
          builder: (_, __) => SyncIntervalTile(syncService: sync),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Só manual'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 minutos').last);
    await tester.pumpAndSettle();
    expect(sync.minutes, 15);
    expect(find.text('15 minutos'), findsOneWidget);
  });
}
