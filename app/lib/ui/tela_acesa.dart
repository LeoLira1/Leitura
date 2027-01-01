import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const canalTela = MethodChannel('br.leolira.leitura/tela');

/// Enquanto a pessoa lê, a tela não apaga; 3 minutos depois do último toque, volta a apagar sozinha.
/// Também esconde as barras do Android durante a leitura.
mixin TelaAcesa<T extends StatefulWidget> on State<T> {
  static const espera = Duration(minutes: 3);
  Timer? _timer;
  bool _acesa = false;

  void _definir(bool v) {
    if (_acesa == v) return;
    _acesa = v;
    unawaited(canalTela.invokeMethod<void>('manterAcesa', v).catchError((_) {}));
  }

  void tocou() {
    _timer?.cancel();
    _timer = Timer(espera, () => _definir(false));
    _definir(true);
  }

  @override
  void initState() {
    super.initState();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    tocou();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _definir(false);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }
}
