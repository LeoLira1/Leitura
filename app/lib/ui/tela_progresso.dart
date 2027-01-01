import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../dados/registro.dart';
import '../dados/sincronizador.dart';
import 'tema.dart';

String contar(int n, String um, String varios) => '$n ${n == 1 ? um : varios}';

/// "45 min", "2 h", "3 h 05".
String duracao(int minutos) {
  if (minutos < 60) return '$minutos min';
  final m = minutos % 60;
  return m == 0 ? '${minutos ~/ 60} h' : '${minutos ~/ 60} h ${'$m'.padLeft(2, '0')}';
}

String paginas(Dia d) => contar(d.paginas.round(), 'página', 'páginas');

class BarraMeta extends StatelessWidget {
  const BarraMeta({super.key, required this.minutos, required this.meta, this.altura = 6});
  final int minutos;
  final int meta;
  final double altura;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: min(1, minutos / meta),
        minHeight: altura,
        borderRadius: BorderRadius.circular(altura / 2),
        backgroundColor: Cores.borda,
      );
}

class TelaProgresso extends StatefulWidget {
  const TelaProgresso({super.key, required this.nome, required this.registro, required this.sincronizador});
  final String nome;
  final Registro registro;
  final Sincronizador sincronizador;
  @override
  State<TelaProgresso> createState() => _TelaProgressoState();
}

class _TelaProgressoState extends State<TelaProgresso> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.sincronizador.sincronizar());
  }

  Future<void> _editarMeta() async {
    final m = await showDialog<int>(context: context, builder: (_) => _DialogoMeta(widget.registro.meta));
    if (m == null) return;
    widget.registro.definirMeta(m);
    unawaited(widget.sincronizador.sincronizar());
  }

  Future<void> _puxar() async {
    final ok = await widget.sincronizador.sincronizar();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Não consegui sincronizar agora. Nada se perde: o app tenta de novo sozinho.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Progresso de ${widget.nome}')),
        body: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: widget.registro,
            builder: (context, _) {
              final g = widget.registro, r = g.resumo(), terminados = g.terminados;
              final faltam = g.meta - r.hoje.minutos;
              return RefreshIndicator(
                onRefresh: _puxar,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                      _Cartao(
                        titulo: 'Hoje',
                        acao: TextButton(onPressed: _editarMeta, child: const Text('Mudar meta')),
                        filho: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text.rich(TextSpan(children: [
                            TextSpan(text: '${r.hoje.minutos}', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w700, height: 1.1)),
                            TextSpan(text: '  de ${g.meta} min', style: const TextStyle(fontSize: 18, color: Cores.suave)),
                          ])),
                          const SizedBox(height: 12),
                          BarraMeta(minutos: r.hoje.minutos, meta: g.meta, altura: 10),
                          const SizedBox(height: 12),
                          Row(children: [
                            if (faltam <= 0) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.check_circle, size: 18, color: Cores.ambar)),
                            Expanded(
                              child: Text('${faltam <= 0 ? 'Meta batida' : 'Faltam $faltam min'}  ·  ${paginas(r.hoje)}', style: const TextStyle(color: Cores.suave)),
                            ),
                          ]),
                        ]),
                      ),
                      _Cartao(
                        titulo: 'Esta semana',
                        acao: Text('${duracao(r.semana.minutos)}  ·  ${paginas(r.semana)}', style: const TextStyle(color: Cores.suave)),
                        filho: GraficoSemana(dias: r.dias, meta: g.meta, hoje: diaDe(dataDe(g.agora())).weekday - 1),
                      ),
                      IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(child: _Numero('Este mês', duracao(r.mes.minutos), paginas(r.mes))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _Numero(
                              'Sequência',
                              contar(r.seguidos, 'dia', 'dias'),
                              r.hoje.segundos >= 60 ? 'Hoje já conta' : (r.seguidos > 0 ? 'Leia hoje para continuar' : 'Leia 1 min para começar'),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      _Cartao(
                        titulo: 'Livros terminados',
                        acao: Text('${terminados.length}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        filho: terminados.isEmpty
                            ? const Text('Ao chegar ao fim de um livro, ele aparece aqui.', style: TextStyle(color: Cores.suave))
                            : Column(children: [
                                for (final (titulo, quando) in terminados.take(30))
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Row(children: [
                                      Expanded(child: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis)),
                                      const SizedBox(width: 12),
                                      Text('${quando.substring(8, 10)}/${quando.substring(5, 7)}/${quando.substring(0, 4)}', style: const TextStyle(fontSize: 13, color: Cores.suave)),
                                    ]),
                                  ),
                              ]),
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(g.pendente ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined, size: 16, color: Cores.suave),
                        const SizedBox(width: 6),
                        Text(
                          g.pendente ? 'Guardado no aparelho, falta sincronizar' : (g.sincronizadoEm == null ? 'Ainda não sincronizou' : 'Tudo sincronizado'),
                          style: const TextStyle(fontSize: 13, color: Cores.suave),
                        ),
                      ]),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      );
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.titulo, required this.filho, this.acao});
  final String titulo;
  final Widget filho;
  final Widget? acao;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Cores.cartao, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600))), ?acao]),
          const SizedBox(height: 10),
          filho,
        ]),
      );
}

