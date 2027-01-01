import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tela_acesa.dart';

void _avisar(BuildContext context, String t) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t)));

/// Abre o Google Tradutor com o trecho. O texto só sai do aparelho quando a pessoa toca em Traduzir.
Future<void> traduzir(BuildContext context, String texto) async {
  if (texto.trim().isEmpty) return;
  // O Android não entrega textos muito grandes de um app para outro.
  final t = texto.length > 20000 ? texto.substring(0, 20000) : texto;
  bool ok;
  try {
    ok = await canalTela.invokeMethod<bool>('traduzir', t) ?? false;
  } catch (_) {
    ok = false;
  }
  if (!ok && context.mounted) _avisar(context, 'Não consegui abrir o Google Tradutor. Confira se ele está instalado.');
}

Future<void> copiar(BuildContext context, String texto) async {
  await Clipboard.setData(ClipboardData(text: texto));
  if (context.mounted) _avisar(context, 'Texto copiado.');
}
