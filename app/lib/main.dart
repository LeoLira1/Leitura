import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'dados/conta.dart';
import 'dados/estante.dart';
import 'dados/sincronizador.dart';
import 'ui/tela_acesa.dart';
import 'ui/tela_entrada.dart';
import 'ui/tela_estante.dart';
import 'ui/tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Capas e ilustrações: no máximo 40 MB na memória, para aparelhos simples.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
  runApp(AppLeitura(conta: await Conta.abrir(await getApplicationSupportDirectory())));
}

class AppLeitura extends StatefulWidget {
  const AppLeitura({super.key, required this.conta, this.relogio});
  final Conta conta;

  /// Só para os testes.
  final DateTime Function()? relogio;

  @override
  State<AppLeitura> createState() => _AppLeituraState();
}

class _AppLeituraState extends State<AppLeitura> {
  final _navegador = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    widget.conta.addListener(_mudou);
  }

  @override
  void dispose() {
    widget.conta.removeListener(_mudou);
    super.dispose();
  }

  /// Entrou ou saiu: fecha o que estiver aberto por cima.
  void _mudou() {
    _navegador.currentState?.popUntil((r) => r.isFirst);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Leitura',
        debugShowCheckedModeBanner: false,
        theme: temaApp(),
        navigatorKey: _navegador,
        home: widget.conta.token == null
            ? TelaEntrada(conta: widget.conta)
            : _Casa(key: ValueKey(widget.conta.token), conta: widget.conta, relogio: widget.relogio),
      );
}

/// Abre a estante de quem entrou e sincroniza ao abrir, ao voltar e ao sair do app.
class _Casa extends StatefulWidget {
  const _Casa({super.key, required this.conta, this.relogio});
  final Conta conta;
  final DateTime Function()? relogio;
  @override
  State<_Casa> createState() => _CasaState();
}

class _CasaState extends State<_Casa> with WidgetsBindingObserver {
  Estante? _estante;
  Sincronizador? _sinc;
  final _tela = GlobalKey<TelaEstanteState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_abrir());
  }

  Future<void> _abrir() async {
    final e = await Estante.abrir(widget.conta.pastaDe(widget.conta.pessoa!), relogio: widget.relogio);
    if (!mounted) return;
    setState(() {
      _estante = e;
      _sinc = Sincronizador(widget.conta, e);
    });
    _sincronizar();
    // A estante precisa estar na tela antes de abrir um livro por cima dela.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_abrirPedido()));
  }

  /// Livro tocado no cartão do app Saúde.
  Future<void> _abrirPedido() async {
    if (_estante == null) return;
    String? id;
    try {
      id = await canalTela.invokeMethod<String>('livroPedido');
    } catch (_) {
      return;
    }
    if (id != null) _tela.currentState?.abrirPedido(id);
  }

  void _sincronizar() => unawaited(_sinc?.sincronizar());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Depois do leitor, que guarda a sessão neste mesmo aviso. Ao voltar, também atualiza o "hoje" na tela.
    if (state == AppLifecycleState.resumed) unawaited(_abrirPedido());
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      scheduleMicrotask(() {
        _estante?.mudou();
        _sincronizar();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = _estante;
    return e == null
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : TelaEstante(key: _tela, estante: e, conta: widget.conta, sincronizador: _sinc!);
  }
}