class _Numero extends StatelessWidget {
  const _Numero(this.titulo, this.valor, this.detalhe);
  final String titulo;
  final String valor;
  final String detalhe;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Cores.cartao, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(valor, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(detalhe, style: const TextStyle(fontSize: 13, color: Cores.suave)),
        ]),
      );
}

/// Minutos de cada dia, de segunda a domingo, com a linha da meta. Tocar num dia mostra os números dele.
class GraficoSemana extends StatefulWidget {
  const GraficoSemana({super.key, required this.dias, required this.meta, required this.hoje});
  final List<Dia> dias;
  final int meta;
  final int hoje;
  @override
  State<GraficoSemana> createState() => _GraficoSemanaState();
}

class _GraficoSemanaState extends State<GraficoSemana> {
  static const _nomes = ['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'];
  static const _letras = ['S', 'T', 'Q', 'Q', 'S', 'S', 'D'];
  int? _escolhido;

  @override
  Widget build(BuildContext context) {
    const altura = 120.0;
    final n = _escolhido ?? widget.hoje;
    final d = widget.dias[n];
    final maximo = max(widget.meta, widget.dias.map((d) => d.minutos).reduce(max)) * 1.1;
    final nome = '${_nomes[n][0].toUpperCase()}${_nomes[n].substring(1)}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$nome: ${duracao(d.minutos)}  ·  ${paginas(d)}', style: const TextStyle(fontSize: 13, color: Cores.suave)),
      const SizedBox(height: 14),
      SizedBox(
        height: altura,
        child: Stack(children: [
          Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 1, color: Cores.borda)),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  label: '${_nomes[i]}: ${widget.dias[i].minutos} minutos',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _escolhido = i),
                    child: SizedBox(
                      height: altura,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 22,
                          height: widget.dias[i].minutos == 0 ? 0 : max(3, altura * widget.dias[i].minutos / maximo),
                          decoration: BoxDecoration(
                            color: i == n ? Cores.ambar : const Color(0xFFA8783C),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
          Positioned(
            left: 0,
            right: 0,
            bottom: altura * widget.meta / maximo,
            child: IgnorePointer(child: CustomPaint(size: const Size(double.infinity, 1), painter: _Tracejado())),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      ExcludeSemantics(
        child: Row(children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Text(
                _letras[i],
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: i == widget.hoje ? Cores.texto : Cores.suave, fontWeight: i == widget.hoje ? FontWeight.w700 : FontWeight.w400),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        SizedBox(width: 18, child: CustomPaint(size: const Size(18, 1), painter: _Tracejado())),
        const SizedBox(width: 6),
        Text('Meta: ${widget.meta} min por dia', style: const TextStyle(fontSize: 12, color: Cores.suave)),
      ]),
    ]);
  }
}

class _Tracejado extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Cores.suave
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(min(x + 4, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_Tracejado o) => false;
}

class _DialogoMeta extends StatefulWidget {
  const _DialogoMeta(this.meta);
  final int meta;
  @override
  State<_DialogoMeta> createState() => _DialogoMetaState();
}

class _DialogoMetaState extends State<_DialogoMeta> {
  late int _m = widget.meta;

  void _mudar(int v) => setState(() => _m = v.clamp(Registro.metaMin, Registro.metaMax));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Meta diária'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton.filledTonal(tooltip: 'Menos 5 minutos', onPressed: () => _mudar(_m - 5), icon: const Icon(Icons.remove)),
            Text('$_m min', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            IconButton.filledTonal(tooltip: 'Mais 5 minutos', onPressed: () => _mudar(_m + 5), icon: const Icon(Icons.add)),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 8, children: [
            for (final v in const [15, 30, 45, 60]) ChoiceChip(label: Text('$v'), selected: _m == v, showCheckmark: false, onSelected: (_) => _mudar(v)),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, _m), child: const Text('Salvar')),
        ],
      );
}
