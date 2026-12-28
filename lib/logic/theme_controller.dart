import 'package:flutter/material.dart';

import 'settings_service.dart';

/// Guarda o tema escolhido. Vale só para este aparelho e começa no claro.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController(this._settings) : super(ThemeMode.light);

  final SettingsService _settings;

  Future<void> load() async => value = await _settings.getThemeMode();

  Future<void> choose(ThemeMode mode) {
    value = mode;
    return _settings.setThemeMode(mode);
  }
}
