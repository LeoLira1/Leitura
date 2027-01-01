import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/cronometro.dart';
import '../dados/estante.dart';
import '../dados/marcacao.dart';
import '../epub/modelo.dart';
import '../epub/paginador.dart';
import 'barra_texto.dart';
import 'barras.dart';
import 'tela_acesa.dart';
import 'tela_sumario.dart';
import 'tema.dart';
import 'traduzir.dart';

class LeitorEpub extends StatefulWidget {
  const LeitorEpub({super.key, required this.estante, required this.livro});
  final Estante estante;
  final Livro livro;

  @override
  State<LeitorEpub> createState() => LeitorEpubState();
}

class LeitorEpubState extends State<LeitorEpub> with WidgetsBindingObserver, TelaAcesa {
  late final _pasta = widget.estante.pastaDe(widget.livro.id);
  AjustesLeitura get _aj => widget.estante.ajustes;

  IndiceEpub? _indice;
  String? _erro;

  /// Onde a pessoa está. Só muda ao virar a página ou pular: trocar a letra não mexe nela.
  late int posicao = widget.livro.pos;
  bool _barras = false;

  EstiloTexto? _estilo;
  int _porTela = 1;

  /// Seções já divididas com o estilo atual (a da tela e as vizinhas).
  final _prontas = <int, SecaoPaginada>{};
  final _emPreparo = <int, Future<SecaoPaginada?>>{};
  int _geracao = 0;

  /// Página com a letra antiga: fica na tela até a nova divisão ficar pronta, para não piscar em branco.
  ({SecaoPaginada secao, int inicio, Size coluna})? _anterior;
  bool _virando = false;

  @override
  void initState() {
    super.initState();
    widget.estante.registro.addListener(_marcacoesMudaram);
    unawaited(_abrir());
  }

