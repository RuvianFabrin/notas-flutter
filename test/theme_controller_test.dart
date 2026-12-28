import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gtd_plus/app_theme.dart';
import 'package:gtd_plus/data/interfaces.dart';
import 'package:gtd_plus/logic/gtd_service.dart';
import 'package:gtd_plus/logic/settings_service.dart';
import 'package:gtd_plus/logic/theme_controller.dart';
import 'package:gtd_plus/ui/home_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  testWidgets('começa no claro, troca pelo menu e lembra a escolha',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    // Tela estreita, como a de um celular
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = ThemeController(SettingsService());
    await controller.load();
    final service = GtdService(
        repository: FakeRepository([]),
        notificationService: FakeNotifications());
    await service.loadAllData();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: controller),
        ChangeNotifierProvider.value(value: service),
        ChangeNotifierProvider<ISyncService>(create: (_) => FakeSync()),
      ],
      child: Builder(
        builder: (context) => MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: context.watch<ThemeController>().value,
          home: const HomeScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Brightness shown() =>
        Theme.of(tester.element(find.byType(HomeScreen))).brightness;
    expect(shown(), Brightness.light);

    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    for (final (label, brightness, mode) in [
      ('Escuro', Brightness.dark, ThemeMode.dark),
      ('Claro', Brightness.light, ThemeMode.light),
      ('Sistema', Brightness.dark, ThemeMode.system),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(shown(), brightness);
      // Outra leitura, como ao abrir o app de novo
      expect(await SettingsService().getThemeMode(), mode);
    }
  });
}
