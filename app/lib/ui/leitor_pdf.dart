import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../dados/cronometro.dart';
import '../dados/estante.dart';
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) unawaited(widget.estante.salvarAgora());
  }

  @override
  void dispose() {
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
    if (n != pagina) setState(() => pagina = n);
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
                    customizeContextMenuItems: (p, itens) {
                      itens.clear();
                      final sel = p.textSelectionDelegate;
                      if (!sel.hasSelectedText) return;
                      itens.addAll([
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
                      ]);
                    },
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
                        setState(() => _barras = !_barras);
                        return true;
                      }
                      return false;
                    },
                    errorBannerBuilder: (_, _, _, _) => const Center(child: Text('Não consegui abrir este PDF.')),
                  ),
                ),
              ),
            ),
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