  Future<void> _abrir() async {
    try {
      final i = await widget.estante.indiceDe(widget.livro);
      if (!mounted) return;
      posicao = posicao.clamp(0, i.total - 1);
      widget.livro
        ..total = i.total
        ..abertoEm = DateTime.now();
      widget.estante.salvarEmBreve();
      cronometro = Cronometro(widget.estante, widget.livro);
      setState(() => _indice = i);
    } catch (e) {
      if (mounted) setState(() => _erro = e is ErroLivro ? e.mensagem : 'Não consegui abrir este livro.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) unawaited(widget.estante.salvarAgora());
  }

  @override
  void dispose() {
    widget.estante.registro.removeListener(_marcacoesMudaram);
    _virarSozinho?.cancel();
    _geracao++;
    for (final s in [..._prontas.values, ?_anterior?.secao]) {
      s.descartar();
    }
    unawaited(widget.estante.salvarAgora());
    super.dispose();
  }

  // ── Divisão em páginas ───────────────────────────────────────────────────

  void _usarEstilo(EstiloTexto e, int porTela) {
    if (e == _estilo && porTela == _porTela) return;
    final atual = _indice!.secaoDe(posicao);
    final s = _prontas[atual];
    if (s != null) {
      _soltarAnterior();
      _prontas.remove(atual);
      _anterior = (secao: s, inicio: _inicioDaTela(s), coluna: _estilo!.coluna);
    }
    _porTela = porTela;
    _estilo = e;
    _limparSelecao();
    _geracao++;
    _soltar(_prontas.keys.toList());
    _emPreparo.clear();
  }

  void _soltarAnterior() {
    final a = _anterior;
    _anterior = null;
    if (a != null) _descartar([a.secao]);
  }

  void _soltar(List<int> secoes) => _descartar([for (final n in secoes) ?_prontas.remove(n)]);

  void _descartar(List<SecaoPaginada> velhas) {
    if (velhas.isEmpty) return;
    // Só descarta depois do quadro: a tela ainda pode estar desenhando com elas.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final s in velhas) {
        s.descartar();
      }
    });
  }

  Future<SecaoPaginada?> _preparar(int n) {
    final pronta = _prontas[n];
    if (pronta != null) return Future.value(pronta);
    return _emPreparo.putIfAbsent(n, () async {
      final g = _geracao;
      try {
        final blocos = await widget.estante.secaoDe(widget.livro, n);
        if (g != _geracao) return null;
        final s = await paginar(blocos, _estilo!, _pasta, cancelado: () => g != _geracao);
        if (s == null) return null;
        if (g != _geracao) {
          s.descartar();
          return null;
        }
        _prontas[n] = s;
        if (mounted) setState(() {});
        return s;
      } catch (_) {
        if (mounted && g == _geracao) setState(() => _erro = 'Não consegui mostrar esta parte do livro.');
        return null;
      } finally {
        if (g == _geracao) unawaited(_emPreparo.remove(n));
      }
    });
  }

  /// Primeira coluna da tela atual.
  int _inicioDaTela(SecaoPaginada s) => s.colunaDe(posicao) ~/ _porTela * _porTela;

  /// Com [selecionando], a seleção continua na página nova.
  void _irPara(int pos, {bool selecionando = false}) {
    final i = _indice!;
    posicao = pos.clamp(0, i.total - 1);
    if (!selecionando) _limparSelecao();
    final n = i.secaoDe(posicao);
    // O texto selecionado vem das partes prontas: as da seleção ficam.
    final s = _selecao;
    final de = s == null ? n : min(n, i.secaoDe(s.$1)), ate = s == null ? n : max(n, i.secaoDe(s.$2 - 1));
    _soltarAnterior();
    _soltar(_prontas.keys.where((k) => k < de - 1 || k > ate + 1).toList());
    final nova = _prontas[n];
    if (selecionando && s != null && nova != null) {
      // O dedo está além do texto: a página nova já entra selecionada, e a alça continua debaixo do dedo.
      final fim = nova.colunas[min(_inicioDaTela(nova) + _porTela, nova.colunas.length) - 1].fim;
      _selecao = posicao >= s.$2 ? (s.$1, fim) : (min(s.$1, posicao), s.$2);
    }
    setState(() {});
  }

  /// Guarda a posição quando a tela é mostrada. Na última página, o livro fica em 100%.
  void _registrar(SecaoPaginada s, int inicio) {
    final l = widget.livro;
    final proxima = inicio + _porTela;
    final secao = _indice!.secaoDe(posicao);
    final fim = proxima < s.colunas.length
        ? s.colunas[proxima].ini
        : secao + 1 < _indice!.secoes.length
            ? _indice!.secoes[secao + 1].ini
            : _indice!.total;
    final ultima = s.colunas[min(inicio + _porTela, s.colunas.length) - 1];
    final p = ultima.fim >= _indice!.total ? 1.0 : posicao / _indice!.total;
    if (l.pos != posicao || l.progresso != p) {
      l
        ..pos = posicao
        ..progresso = p;
      widget.estante.salvarEmBreve();
    }
    // Fora do desenho da tela: o cronômetro pode avisar outras telas.
    final (ini, pos) = (s.colunas[inicio].ini, posicao);
    scheduleMicrotask(() => cronometro?.mostrou(ini, fim, pos));
  }

  Future<void> virar(int sentido, {bool selecionando = false}) async {
    final i = _indice;
    if (i == null || _virando || _estilo == null) return;
    _virando = true;
    try {
      final n = i.secaoDe(posicao);
      final s = await _preparar(n);
      if (s == null || !mounted) return;
      final alvo = _inicioDaTela(s) + sentido * _porTela;
      if (alvo >= 0 && alvo < s.colunas.length) {
        _irPara(s.colunas[alvo].ini, selecionando: selecionando);
      } else if (sentido > 0 && n + 1 < i.secoes.length) {
        // Selecionando, a tela não pode ficar vazia nem por um instante: a alça sumiria debaixo do dedo.
        if (selecionando && (await _preparar(n + 1) == null || !mounted)) return;
        _irPara(i.secoes[n + 1].ini, selecionando: selecionando);
      } else if (sentido < 0 && n > 0) {
        final a = await _preparar(n - 1);
        if (a == null || !mounted) return;
        _irPara(a.colunas[(a.colunas.length - 1) ~/ _porTela * _porTela].ini, selecionando: selecionando);
      }
    } finally {
      _virando = false;
    }
  }

  // ── Seleção de texto ─────────────────────────────────────────────────────

  /// Trecho selecionado, em posições do livro. Pode começar ou terminar fora da página que está na tela.
  (int, int)? _selecao;
  (int, int)? _palavraInicial;
  bool _arrastando = false;

  /// A alça fica embaixo da linha: distância do dedo até a linha que ele está marcando.
  Offset _folgaAlca = Offset.zero;

  /// Colunas na tela e onde cada uma começa.
  List<(Coluna, Offset)> _naTela = const [];

  /// Colunas prontas, na ordem do livro: a seleção pode passar de uma página para outra.
  Iterable<Coluna> get _colunasProntas => (_prontas.keys.toList()..sort()).expand((n) => _prontas[n]!.colunas);

  @visibleForTesting
  String get textoSelecionado => _selecao == null ? '' : textoEntre(_colunasProntas, _selecao!.$1, _selecao!.$2);

  /// Coluna mais perto do ponto e o ponto dentro dela.
  (Coluna, Offset)? _colunaEm(Offset p) {
    (Coluna, Offset)? r;
    for (final (c, o) in _naTela) {
      if (r == null || p.dx >= o.dx) r = (c, p - o);
    }
    return r;
  }

  void _selecionarPalavra(Offset p) {
    final c = _colunaEm(p);
    final w = c?.$1.palavraEm(c.$2);
    if (w == null) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _barras = false;
      _tocada = null;
      _palavraInicial = _selecao = w;
      _arrastando = true;
    });
  }

  void _estender(Offset p) {
    final a = _palavraInicial;
    final c = _colunaEm(p);
    final w = c?.$1.palavraEm(c.$2);
    if (a == null || w == null) return;
    final alem = _alemDoTexto(p);
    setState(() => _selecao = switch (alem) {
          1 => (a.$1, max(a.$2, _naTela.last.$1.fim)),
          -1 => (min(a.$1, _naTela.first.$1.ini), a.$2),
          _ => (min(a.$1, w.$1), max(a.$2, w.$2)),
        });
    _seguirParaPagina(alem, () => _estender(p));
  }

  // Seleção que passa da página: com o dedo além do texto por um instante, a página vira e a seleção continua.
  Timer? _virarSozinho;

  /// Depois de virar, o dedo precisa voltar ao texto antes de virar outra vez.
  bool _jaVirou = false;

  /// 1 = abaixo da última linha da tela, -1 = acima da primeira, 0 = no texto.
  int _alemDoTexto(Offset p) {
    if (_naTela.isEmpty) return 0;
    final (ultima, ou) = _naTela.last;
    final (primeira, op) = _naTela.first;
    final fim = ultima.alturaTexto, ini = primeira.alturaTexto;
    if (fim != null && p.dx >= ou.dx && p.dy > ou.dy + fim.$2) return 1;
    if (ini != null && (_naTela.length == 1 || p.dx < ou.dx) && p.dy < op.dy + ini.$1) return -1;
    return 0;
  }

  void _seguirParaPagina(int alem, VoidCallback depois) {
    if (alem == 0) _jaVirou = false;
    if (alem == 0 || _jaVirou) {
      _virarSozinho?.cancel();
      _virarSozinho = null;
      return;
    }
    _virarSozinho ??= Timer(const Duration(milliseconds: 600), () async {
      _jaVirou = true;
      final antes = posicao;
      await virar(alem, selecionando: true);
      _virarSozinho = null;
      if (!mounted || posicao == antes) return;
      // As colunas da tela só mudam no próximo desenho.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _arrastando) depois();
      });
    });
  }

  void _moverAlca(bool inicio, Offset p) {
    final s = _selecao;
    final c = _colunaEm(p);
    final pos = c?.$1.posicaoEm(c.$2);
    if (s == null || pos == null) return;
    var alem = _alemDoTexto(p);
    // A alça do começo só volta páginas; a do fim só avança.
    if (alem == (inicio ? 1 : -1)) alem = 0;
    final alvo = switch (alem) { 1 => _naTela.last.$1.fim, -1 => _naTela.first.$1.ini, _ => pos };
    setState(() {
      _arrastando = true;
      _selecao = inicio ? (min(alvo, s.$2 - 1), s.$2) : (s.$1, max(alvo, s.$1 + 1));
    });
    _seguirParaPagina(alem, () => _moverAlca(inicio, p));
  }

  void _soltouSelecao() {
    _pararDeVirar();
    _palavraInicial = null;
    if (_arrastando) setState(() => _arrastando = false);
  }

  void _pararDeVirar() {
    _virarSozinho?.cancel();
    _virarSozinho = null;
    _jaVirou = false;
  }

  void _limparSelecao() {
    _pararDeVirar();
    _tocada = null;
    _selecao = _palavraInicial = null;
    _arrastando = false;
  }

  // ── Marcações ────────────────────────────────────────────────────────────

  late List<Marcacao> _marcacoes = widget.estante.registro.marcacoesDe(widget.livro.id);

  /// Marcação em que a pessoa tocou.
  Marcacao? _tocada;

  /// Marcou, removeu ou chegou de outro aparelho.
  void _marcacoesMudaram() {
    final novas = widget.estante.registro.marcacoesDe(widget.livro.id);
    if (listEquals(novas, _marcacoes)) return;
    setState(() {
      _marcacoes = novas;
      if (!novas.contains(_tocada)) _tocada = null;
    });
  }

  void _salvarMarcacao() {
    final s = _selecao, i = _indice!;
    if (s == null) return;
    // Um parágrafo partido entre páginas aparece em mais de uma fatia.
    final blocos = <Bloco>{for (final f in _colunasProntas.expand((c) => c.fatias)) ?f.bloco}.toList();
    final e = prepararMarcacao(blocos, s.$1, s.$2);
    if (e != null) {
      unawaited(HapticFeedback.lightImpact());
      final cap = i.itemAtual(e.de);
      widget.estante.registro.marcar(
        livroId: widget.livro.id,
        livro: widget.livro.titulo,
        autor: widget.livro.autor,
        capitulo: cap < 0 ? '' : i.sumario[cap].titulo,
        pagina: e.de ~/ caracteresPorPagina + 1,
        escolha: e,
      );
    }
    setState(_limparSelecao);
  }

  /// Marcação debaixo do dedo. Entre duas sobrepostas, a menor.
  Marcacao? _marcacaoEm(Offset p, Size tela) {
    final centro = Rect.fromLTRB(tela.width * 0.28, 0, tela.width * 0.72, tela.height);
    Marcacao? r;
    for (final m in _marcacoes) {
      final caixas = _caixasNaTela(m.de, m.ate);
      if (!caixas.any((c) => c.inflate(3).contains(p))) continue;
      // Trecho de várias linhas: nas beiradas o toque continua virando a página; no meio, abre a opção.
      if (caixas.map((c) => c.top).toSet().length >= 3 && !centro.contains(p) && caixas.any(centro.overlaps)) continue;
      if (r == null || m.ate - m.de < r.ate - r.de) r = m;
    }
    return r;
  }

  List<Rect> _caixasNaTela(int de, int ate) => [
        for (final (c, o) in _naTela)
          for (final r in c.caixas(de, ate)) r.shift(o),
      ];

  /// Barra em cima do trecho; sem espaço, embaixo das alças; trecho da página toda, no meio.
  Widget _barraJunto(List<Rect> caixas, Size tela, double largura, Widget barra) {
    const altura = alturaBarraTexto;
    final topo = caixas.map((c) => c.top).reduce(min), base = caixas.map((c) => c.bottom).reduce(max);
    final y = topo - altura - 10 >= 8
        ? topo - altura - 10
        : base + 36 + altura <= tela.height
            ? base + 36
            : (tela.height - altura) / 2;
    final x = ((caixas.first.left + caixas.first.right - largura) / 2).clamp(8.0, max(8.0, tela.width - largura - 8)).toDouble();
    return Positioned(left: x, top: y, width: largura, height: altura, child: barra);
  }

  /// Alças nas pontas do trecho e os botões Traduzir, Copiar e marcar. Numa marcação tocada, só Remover.
  List<Widget> _controlesSelecao(Size tela) {
    final t = _tocada;
    if (t != null) {
      final caixas = _caixasNaTela(t.de, t.ate);
      return [
        if (caixas.isNotEmpty)
          _barraJunto(
            caixas,
            tela,
            BarraRemover.largura,
            BarraRemover(aoRemover: () {
              _tocada = null;
              widget.estante.registro.desmarcar(t);
            }),
          ),
      ];
    }
    final s = _selecao;
    if (s == null) return const [];
    final caixas = _caixasNaTela(s.$1, s.$2);
    if (caixas.isEmpty) return const [];
    final ini = caixas.first.bottomLeft, fim = caixas.last.bottomRight;
    final alturaLinha = caixas.first.height;
    const alca = 44.0;

    Widget pegador(bool inicio, Offset ponta) {
      return Positioned(
        key: ValueKey(inicio ? 'alca_inicio' : 'alca_fim'),
        left: ponta.dx - alca / 2 + (inicio ? -6 : 6),
        top: ponta.dy - 8,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) => _folgaAlca = Offset(ponta.dx, ponta.dy - alturaLinha / 2) - d.globalPosition,
          onPanUpdate: (d) => _moverAlca(inicio, d.globalPosition + _folgaAlca),
          onPanEnd: (_) => _soltouSelecao(),
          onPanCancel: _soltouSelecao,
          child: SizedBox.square(
            dimension: alca,
            child: Align(
              alignment: const Alignment(0, -0.5),
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: const Color(0xFFE08A1E),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(inicio ? 9 : 0),
                    topRight: Radius.circular(inicio ? 0 : 9),
                    bottomLeft: const Radius.circular(9),
                    bottomRight: const Radius.circular(9),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return [
      // A ponta que ficou em outra página não tem alça aqui.
      if (s.$1 >= _naTela.first.$1.ini) pegador(true, ini),
      if (s.$2 <= _naTela.last.$1.fim) pegador(false, fim),
      if (!_arrastando)
        _barraJunto(
          caixas,
          tela,
          284,
          BarraTexto(children: [
            BotaoBarra(icone: Icons.translate, nome: 'Traduzir', aoTocar: () => unawaited(traduzir(context, textoSelecionado))),
            BotaoBarra(
              icone: Icons.copy,
              nome: 'Copiar',
              aoTocar: () {
                unawaited(copiar(context, textoSelecionado));
                setState(_limparSelecao);
              },
            ),
            SizedBox(
              width: 48,
              child: IconButton(
                tooltip: 'Salvar marcação',
                color: Cores.ambar,
                icon: const Icon(Icons.bookmark_border, size: 20),
                onPressed: _salvarMarcacao,
              ),
            ),
          ]),
        ),
    ];
  }

  // ── Interface ────────────────────────────────────────────────────────────

  Future<void> _abrirSumario() async {
    final i = _indice!;
    final item = await Navigator.push<ItemSumario>(
      context,
      MaterialPageRoute(builder: (_) => TelaSumario(indice: i, atual: i.itemAtual(posicao))),
    );
    tocou();
    if (item != null && mounted) {
      _barras = false;
      _irPara(item.pos);
    }
  }

  Future<void> _abrirAparencia() async {
    setState(() => _barras = false);
    await showModalBottomSheet<void>(
      context: context,
      barrierColor: Colors.transparent, // dá para ver a página mudando
      isScrollControlled: true,
      builder: (_) => _PainelAparencia(ajustes: _aj, aoMudar: () {
        tocou();
        setState(() {});
        widget.estante.salvarEmBreve();
      }),
    );
  }

  void _toque(TapUpDetails d, Size tela) {
    final largura = tela.width;
    if (_selecao != null || _tocada != null) {
      setState(_limparSelecao);
    } else if (_barras) {
      setState(() => _barras = false);
    } else if (_marcacaoEm(d.localPosition, tela) case final m?) {
      setState(() => _tocada = m);
    } else if (d.localPosition.dx < largura * 0.28) {
      unawaited(virar(-1));
    } else if (d.localPosition.dx > largura * 0.72) {
      unawaited(virar(1));
    } else {
      setState(() => _barras = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cores = papelDe(_aj.tema);
    final i = _indice;
    return Listener(
      onPointerDown: (_) => tocou(),
      child: Scaffold(
        backgroundColor: cores.papel,
        resizeToAvoidBottomInset: false,
        body: _erro != null
            ? _Erro(_erro!, cores.tinta)
            : i == null
                ? Center(child: CircularProgressIndicator(color: cores.apagado))
                : LayoutBuilder(builder: (c, t) => _pagina(c, t.biggest, i)),
      ),
    );
  }

  Widget _pagina(BuildContext context, Size tela, IndiceEpub i) {
    final cores = papelDe(_aj.tema);
    final m = MediaQuery.viewPaddingOf(context);
    // Tablet deitado: duas colunas, como um livro aberto. Coluna nunca fica larga demais para ler.
    final duas = tela.width >= 840 && tela.width > tela.height;
    const rodape = 34.0, vao = 56.0;
    final lateral = tela.width < 600 ? 22.0 : 48.0;
    final util = tela.width - m.left - m.right - lateral * 2;
    final coluna = Size(
      (duas ? (util - vao) / 2 : util).clamp(120, 640).floorToDouble(),
      max(120, tela.height - m.top - m.bottom - 24 - rodape).floorToDouble(),
    );
    _usarEstilo(EstiloTexto(tamanho: _aj.tamanho, espacamento: _aj.espacamento, cor: cores.tinta, coluna: coluna), duas ? 2 : 1);

    final n = i.secaoDe(posicao);
    final s = _prontas[n];
    final sublinhados = [for (final m in _marcacoes) (m.de, m.ate)];
    Widget colunas(SecaoPaginada s, int ini) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var k = 0; k < _porTela; k++) ...[
              if (k > 0) const SizedBox(width: vao),
              SizedBox.fromSize(
                size: coluna,
                child: ini + k < s.colunas.length ? ColunaTexto(
                        s.colunas[ini + k],
                        key: ValueKey(s.colunas[ini + k].ini),
                        selecao: _selecao,
                        corSelecao: const Color(0x66FFB454),
                        marcacoes: sublinhados,
                      ) : null,
              ),
            ],
          ],
        );

    final Widget corpo;
    _naTela = const [];
    if (s == null) {
      unawaited(_preparar(n));
      final a = _anterior;
      corpo = a != null && a.coluna == coluna ? colunas(a.secao, a.inicio) : const SizedBox.expand();
    } else {
      _soltarAnterior();
      final ini = _inicioDaTela(s);
      _registrar(s, ini);
      // Deixa as vizinhas prontas para virar sem espera.
      if (n + 1 < i.secoes.length && ini + _porTela * 3 >= s.colunas.length) unawaited(_preparar(n + 1));
      if (n > 0 && ini < _porTela * 3) unawaited(_preparar(n - 1));
      corpo = colunas(s, ini);
      final esquerda = m.left + (tela.width - m.left - m.right - coluna.width * _porTela - vao * (_porTela - 1)) / 2;
      _naTela = [
        for (var k = 0; k < _porTela && ini + k < s.colunas.length; k++)
          (s.colunas[ini + k], Offset(esquerda + k * (coluna.width + vao), m.top + 24)),
      ];
    }

    final paginas = (i.total / caracteresPorPagina).ceil();
    final posicaoTexto = 'Página ${posicao ~/ caracteresPorPagina + 1} de $paginas';
    final cap = i.itemAtual(posicao);
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _toque(d, tela),
          onLongPressStart: (d) => _selecionarPalavra(d.localPosition),
          onLongPressMoveUpdate: (d) => _estender(d.localPosition),
          onLongPressEnd: (_) => _soltouSelecao(),
          onLongPressCancel: _soltouSelecao,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() > 120) unawaited(virar(v < 0 ? 1 : -1));
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(m.left, m.top + 24, m.right, m.bottom),
            child: Column(children: [
              SizedBox(height: coluna.height, child: RepaintBoundary(child: corpo)),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: lateral),
                  child: Row(children: [
                    Expanded(child: Text(posicaoTexto, style: TextStyle(fontSize: 12, color: cores.apagado))),
                    Text(porcento(widget.livro.progresso), style: TextStyle(fontSize: 12, color: cores.apagado)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
      ..._controlesSelecao(tela),
      Positioned.fill(
        child: BarrasLeitor(
          visiveis: _barras,
          titulo: widget.livro.titulo,
          acoes: [
            IconButton(tooltip: 'Sumário', icon: const Icon(Icons.format_list_bulleted), onPressed: _abrirSumario),
            IconButton(tooltip: 'Letra e cores', icon: const Icon(Icons.text_fields), onPressed: _abrirAparencia),
          ],
          rodape: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (cap >= 0) Text(i.sumario[cap].titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: widget.livro.progresso, minHeight: 4, borderRadius: BorderRadius.circular(2), backgroundColor: Cores.borda),
            const SizedBox(height: 8),
            Text('$posicaoTexto  ·  ${porcento(widget.livro.progresso)}', style: const TextStyle(fontSize: 13, color: Cores.suave)),
          ]),
        ),
      ),
    ]);
  }
}

