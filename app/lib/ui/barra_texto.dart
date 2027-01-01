import 'package:material_ui/material_ui.dart';

import 'tema.dart';

const alturaBarraTexto = 52.0;

/// Barra pequena que aparece junto de um trecho do livro.
class BarraTexto extends StatelessWidget {
  const BarraTexto({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Cores.cartao2,
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// Botão da barra. Com a letra do celular aumentada, o nome encolhe em vez de quebrar a linha.
class BotaoBarra extends StatelessWidget {
  const BotaoBarra({super.key, required this.icone, required this.nome, required this.aoTocar});
  final IconData icone;
  final String nome;
  final VoidCallback aoTocar;

  @override
  Widget build(BuildContext context) => Expanded(
        child: TextButton.icon(
          icon: Icon(icone, size: 20),
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(nome, maxLines: 1, softWrap: false)),
          onPressed: aoTocar,
        ),
      );
}

/// Única opção de um trecho já marcado.
class BarraRemover extends StatelessWidget {
  const BarraRemover({super.key, required this.aoRemover});
  final VoidCallback aoRemover;
  static const largura = 128.0;

  @override
  Widget build(BuildContext context) => BarraTexto(children: [BotaoBarra(icone: Icons.bookmark_remove_outlined, nome: 'Remover', aoTocar: aoRemover)]);
}
