import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/estante.dart';
import '../epub/modelo.dart';
import 'leitor_epub.dart';
import 'leitor_pdf.dart';
import 'tema.dart';

class TelaEstante extends StatefulWidget {
  const TelaEstante({super.key, required this.estante});
  final Estante estante;
  @override
  State<TelaEstante> createState() => _TelaEstanteState();
}

class _TelaEstanteState extends State<TelaEstante> {
  String? _importando;

  void _avisar(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _importar() async {
    final List<PlatformFile> arquivos;
    try {
      // Mostra todos os arquivos: muitos EPUBs (ex.: recebidos por WhatsApp) vêm sem o tipo certo
      // e ficariam apagados na lista. O conteúdo é conferido depois.
      arquivos = await FilePicker.pickFiles();
    } catch (_) {
      if (mounted) _avisar('Não consegui abrir o seletor de arquivos.');
      return;
    }
    final erros = <String>[];
    var novos = 0;
    for (final a in arquivos) {
      if (!mounted) return;
      setState(() => _importando = a.name);
      try {
        await widget.estante.importar(a.name, a.readAsByteStream());
        novos++;
      } on ErroLivro catch (e) {
        erros.add(arquivos.length > 1 ? '${a.name}: ${e.mensagem}' : e.mensagem);
      } catch (_) {
        erros.add('${a.name}: não consegui importar. Confira se há espaço livre no aparelho.');
      }
    }
    if (!mounted) return;
    setState(() => _importando = null);
    if (erros.isNotEmpty) {
      _avisar(erros.join('\n'));
    } else if (novos > 0) {
      _avisar(novos == 1 ? 'Livro adicionado.' : '$novos livros adicionados.');
    }
  }

  Future<void> _abrir(Livro l) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => l.tipo == TipoLivro.epub ? LeitorEpub(estante: widget.estante, livro: l) : LeitorPdf(estante: widget.estante, livro: l),
      ),
    );
    widget.estante.mudou();
  }

  Future<void> _opcoes(Livro l) async {
    final o = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(title: Text(l.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar título e autor'), onTap: () => Navigator.pop(c, 'editar')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Remover da estante'), onTap: () => Navigator.pop(c, 'remover')),
        ]),
      ),
    );
    if (!mounted) return;
    if (o == 'editar') {
      final ok = await showDialog<bool>(context: context, builder: (_) => _DialogoEditar(l));
      if (ok == true) {
        await widget.estante.salvarAgora();
        widget.estante.mudou();
      }
    } else if (o == 'remover') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Remover este livro?'),
          content: Text('"${l.titulo}" sai do app, junto com a posição em que você parou. O arquivo original não é apagado.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remover')),
          ],
        ),
      );
      if (ok == true) await widget.estante.remover(l);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.estante,
        builder: (context, _) {
          final livros = widget.estante.ordenados;
          return Scaffold(
            appBar: AppBar(title: const Text('Leitura')),
            floatingActionButton: livros.isEmpty
                ? null
                : FloatingActionButton.extended(
                    onPressed: _importando == null ? _importar : null,
                    icon: const Icon(Icons.add),
                    label: const Text('Adicionar livro'),
                  ),
            body: SafeArea(
              top: false,
              child: Column(children: [
                if (_importando != null) ...[
                  const LinearProgressIndicator(),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Preparando $_importando…', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Cores.suave)),
                  ),
                ],
                Expanded(
                  child: livros.isEmpty
                      ? _Vazia(aoAdicionar: _importando == null ? _importar : null)
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 190,
                            mainAxisSpacing: 18,
                            crossAxisSpacing: 14,
                            mainAxisExtent: 250 + MediaQuery.textScalerOf(context).scale(70),
                          ),
                          itemCount: livros.length,
                          itemBuilder: (_, n) => _CartaoLivro(
                            key: ValueKey(livros[n].id),
                            estante: widget.estante,
                            livro: livros[n],
                            aoAbrir: () => unawaited(_abrir(livros[n])),
                            aoSegurar: () => unawaited(_opcoes(livros[n])),
                          ),
                        ),
                ),
              ]),
            ),
          );
        },
      );
}

class _Vazia extends StatelessWidget {
  const _Vazia({required this.aoAdicionar});
  final VoidCallback? aoAdicionar;
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.auto_stories_outlined, size: 72, color: Cores.ambar),
            const SizedBox(height: 20),
            const Text('Sua estante está vazia', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('Escolha um EPUB ou PDF que já está no aparelho.', textAlign: TextAlign.center, style: TextStyle(color: Cores.suave)),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: aoAdicionar, icon: const Icon(Icons.add), label: const Text('Adicionar livro')),
          ]),
        ),
      );
}

class _CartaoLivro extends StatelessWidget {
  const _CartaoLivro({super.key, required this.estante, required this.livro, required this.aoAbrir, required this.aoSegurar});
  final Estante estante;
  final Livro livro;
  final VoidCallback aoAbrir;
  final VoidCallback aoSegurar;

  @override
  Widget build(BuildContext context) {
    final capa = estante.capaDe(livro);
    final semCapa = Container(
      color: Cores.cartao2,
      padding: const EdgeInsets.all(14),
      alignment: Alignment.center,
      child: Text(livro.titulo, maxLines: 6, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'serif', fontSize: 16)),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: aoAbrir,
      onLongPress: aoSegurar,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: capa == null
                    ? semCapa
                    : Image.file(capa, fit: BoxFit.cover, cacheWidth: (190 * MediaQuery.devicePixelRatioOf(context)).round(), errorBuilder: (_, _, _) => semCapa),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: IconButton(
                tooltip: 'Opções de ${livro.titulo}',
                style: IconButton.styleFrom(backgroundColor: const Color(0x99000000), foregroundColor: Colors.white),
                icon: const Icon(Icons.more_vert, size: 20),
                onPressed: aoSegurar,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(livro.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.2)),
        if (livro.autor.isNotEmpty) Text(livro.autor, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Cores.suave)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: LinearProgressIndicator(value: livro.progresso, minHeight: 4, borderRadius: BorderRadius.circular(2), backgroundColor: Cores.borda)),
          const SizedBox(width: 8),
          Text(porcento(livro.progresso), style: const TextStyle(fontSize: 12, color: Cores.suave)),
        ]),
      ]),
    );
  }
}

class _DialogoEditar extends StatefulWidget {
  const _DialogoEditar(this.livro);
  final Livro livro;
  @override
  State<_DialogoEditar> createState() => _DialogoEditarState();
}

class _DialogoEditarState extends State<_DialogoEditar> {
  late final _titulo = TextEditingController(text: widget.livro.titulo);
  late final _autor = TextEditingController(text: widget.livro.autor);

  @override
  void dispose() {
    _titulo.dispose();
    _autor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Editar livro'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _titulo, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Título')),
            const SizedBox(height: 12),
            TextField(controller: _autor, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Autor')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (_titulo.text.trim().isNotEmpty) widget.livro.titulo = _titulo.text.trim();
              widget.livro.autor = _autor.text.trim();
              Navigator.pop(context, true);
            },
            child: const Text('Salvar'),
          ),
        ],
      );
}
