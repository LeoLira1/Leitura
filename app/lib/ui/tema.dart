import 'package:material_ui/material_ui.dart';

import '../dados/estante.dart';

/// Mesmas cores do app Saúde, com o âmbar como destaque.
class Cores {
  static const fundo = Color(0xFF0B0D10);
  static const cartao = Color(0xFF15181D);
  static const cartao2 = Color(0xFF1C2027);
  static const borda = Color(0xFF262B33);
  static const texto = Color(0xFFECEFF4);
  static const suave = Color(0xFF9AA3B2);
  static const ambar = Color(0xFFFFB454);
  static const rosa = Color(0xFFFF6B8B);
}

ThemeData temaApp() => ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: Cores.ambar,
        onPrimary: Color(0xFF2A1A00),
        secondary: Cores.ambar,
        surface: Cores.cartao,
        onSurface: Cores.texto,
        error: Cores.rosa,
      ),
      scaffoldBackgroundColor: Cores.fundo,
      appBarTheme: const AppBarTheme(
        backgroundColor: Cores.fundo,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 22, fontWeight: FontWeight.w700, color: Cores.texto, letterSpacing: -0.3),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Cores.cartao,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Cores.cartao, constraints: BoxConstraints(maxWidth: 560)),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Cores.cartao2,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        labelStyle: const TextStyle(color: Cores.suave),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Cores.cartao2,
        contentTextStyle: TextStyle(color: Cores.texto),
      ),
    );

/// Papel e tinta de cada tema de leitura.
({Color papel, Color tinta, Color apagado, String nome}) papelDe(TemaLeitura t) => switch (t) {
      TemaLeitura.claro => (papel: const Color(0xFFFFFFFF), tinta: const Color(0xFF1A1A1A), apagado: const Color(0xFF6B6B6B), nome: 'Claro'),
      TemaLeitura.sepia => (papel: const Color(0xFFF5ECD9), tinta: const Color(0xFF43331F), apagado: const Color(0xFF7C6A50), nome: 'Sépia'),
      TemaLeitura.escuro => (papel: const Color(0xFF111316), tinta: const Color(0xFFC9CDD3), apagado: const Color(0xFF868E99), nome: 'Escuro'),
    };

/// Número da build, colocado pelo GitHub Actions.
const versaoApp = 'Versão ${String.fromEnvironment('BUILD', defaultValue: 'de teste')}';

String porcento(double p) => p >= 1 ? '100%' : '${(p * 100).floor()}%';
