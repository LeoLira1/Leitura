import 'dart:async';
import 'dart:math';

import 'estante.dart';
import 'registro.dart';

/// Mede a leitura de um livro aberto. Conta só com o app na frente e até 3 minutos depois do último toque.
class Cronometro {
  Cronometro(this.estante, this.livro)
      : _ultimoToque = estante.registro.agora(),
        _contadoAte = estante.registro.agora() {
    estante.cronometro?.encerrar();
    estante.cronometro = this;
    _nova(_contadoAte, livro.pos);
    // O livro aberto já aparece para o Claude e nos outros aparelhos.
    _registro.anotarLivro(livro.paraServidor());
    _registro.pedirEnvio?.call();
    // Se o celular desligar de repente, perde no máximo meio minuto. A cada 2 minutos, também envia.
    _timer = Timer.periodic(const Duration(seconds: 30), (t) {
      _guardar();
      if (t.tick % 4 == 0 && _registro.pendente) _registro.pedirEnvio?.call();
    });
  }

  static const semToque = Duration(minutes: 3);

  /// Página vista por menos tempo que isto foi só folheada.
  static const folheada = Duration(seconds: 3);

  /// Abrir e fechar o livro não é leitura.
  static const minimo = Duration(seconds: 10);

  /// Voltar depois disto começa outra sessão.
  static const pausaLonga = Duration(minutes: 30);

  final Estante estante;
  final Livro livro;
  Registro get _registro => estante.registro;
  late final Timer _timer;
  late Sessao _s;
  DateTime _ultimoToque;
  DateTime _contadoAte;
  bool _naFrente = true;
  bool _encerrado = false;
  (int, int)? _pagina;
  Duration _naPagina = Duration.zero;

  void _nova(DateTime inicio, int pos) {
    final sorte = Random.secure();
    _s = Sessao(
      id: [for (var i = 0; i < 16; i++) sorte.nextInt(256).toRadixString(16).padLeft(2, '0')].join(),
      livroId: livro.id,
      inicio: inicio,
      posInicial: pos,
    );
    _registro.aberta = _s.id;
  }

  /// Soma o tempo ativo até agora.
  void _somar() {
    final agora = _registro.agora();
    final limite = _ultimoToque.add(semToque);
    final ate = agora.isBefore(limite) ? agora : limite;
    if (_naFrente && ate.isAfter(_contadoAte)) {
      // Cada sessão é de um dia só: à meia-noite começa outra.
      while (dataDe(_contadoAte) != dataDe(ate)) {
        final meiaNoite = diaDe(dataDe(_contadoAte)).add(const Duration(days: 1));
        _adicionar(meiaNoite);
        _anotar();
        _nova(meiaNoite, _s.posFinal);
      }
      _adicionar(ate);
    }
    _contadoAte = agora;
  }

  void _adicionar(DateTime ate) {
    final d = ate.difference(_contadoAte);
    _s
      ..ativo += d
      ..fim = ate;
    _contadoAte = ate;
    _naPagina += d;
    final p = _pagina;
    if (p == null || _naPagina < folheada) return;
    _s.trechos = juntar([..._s.trechos, [p.$1, p.$2]]);
    if (p.$2 >= livro.total && livro.terminadoEm == null && tamanho(juntar([..._registro.lidoDe(livro.id), ..._s.trechos])) >= livro.total / 2) {
      livro.terminadoEm = _registro.relogio();
      estante.salvarEmBreve();
    }
  }

  void _anotar() {
    if (_s.ativo < minimo) return;
    _registro
      ..guardar(_s)
      ..anotarLivro(livro.paraServidor());
  }

  void _guardar() {
    _somar();
    _anotar();
  }

  void tocou() {
    if (_encerrado) return;
    _somar();
    final agora = _registro.agora();
    if (agora.difference(_s.fim) > pausaLonga) {
      _anotar();
      _nova(agora, _s.posFinal);
      _naPagina = Duration.zero;
    }
    _ultimoToque = agora;
  }

  /// A tela mostra agora o trecho [de, ate), com a leitura em [pos].
  void mostrou(int de, int ate, int pos) {
    if (_encerrado || _pagina == (de, ate)) return;
    _somar();
    _pagina = (de, ate);
    _naPagina = Duration.zero;
    _s.posFinal = pos;
  }

  /// App fora da tela ou tela apagada.
  void saiu() {
    if (_encerrado || !_naFrente) return;
    _guardar();
    _naFrente = false;
    unawaited(_registro.salvarAgora());
  }

  void voltou() {
    if (_encerrado || _naFrente) return;
    _contadoAte = _registro.agora();
    _naFrente = true;
    tocou();
  }

  void encerrar() {
    if (_encerrado) return;
    _guardar();
    _encerrado = true;
    _timer.cancel();
    if (estante.cronometro == this) estante.cronometro = null;
    if (_registro.aberta == _s.id) _registro.aberta = null;
    unawaited(_registro.salvarAgora());
  }
}
