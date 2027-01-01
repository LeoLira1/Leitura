import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../dados/conta.dart';
import '../dados/estante.dart';
import '../dados/registro.dart';
import '../dados/sincronizador.dart';
import '../epub/modelo.dart';
import 'leitor_epub.dart';
import 'leitor_pdf.dart';
import 'tela_entrada.dart';
import 'tela_progresso.dart';
import 'tema.dart';

class TelaEstante extends StatefulWidget {
  const TelaEstante({super.key, required this.estante, required this.conta, required this.sincronizador});
  final Estante estante;
  final Conta conta;
  final Sincronizador sincronizador;
  @override
  State<TelaEstante> createState() => TelaEstanteState();
}

class TelaEstanteState extends State<TelaEstante> {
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

  /// Abre o livro pedido de fora do app. Se ele já está aberto, fica como está; se não está aqui, mostra a estante.
  void abrirPedido(String id) {
    if (widget.estante.cronometro?.livro.id == id) return;
    Navigator.popUntil(context, (r) => r.isFirst);
    final l = widget.estante.livros.where((l) => l.id == id).firstOrNull;
    if (l != null) unawaited(_abrir(l));
  }

  Future<void> _abrir(Livro l) async {
    final estante = widget.estante;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => l.tipo == TipoLivro.epub ? LeitorEpub(estante: widget.estante, livro: l) : LeitorPdf(estante: widget.estante, livro: l),
      ),
    );
    estante.cronometro?.encerrar();
    // Se o acesso caiu durante a leitura, esta tela já deu lugar à de entrada.
    if (!mounted) return;
    widget.estante.mudou();
    unawaited(widget.sincronizador.sincronizar());
  }

  /// Título, autor ou "terminado" mudaram.
  Future<void> _guardar(Livro l) async {
    await widget.estante.salvarAgora();
    widget.estante
      ..registro.anotarLivro(l.paraServidor())
      ..mudou();
    unawaited(widget.sincronizador.sincronizar());
  }

  void _verProgresso() => unawaited(Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => TelaProgresso(nome: widget.conta.nome, registro: widget.estante.registro, sincronizador: widget.sincronizador)),
      ));

  Future<void> _sair() async {
    final pendente = widget.estante.registro.pendente;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sair deste aparelho?'),
        content: Text('Os livros e a leitura de ${widget.conta.nome} continuam guardados aqui e voltam ao entrar de novo.'
            '${pendente ? ' O que falta sincronizar será enviado nessa hora.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sair')),
        ],
      ),
    );
    if (ok == true) await widget.conta.sair();
  }

  Future<void> _trocarPin() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => TelaTrocarPin(conta: widget.conta)));
    if (ok == true && mounted) _avisar('PIN trocado. Outros aparelhos precisam entrar de novo.');
  }

  Future<void> _opcoes(Livro l) async {
    final o = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(title: Text(l.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar título e autor'), onTap: () => Navigator.pop(c, 'editar')),
          ListTile(
            leading: Icon(l.terminadoEm == null ? Icons.check_circle_outline : Icons.undo),
            title: Text(l.terminadoEm == null ? 'Marcar como terminado' : 'Desmarcar como terminado'),
            onTap: () => Navigator.pop(c, 'terminado'),
          ),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Remover da estante'), onTap: () => Navigator.pop(c, 'remover')),
        ]),
      ),
    );
    if (!mounted) return;
    if (o == 'editar') {
      final ok = await showDialog<bool>(context: context, builder: (_) => _DialogoEditar(l));
      if (ok == true) await _guardar(l);
    } else if (o == 'terminado') {
      l
        ..terminadoEm = l.terminadoEm == null ? DateTime.now() : null
        ..abertoEm = DateTime.now();
      await _guardar(l);
    } else if (o == 'remover') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Remover este livro?'),
          content: Text('"${l.titulo}" sai do app, junto com a posição em que você parou. O arquivo original e os minutos já registrados não são apagados.'),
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
            appBar: AppBar(
              title: const Text('Leitura'),
              actions: [
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Conta de ${widget.conta.nome}',
                  onSelected: (f) => f(),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: _verProgresso, child: const Text('Progresso')),
                    PopupMenuItem(value: () => unawaited(_trocarPin()), child: const Text('Trocar PIN')),
                    PopupMenuItem(value: () => unawaited(_sair()), child: const Text('Sair')),
                    const PopupMenuItem(enabled: false, height: 36, child: Text(versaoApp, style: TextStyle(fontSize: 12, color: Cores.suave))),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.account_circle_outlined, size: 22),
                      const SizedBox(width: 6),
                      Text(widget.conta.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ],
            ),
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
                _Hoje(registro: widget.estante.registro, aoTocar: _verProgresso),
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

/// Minutos de hoje sobre a meta. Tocar abre o progresso.
class _Hoje extends StatelessWidget {
  const _Hoje({required this.registro, required this.aoTocar});
  final Registro registro;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: registro,
        builder: (_, _) {
          final r = registro.resumo();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Material(
              color: Cores.cartao,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: aoTocar,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: '${r.hoje.minutos}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                          TextSpan(
                            text: ' de ${registro.meta} min hoje${r.seguidos > 0 ? '  ·  ${contar(r.seguidos, 'dia seguido', 'dias seguidos')}' : ''}',
                            style: const TextStyle(color: Cores.suave),
                          ),
                        ])),
                        const SizedBox(height: 10),
                        BarraMeta(minutos: r.hoje.minutos, meta: registro.meta),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, color: Cores.suave),
                  ]),
                ),
              ),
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
        if (livro.terminadoEm != null)
          const Row(children: [
            Icon(Icons.check_circle, size: 14, color: Cores.ambar),
            SizedBox(width: 4),
            Text('Terminado', style: TextStyle(fontSize: 12, color: Cores.suave)),
          ])
        else if (livro.autor.isNotEmpty) Text(livro.autor, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Cores.suave)),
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
