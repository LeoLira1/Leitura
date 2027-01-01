import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../dados/cronometro.dart';
import '../dados/estante.dart';
import '../dados/marcacao.dart';
import '../epub/modelo.dart';
import '../epub/paginador.dart' show corSublinhado;
import 'barra_texto.dart';
import 'barras.dart';
import 'tela_acesa.dart';
import 'tema.dart';
import 'traduzir.dart';

class LeitorPdf extends StatefulWidget {
  const LeitorPdf({super.key, required this.estante, required this.livro});
  final Estante estante;
  final Livro livro;
  @override
  State<LeitorPdf> createState() => LeitorPdfState();
}

class LeitorPdfState extends State<LeitorPdf> with WidgetsBindingObserver, TelaAcesa {
  final controle = PdfViewerController();
  late int pagina = widget.livro.pos;

  /// Só grava a posição depois de voltar ao ponto em que parou.
  bool _pronto = false;
  bool _barras = false;
  Size? _tela;

  @override
  void initState() {
    super.initState();
    widget.estante.registro.addListener(_marcacoesMudaram);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) unawaited(widget.estante.salvarAgora());
  }

  @override
  void dispose() {
    widget.estante.registro.removeListener(_marcacoesMudaram);
    if (_pronto) controle.removeListener(_moveu);
    unawaited(widget.estante.salvarAgora());
    super.dispose();
  }

  Future<void> _aoAbrir(PdfDocument doc, PdfViewerController c) async {
    final l = widget.livro;
    l
      ..total = doc.pages.length
      ..abertoEm = DateTime.now();
    await _restaurar();
    if (!mounted) return;
    _tela = c.viewSize;
    _pronto = true;
    cronometro = Cronometro(widget.estante, l);
    c.addListener(_moveu);
    _moveu();
  }

  /// Volta à mesma página, ao mesmo trecho dela e ao mesmo zoom, mesmo que a tela tenha girado.
  Future<void> _restaurar() async {
    final l = widget.livro;
    final v = l.vistaPdf;
    final paginas = controle.layout.pageLayouts;
    if (v == null || v.length != 3 || l.pos < 1 || l.pos > paginas.length) return;
    final r = paginas[l.pos - 1];
    final centro = Offset(r.left + v[0] * r.width, r.top + v[1] * r.height);
    final zoom = (v[2] * controle.viewSize.width / r.width).clamp(controle.minScale, controle.maxScale);
    await controle.goTo(controle.calcMatrixFor(centro, zoom: zoom), duration: Duration.zero);
  }

  void _moveu() {
    if (!_pronto || !mounted || !controle.isReady) return;
    final l = widget.livro;
    final n = controle.pageNumber ?? pagina;
    final r = controle.layout.pageLayouts[n - 1];
    final c = controle.centerPosition;
    l
      ..pos = n
      ..progresso = n / l.total
      ..vistaPdf = [(c.dx - r.left) / r.width, (c.dy - r.top) / r.height, controle.currentZoom * r.width / controle.viewSize.width];
    widget.estante.salvarEmBreve();
    cronometro?.mostrou(n - 1, n, n);
    final tocada = _tocada;
    if (n != pagina || tocada != null && controle.visibleRect != tocada.$3) {
      setState(() {
        pagina = n;
        // A página andou: a opção Remover ficaria solta na tela.
        if (tocada != null && controle.visibleRect != tocada.$3) _tocada = null;
      });
    }
  }

  // ── Marcações ────────────────────────────────────────────────────────────

  late List<Marcacao> _marcacoes = widget.estante.registro.marcacoesDe(widget.livro.id);

  /// Linhas marcadas de cada página, prontas para desenhar. Página vista com marcação é preparada uma vez só.
  final _linhas = <int, List<(Marcacao, PdfRect)>>{};
  final _preparando = <int>{};
  int _geracao = 0;

  /// Marcação tocada, onde a opção aparece e a parte do livro que estava na tela.
  (Marcacao, Offset, Rect)? _tocada;

  /// Sempre a mesma lista: uma nova a cada desenho faria o leitor recarregar.
  late final _pintar = [_pintarMarcacoes];

  static Iterable<Marcacao> _daPagina(List<Marcacao> l, int n) =>
      l.where((m) => m.de < (n + 1) * letrasPorPaginaPdf && m.ate > n * letrasPorPaginaPdf);

  void _marcacoesMudaram() {
    final novas = widget.estante.registro.marcacoesDe(widget.livro.id);
    if (listEquals(novas, _marcacoes)) return;
    setState(() {
      _marcacoes = novas;
      _geracao++;
      _linhas.clear();
      _preparando.clear();
      if (!novas.contains(_tocada?.$1)) _tocada = null;
    });
    if (controle.isReady) controle.invalidate();
  }

  void _pintarMarcacoes(Canvas canvas, Rect area, PdfPage p) {
    if (_daPagina(_marcacoes, p.pageNumber).isEmpty) return;
    final linhas = _linhas[p.pageNumber];
    if (linhas == null) {
      unawaited(_prepararLinhas(p));
      return;
    }
    final traco = Paint()
      ..color = corSublinhado
      ..strokeWidth = 1.2 / controle.currentZoom;
    for (final (_, l) in linhas) {
      final r = l.toRectInDocument(page: p, pageRect: area);
      canvas.drawLine(r.bottomLeft, r.bottomRight, traco);
    }
  }

  Future<void> _prepararLinhas(PdfPage p) async {
    final n = p.pageNumber, g = _geracao;
    if (!_preparando.add(n)) return;
    try {
      final t = await p.loadStructuredText();
      if (!mounted || g != _geracao) return;
      _linhas[n] = [
        for (final m in _daPagina(_marcacoes, n))
          for (final l in _linhasDoTexto(t, m.de - n * letrasPorPaginaPdf, m.ate - n * letrasPorPaginaPdf)) (m, l),
      ];
      if (controle.isReady) controle.invalidate();
    } catch (_) {
      // Sem o texto da página, fica sem sublinhado até abrir de novo.
    }
  }

  /// Junta as letras de [de, ate) em um retângulo por linha.
  static List<PdfRect> _linhasDoTexto(PdfPageText t, int de, int ate) {
    final r = <PdfRect>[];
    for (var i = de < 0 ? 0 : de; i < ate && i < t.charRects.length && i < t.fullText.length; i++) {
      if (t.fullText[i].trim().isEmpty) continue;
      final c = t.charRects[i], u = r.lastOrNull;
      final meio = (c.top + c.bottom) / 2;
      if (u != null && meio <= u.top && meio >= u.bottom && c.left >= u.left) {
        r.last = u.merge(c);
      } else {
        r.add(c);
      }
    }
    return r;
  }

  Future<void> _salvarMarcacao(PdfTextSelectionDelegate sel) async {
    final partes = await sel.getSelectedTextRanges();
    if (partes.isEmpty || !mounted) return;
    unawaited(HapticFeedback.lightImpact());
    final paginas = controle.document.pages;
    final primeira = partes.first.pageNumber, ultima = partes.last.pageNumber;
    final textos = {for (final p in partes) p.pageNumber: p.pageText.fullText};
    for (final n in [primeira - 1, ultima + 1]) {
      // Só para a frase de antes e a de depois.
      if (n >= 1 && n <= paginas.length) textos[n] = (await paginas[n - 1].loadStructuredText()).fullText;
    }
    final blocos = [
      for (final n in textos.keys.toList()..sort())
        Bloco(
          tipo: TipoBloco.paragrafo,
          ini: n * letrasPorPaginaPdf,
          // No PDF cada linha acaba numa quebra: vira espaço, sem mudar a contagem.
          texto: textos[n]!.replaceAll(RegExp(r'[\r\n]'), ' ').substring(0, textos[n]!.length.clamp(0, letrasPorPaginaPdf)),
        ),
    ];
    final e = prepararMarcacao(blocos, primeira * letrasPorPaginaPdf + partes.first.start, ultima * letrasPorPaginaPdf + partes.last.end);
    final capitulo = await _capituloDe(primeira);
    if (e != null) {
      widget.estante.registro.marcar(
        livroId: widget.livro.id,
        livro: widget.livro.titulo,
        autor: widget.livro.autor,
        capitulo: capitulo,
        pagina: primeira,
        escolha: e,
      );
    }
    await sel.clearTextSelection();
  }

  /// Último item do sumário do PDF até a página. Muitos PDFs não têm sumário.
  Future<String> _capituloDe(int n) async {
    var r = '';
    var melhor = 0;
    void ver(List<PdfOutlineNode> l) {
      for (final i in l) {
        final p = i.dest?.pageNumber;
        if (p != null && p <= n && p >= melhor) {
          melhor = p;
          r = i.title.trim();
        }
        ver(i.children);
      }
    }

    try {
      ver(await controle.document.loadOutline());
    } catch (_) {}
    return r;
  }

  /// Abre ou fecha a opção Remover. false = o toque não era para isso.
  bool _tocouMarcacao(Offset noDocumento) {
    if (_tocada != null) {
      setState(() => _tocada = null);
      return true;
    }
    Marcacao? m;
    for (final e in _linhas.entries) {
      final p = controle.document.pages[e.key - 1];
      final area = controle.layout.pageLayouts[e.key - 1];
      for (final (x, l) in e.value) {
        final r = l.toRectInDocument(page: p, pageRect: area).inflate(4 / controle.currentZoom);
        if (r.contains(noDocumento) && (m == null || x.ate - x.de < m.ate - m.de)) m = x;
      }
    }
    if (m == null) return false;
    final alvo = m;
    setState(() {
      _barras = false;
      _tocada = (alvo, controle.documentToLocal(noDocumento), controle.visibleRect);
    });
    return true;
  }

  Widget _barraRemover(Marcacao m, Offset p) => LayoutBuilder(builder: (_, t) {
        final y = p.dy - alturaBarraTexto - 24 >= 8 ? p.dy - alturaBarraTexto - 24 : p.dy + 24;
        return Stack(children: [
          Positioned(
            left: (p.dx - BarraRemover.largura / 2).clamp(8.0, t.maxWidth - BarraRemover.largura - 8).toDouble(),
            top: y,
            width: BarraRemover.largura,
            height: alturaBarraTexto,
            child: BarraRemover(aoRemover: () => widget.estante.registro.desmarcar(m)),
          ),
        ]);
      });

  /// Mesma barra de sempre (Traduzir e Copiar), com o marcador no fim.
  Widget? _menuSelecao(BuildContext context, PdfViewerContextMenuBuilderParams p) {
    final sel = p.textSelectionDelegate;
    if (!sel.hasSelectedText) return null;
    final itens = [
      ContextMenuButtonItem(
        label: 'Traduzir',
        onPressed: () async {
          final t = await sel.getSelectedText();
          if (context.mounted) await traduzir(context, t);
        },
      ),
      if (sel.isCopyAllowed)
        ContextMenuButtonItem(
          label: 'Copiar',
          onPressed: () async {
            final t = await sel.getSelectedText();
            if (context.mounted) await copiar(context, t);
            await sel.clearTextSelection();
          },
        ),
    ];
    return Align(
      alignment: Alignment.topLeft,
      child: AdaptiveTextSelectionToolbar(
        anchors: TextSelectionToolbarAnchors(primaryAnchor: p.anchorA, secondaryAnchor: p.anchorB),
        children: [
          ...AdaptiveTextSelectionToolbar.getAdaptiveButtons(context, itens),
          // PDF que proíbe copiar também não deixa guardar o texto.
          if (sel.isCopyAllowed)
            IconButton(
              tooltip: 'Salvar marcação',
              icon: const Icon(Icons.bookmark_border, size: 20),
              onPressed: () => unawaited(_salvarMarcacao(sel)),
            ),
        ],
      ),
    );
  }

  Future<void> irParaPagina(int n) async {
    if (!controle.isReady) return;
    await controle.goToPage(pageNumber: n.clamp(1, widget.livro.total), anchor: PdfPageAnchor.top, duration: Duration.zero);
  }

  Future<void> _perguntarPagina() async {
    final n = await showDialog<int>(context: context, builder: (_) => _DialogoPagina(atual: pagina, total: widget.livro.total));
    tocou();
    if (n == null || !mounted) return;
    setState(() => _barras = false);
    await irParaPagina(n);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => tocou(),
        child: Scaffold(
          backgroundColor: const Color(0xFF2A2D32),
          resizeToAvoidBottomInset: false,
          body: Stack(children: [
            Positioned.fill(
              child: SafeArea(
                child: PdfViewer.file(
                  widget.estante.arquivoDe(widget.livro).path,
                  controller: controle,
                  initialPageNumber: widget.livro.pos.clamp(1, widget.livro.total),
                  params: PdfViewerParams(
                    backgroundColor: const Color(0xFF2A2D32),
                    // Aparelho simples: pouca memória para páginas prontas.
                    maxImageBytesCachedOnMemory: 48 * 1024 * 1024,
                    buildContextMenu: _menuSelecao,
                    pagePaintCallbacks: _pintar,
                    // O número da página muda um instante depois do movimento, às vezes no meio do desenho.
                    onPageChanged: (_) => scheduleMicrotask(_moveu),
                    onViewerReady: (d, c) => unawaited(_aoAbrir(d, c)),
                    onViewSizeChanged: (nova, antiga, c) {
                      if (!_pronto || antiga == null || nova == _tela) return;
                      _tela = nova;
                      // Girou a tela: congela a posição, espera o novo desenho e volta ao mesmo trecho.
                      _pronto = false;
                      WidgetsBinding.instance.addPostFrameCallback((_) async {
                        if (!mounted) return;
                        await _restaurar();
                        _pronto = true;
                      });
                    },
                    onGeneralTap: (_, c, d) {
                      if (d.type == PdfViewerGeneralTapType.doubleTap) {
                        unawaited(c.zoomUp(loop: true, zoomCenter: d.documentPosition));
                        return true;
                      }
                      if (d.type == PdfViewerGeneralTapType.tap) {
                        if (!_tocouMarcacao(d.documentPosition)) setState(() => _barras = !_barras);
                        return true;
                      }
                      return false;
                    },
                    errorBannerBuilder: (_, _, _, _) => const Center(child: Text('Não consegui abrir este PDF.')),
                  ),
                ),
              ),
            ),
            if (_tocada case final t?) Positioned.fill(child: SafeArea(child: _barraRemover(t.$1, t.$2))),
            Positioned.fill(
              child: BarrasLeitor(
                visiveis: _barras,
                titulo: widget.livro.titulo,
                acoes: [
                  IconButton(tooltip: 'Diminuir zoom', icon: const Icon(Icons.zoom_out), onPressed: () => unawaited(controle.zoomDown())),
                  IconButton(tooltip: 'Aumentar zoom', icon: const Icon(Icons.zoom_in), onPressed: () => unawaited(controle.zoomUp())),
                ],
                rodape: Row(children: [
                  Expanded(
                    child: Text('Página $pagina de ${widget.livro.total}  ·  ${porcento(pagina / widget.livro.total)}', style: const TextStyle(color: Cores.suave)),
                  ),
                  FilledButton.tonal(onPressed: _perguntarPagina, child: const Text('Ir para a página')),
                ]),
              ),
            ),
          ]),
        ),
      );
}

class _DialogoPagina extends StatefulWidget {
  const _DialogoPagina({required this.atual, required this.total});
  final int atual;
  final int total;
  @override
  State<_DialogoPagina> createState() => _DialogoPaginaState();
}

class _DialogoPaginaState extends State<_DialogoPagina> {
  final _campo = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  void _ir() {
    final n = int.tryParse(_campo.text);
    if (n == null || n < 1 || n > widget.total) {
      setState(() => _erro = 'Digite um número de 1 a ${widget.total}');
    } else {
      Navigator.pop(context, n);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Ir para a página'),
        content: TextField(
          controller: _campo,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: 'De 1 a ${widget.total}', hintText: '${widget.atual}', errorText: _erro),
          onSubmitted: (_) => _ir(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _ir, child: const Text('Ir')),
        ],
      );
}
