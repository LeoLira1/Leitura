import 'package:material_ui/material_ui.dart';

import '../epub/modelo.dart';
import 'tema.dart';

/// Devolve o item tocado.
class TelaSumario extends StatefulWidget {
  const TelaSumario({super.key, required this.indice, required this.atual});
  final IndiceEpub indice;
  final int atual;
  @override
  State<TelaSumario> createState() => _TelaSumarioState();
}

class _TelaSumarioState extends State<TelaSumario> {
  static const _altura = 56.0;
  late final _rolagem = ScrollController(initialScrollOffset: (widget.atual - 3).clamp(0, 1 << 30) * _altura);

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sumário')),
        body: ListView.builder(
          controller: _rolagem,
          itemExtent: _altura,
          itemCount: widget.indice.sumario.length,
          itemBuilder: (c, n) {
            final s = widget.indice.sumario[n];
            final aqui = n == widget.atual;
            return ListTile(
              contentPadding: EdgeInsets.only(left: 20.0 + s.nivel.clamp(0, 4) * 18, right: 20),
              selected: aqui,
              title: Text(s.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: s.nivel == 0 ? FontWeight.w600 : FontWeight.w400)),
              trailing: Text('${s.pos ~/ caracteresPorPagina + 1}', style: const TextStyle(color: Cores.suave)),
              onTap: () => Navigator.pop(context, s),
            );
          },
        ),
      );
}
