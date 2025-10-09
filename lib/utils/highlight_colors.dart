import 'package:flutter/material.dart';

class HighlightColors {
  // 9 cores predefinidas para destacar itens
  static const List<Color> colors = [
    Color(0xFFFFEBEE), // Vermelho claro
    Color(0xFFE8F5E8), // Verde claro
    Color(0xFFE3F2FD), // Azul claro
    Color(0xFFFFF3E0), // Laranja claro
    Color(0xFFF3E5F5), // Roxo claro
    Color(0xFFE0F2F1), // Teal claro
    Color(0xFFFFF8E1), // Amarelo claro
    Color(0xFFEDE7F6), // Índigo claro
    Color(0xFFFCE4EC), // Rosa claro
  ];

  // Cores mais intensas para bordas
  static const List<Color> borderColors = [
    Color(0xFFE57373), // Vermelho
    Color(0xFF81C784), // Verde
    Color(0xFF64B5F6), // Azul
    Color(0xFFFFB74D), // Laranja
    Color(0xFFBA68C8), // Roxo
    Color(0xFF4DB6AC), // Teal
    Color(0xFFFFF176), // Amarelo
    Color(0xFF9575CD), // Índigo
    Color(0xFFF06292), // Rosa
  ];

  // Nomes das cores para exibição
  static const List<String> colorNames = [
    'Vermelho',
    'Verde',
    'Azul',
    'Laranja',
    'Roxo',
    'Teal',
    'Amarelo',
    'Índigo',
    'Rosa',
  ];

  /// Retorna a cor de fundo baseada no valor ARGB armazenado
  static Color? getBackgroundColor(int? colorValue) {
    if (colorValue == null) return null;
    
    final color = Color(colorValue);
    final index = colors.indexWhere((c) => c.value == color.value);
    return index >= 0 ? colors[index] : color;
  }

  /// Retorna a cor da borda baseada no valor ARGB armazenado
  static Color? getBorderColor(int? colorValue) {
    if (colorValue == null) return null;
    
    final color = Color(colorValue);
    final index = colors.indexWhere((c) => c.value == color.value);
    return index >= 0 ? borderColors[index] : color;
  }

  /// Retorna o nome da cor baseada no valor ARGB armazenado
  static String? getColorName(int? colorValue) {
    if (colorValue == null) return null;
    
    final color = Color(colorValue);
    final index = colors.indexWhere((c) => c.value == color.value);
    return index >= 0 ? colorNames[index] : 'Personalizada';
  }
}