import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/cronometro.dart';

const canalTela = MethodChannel('br.leolira.leitura/tela');

/// Enquanto a pessoa lê, a tela não apaga; 3 minutos depois do último toque, volta a apagar sozinha.
/// Também esconde as barras do Android durante a leitura.
/// E avisa o cronômetro de leitura sobre toques e saídas do app.
mixin TelaAcesa<T extends StatefulWidget> on State<T>, WidgetsBindingObserver {
  static const espera = Cronometro.semToque;

  /// Começa quando o livro aparece na tela.
  Cronometro? cronometro;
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
    cronometro?.tocou();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        cronometro?.voltou();
      // Janela por cima (Google Tradutor, notificações): o livro continua na tela.
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        cronometro?.saiu();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    tocou();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // A estante já encerrou ao fechar o livro; isto é para os outros casos, fora do desenho da tela.
    final c = cronometro;
    if (c != null) scheduleMicrotask(c.encerrar);
    _timer?.cancel();
    _definir(false);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }
}