class _Erro extends StatelessWidget {
  const _Erro(this.texto, this.cor);
  final String texto;
  final Color cor;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(texto, textAlign: TextAlign.center, style: TextStyle(color: cor, fontSize: 16)),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.maybePop(context), child: const Text('Voltar à estante')),
          ]),
        ),
      );
}

class _PainelAparencia extends StatefulWidget {
  const _PainelAparencia({required this.ajustes, required this.aoMudar});
  final AjustesLeitura ajustes;
  final VoidCallback aoMudar;
  @override
  State<_PainelAparencia> createState() => _PainelAparenciaState();
}

class _PainelAparenciaState extends State<_PainelAparencia> {
  void _mudar(VoidCallback f) {
    setState(f);
    widget.aoMudar();
  }

  Widget _linha(String nome, String valor, {required VoidCallback? menos, required VoidCallback? mais}) => Row(children: [
        Expanded(child: Text(nome)),
        IconButton.filledTonal(tooltip: 'Diminuir ${nome.toLowerCase()}', onPressed: menos, icon: const Icon(Icons.remove)),
        SizedBox(width: 56, child: Text(valor, textAlign: TextAlign.center)),
        IconButton.filledTonal(tooltip: 'Aumentar ${nome.toLowerCase()}', onPressed: mais, icon: const Icon(Icons.add)),
      ]);

