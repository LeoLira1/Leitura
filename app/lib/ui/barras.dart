import 'package:material_ui/material_ui.dart';

import 'tema.dart';

/// Barras de cima e de baixo que aparecem por cima da página, sem mudar a divisão do texto.
class BarrasLeitor extends StatelessWidget {
  const BarrasLeitor({super.key, required this.visiveis, required this.titulo, required this.acoes, required this.rodape});
  final bool visiveis;
  final String titulo;
  final List<Widget> acoes;
  final Widget rodape;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !visiveis,
        child: ExcludeSemantics(
          excluding: !visiveis,
          child: AnimatedOpacity(
            opacity: visiveis ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: Column(children: [
              Material(
                color: Cores.cartao,
                child: SafeArea(
                  bottom: false,
                  child: SizedBox(
                    height: 56,
                    child: Row(children: [
                      IconButton(tooltip: 'Voltar à estante', icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.maybePop(context)),
                      Expanded(
                        child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                      ...acoes,
                    ]),
                  ),
                ),
              ),
              const Spacer(),
              Material(
                color: Cores.cartao,
                child: SafeArea(top: false, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14), child: rodape)),
              ),
            ]),
          ),
        ),
      );
}
