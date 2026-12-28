import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/app_theme.dart';

void main() {
  for (final (name, theme, icons) in [
    ('claro', AppTheme.lightTheme, Brightness.dark),
    ('escuro', AppTheme.darkTheme, Brightness.light),
  ]) {
    testWidgets('ícones do sistema contrastam com o tema $name',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(appBar: AppBar(title: const Text('Notas'))),
      ));
      expect(SystemChrome.latestStyle!.statusBarIconBrightness, icons);
    });
  }
}