  @override
  Widget build(BuildContext context) {
    final a = widget.ajustes;
    double arred(double v) => (v * 10).round() / 10;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _linha(
            'Tamanho da letra',
            '${a.tamanho.round()}',
            menos: a.tamanho <= AjustesLeitura.tamanhoMin ? null : () => _mudar(() => a.tamanho--),
            mais: a.tamanho >= AjustesLeitura.tamanhoMax ? null : () => _mudar(() => a.tamanho++),
          ),
          const SizedBox(height: 10),
          _linha(
            'Espaçamento',
            a.espacamento.toStringAsFixed(1).replaceAll('.', ','),
            menos: a.espacamento <= AjustesLeitura.espacamentoMin ? null : () => _mudar(() => a.espacamento = arred(a.espacamento - 0.1)),
            mais: a.espacamento >= AjustesLeitura.espacamentoMax ? null : () => _mudar(() => a.espacamento = arred(a.espacamento + 0.1)),
          ),
          const SizedBox(height: 18),
          Row(children: [
            for (final t in TemaLeitura.values) ...[
              if (t != TemaLeitura.values.first) const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: a.tema == t,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _mudar(() => a.tema = t),
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: papelDe(t).papel,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(width: 2, color: a.tema == t ? Cores.ambar : Cores.borda),
                      ),
                      child: Text(papelDe(t).nome, style: TextStyle(color: papelDe(t).tinta, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}
