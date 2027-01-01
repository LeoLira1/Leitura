import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/cronometro.dart';
import '../dados/estante.dart';
import '../epub/modelo.dart';
import '../epub/paginador.dart';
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

  void _irPara(int pos) {
    final i = _indice!;
    posicao = pos.clamp(0, i.total - 1);
    _limparSelecao();
    final n = i.secaoDe(posicao);
    _soltarAnterior();
    _soltar(_prontas.keys.where((k) => (k - n).abs() > 1).toList());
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

  Future<void> virar(int sentido) async {
    final i = _indice;
    if (i == null || _virando || _estilo == null) return;
    _virando = true;
    try {
      final n = i.secaoDe(posicao);
      final s = await _preparar(n);
      if (s == null || !mounted) return;
      final alvo = _inicioDaTela(s) + sentido * _porTela;
      if (alvo >= 0 && alvo < s.colunas.length) {
        _irPara(s.colunas[alvo].ini);
      } else if (sentido > 0 && n + 1 < i.secoes.length) {
        _irPara(i.secoes[n + 1].ini);
      } else if (sentido < 0 && n > 0) {
        final a = await _preparar(n - 1);
        if (a == null || !mounted) return;
        _irPara(a.colunas[(a.colunas.length - 1) ~/ _porTela * _porTela].ini);
      }
    } finally {
      _virando = false;
    }
  }

  // ── Seleção de texto ─────────────────────────────────────────────────────

  /// Trecho marcado, em posições do livro. Vale só para a página que está na tela.
  (int, int)? _selecao;
  (int, int)? _palavraInicial;
  bool _arrastando = false;

  /// A alça fica embaixo da linha: distância do dedo até a linha que ele está marcando.
  Offset _folgaAlca = Offset.zero;

  /// Colunas na tela e onde cada uma começa.
  List<(Coluna, Offset)> _naTela = const [];

  @visibleForTesting
  String get textoSelecionado => _selecao == null ? '' : textoEntre(_naTela.map((c) => c.$1), _selecao!.$1, _selecao!.$2);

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
      _palavraInicial = _selecao = w;
      _arrastando = true;
    });
  }

  void _estender(Offset p) {
    final a = _palavraInicial;
    final c = _colunaEm(p);
    final w = c?.$1.palavraEm(c.$2);
    if (a == null || w == null) return;
    setState(() => _selecao = (min(a.$1, w.$1), max(a.$2, w.$2)));
  }

  void _moverAlca(bool inicio, Offset p) {
    final s = _selecao;
    final c = _colunaEm(p);
    final pos = c?.$1.posicaoEm(c.$2);
    if (s == null || pos == null) return;
    setState(() {
      _arrastando = true;
      _selecao = inicio ? (min(pos, s.$2 - 1), s.$2) : (s.$1, max(pos, s.$1 + 1));
    });
  }

  void _soltouSelecao() {
    _palavraInicial = null;
    if (_arrastando) setState(() => _arrastando = false);
  }

  void _limparSelecao() {
    _selecao = _palavraInicial = null;
    _arrastando = false;
  }

  /// Alças nas pontas do trecho e os botões Traduzir e Copiar.
  List<Widget> _controlesSelecao(Size tela) {
    final s = _selecao;
    if (s == null) return const [];
    final caixas = [
      for (final (c, o) in _naTela)
        for (final r in c.caixas(s.$1, s.$2)) r.shift(o),
    ];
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

    final topo = caixas.map((c) => c.top).reduce(min), base = caixas.map((c) => c.bottom).reduce(max);
    const altura = 52.0, largura = 236.0;
    // Em cima do trecho; sem espaço, embaixo das alças; trecho da página toda, no meio.
    final y = topo - altura - 10 >= 8
        ? topo - altura - 10
        : base + 36 + altura <= tela.height
            ? base + 36
            : (tela.height - altura) / 2;
    final x = ((caixas.first.left + caixas.first.right - largura) / 2).clamp(8.0, max(8.0, tela.width - largura - 8)).toDouble();
    return [
      pegador(true, ini),
      pegador(false, fim),
      if (!_arrastando)
        Positioned(
          left: x,
          top: y,
          width: largura,
          height: altura,
          child: Material(
            color: Cores.cartao2,
            elevation: 6,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.translate, size: 20),
                  label: const Text('Traduzir'),
                  onPressed: () => unawaited(traduzir(context, textoSelecionado)),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.copy, size: 20),
                  label: const Text('Copiar'),
                  onPressed: () {
                    unawaited(copiar(context, textoSelecionado));
                    setState(_limparSelecao);
                  },
                ),
              ),
            ]),
          ),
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

  void _toque(TapUpDetails d, double largura) {
    if (_selecao != null) {
      setState(_limparSelecao);
    } else if (_barras) {
      setState(() => _barras = false);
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
          onTapUp: (d) => _toque(d, tela.width),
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
