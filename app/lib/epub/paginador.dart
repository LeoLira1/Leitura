import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'modelo.dart';

/// Tudo que muda a divisão do texto em páginas.
class EstiloTexto {
  const EstiloTexto({required this.tamanho, required this.espacamento, required this.cor, required this.coluna});
  final double tamanho;
  final double espacamento;
  final Color cor;
  final Size coluna;

  @override
  bool operator ==(Object other) =>
      other is EstiloTexto && other.tamanho == tamanho && other.espacamento == espacamento && other.cor == cor && other.coluna == coluna;
  @override
  int get hashCode => Object.hash(tamanho, espacamento, cor, coluna);
}

/// Pedaço de um bloco dentro da coluna.
class Fatia {
  const Fatia.texto(Bloco this.bloco, TextPainter this.pintor, this.x, this.y, this.topo, this.altura, this.ini, this.fim)
      : imagem = null,
        largura = 0;
  const Fatia.imagem(File this.imagem, this.x, this.y, this.largura, this.altura)
      : bloco = null,
        pintor = null,
        topo = 0,
        ini = 0,
        fim = 0;

  /// Bloco de onde vem o texto e o pedaço dele que aparece aqui (posições dentro do bloco).
  final Bloco? bloco;
  final int ini;
  final int fim;

  final TextPainter? pintor;
  final File? imagem;
  final double x;
  final double y;

  /// Altura, dentro do texto do bloco, em que a fatia começa.
  final double topo;
  final double altura;
  final double largura;
}

class Coluna {
  Coluna(this.ini);
  final int ini;
  late int fim;
  final fatias = <Fatia>[];
  final texto = StringBuffer();

  /// Fatia de texto mais perto de [p] e a posição, dentro do bloco, da letra tocada.
  (Fatia, TextPosition)? _letraEm(Offset p) {
    double distancia(Fatia f) => p.dy < f.y ? f.y - p.dy : max(0, p.dy - f.y - f.altura);
    Fatia? perto;
    for (final f in fatias) {
      if (f.pintor != null && (perto == null || distancia(f) < distancia(perto))) perto = f;
    }
    if (perto == null) return null;
    final y = (p.dy - perto.y).clamp(0.0, perto.altura - 1) + perto.topo;
    return (perto, perto.pintor!.getPositionForOffset(Offset(p.dx - perto.x, y)));
  }

  /// Posição no livro da letra em [p].
  int? posicaoEm(Offset p) {
    final l = _letraEm(p);
    return l == null ? null : l.$1.bloco!.ini + l.$2.offset.clamp(l.$1.ini, l.$1.fim);
  }

  /// Começo e fim, no livro, da palavra em [p]. Um toque no espaço pega a palavra anterior.
  (int, int)? palavraEm(Offset p) {
    final l = _letraEm(p);
    if (l == null) return null;
    final (f, pos) = l;
    final t = f.bloco!.texto;
    var o = pos.offset.clamp(0, t.length - 1);
    while (o > 0 && t[o].trim().isEmpty) {
      o--;
    }
    final w = f.pintor!.getWordBoundary(TextPosition(offset: o));
    return w.start >= w.end ? null : (f.bloco!.ini + w.start, f.bloco!.ini + w.end);
  }

  /// Retângulos do trecho [de, ate) do livro, na ordem da leitura.
  List<Rect> caixas(int de, int ate) => [
        for (final f in fatias)
          if (f.pintor != null)
            for (final c in _caixasDe(f, de, ate)) c.shift(Offset(f.x, f.y - f.topo)),
      ];

  /// Sublinhado do trecho [de, ate), uma linha reta por linha de texto: começo de cada uma e largura.
  List<(Offset, double)> sublinhado(int de, int ate) {
    final r = <(Offset, double)>[];
    for (final f in fatias) {
      final p = f.pintor;
      if (p == null) continue;
      final linhas = <int, (double, double)>{};
      final caixas = _caixasDe(f, de, ate);
      if (caixas.isEmpty) continue;
      // Linhas todas da mesma altura (strut forçado).
      final m = p.computeLineMetrics();
      final h = p.height / m.length;
      for (final c in caixas) {
        linhas.update(c.center.dy ~/ h, (l) => (min(l.$1, c.left), max(l.$2, c.right)), ifAbsent: () => (c.left, c.right));
      }
      final abaixo = m.first.baseline + (p.text!.style!.fontSize! * 0.16);
      for (final l in linhas.entries) {
        // O espaço do fim da linha passa da margem.
        final (esq, dir) = (l.value.$1, min(l.value.$2, p.width));
        if (dir > esq) r.add((Offset(f.x + esq, f.y - f.topo + l.key * h + abaixo), dir - esq));
      }
    }
    return r;
  }

  /// Onde o texto começa e termina na coluna, de cima para baixo. Null se só tem imagem.
  (double, double)? get alturaTexto {
    final t = fatias.where((f) => f.pintor != null);
    return t.isEmpty ? null : (t.first.y, t.last.y + t.last.altura);
  }

  static Iterable<Rect> _caixasDe(Fatia f, int de, int ate) {
    final a = max(f.ini, de - f.bloco!.ini), b = min(f.fim, ate - f.bloco!.ini);
    if (a >= b) return const [];
    return f.pintor!.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b), boxHeightStyle: BoxHeightStyle.max).map((c) => c.toRect());
  }
}

/// Texto do trecho [de, ate) do livro. Parágrafo partido entre colunas sai inteiro, sem quebra no meio.
String textoEntre(Iterable<Coluna> colunas, int de, int ate) {
  final r = StringBuffer();
  Bloco? anterior;
  for (final f in colunas.expand((c) => c.fatias)) {
    final b = f.bloco;
    if (b == null) continue;
    final x = max(f.ini, de - b.ini), y = min(f.fim, ate - b.ini);
    if (x >= y) continue;
    if (anterior != null && anterior != b) r.write('\n');
    r.write(b.texto.substring(x, y));
    anterior = b;
  }
  return r.toString().trim();
}

class SecaoPaginada {
  SecaoPaginada(this.colunas, this._pintores);
  final List<Coluna> colunas;
  final List<TextPainter> _pintores;

  int colunaDe(int pos) {
    var r = 0;
    for (var i = 1; i < colunas.length; i++) {
      if (colunas[i].ini <= pos) r = i;
    }
    return r;
  }

  void descartar() {
    for (final p in _pintores) {
      p.dispose();
    }
  }
}

const _escalaTitulo = [1.0, 1.5, 1.35, 1.2, 1.1, 1.05, 1.0];

/// Divide os blocos de uma seção em colunas do tamanho da tela, quebrando só entre linhas.
/// Trabalha em pedaços curtos para não travar a tela em aparelhos simples. Null = cancelado.
Future<SecaoPaginada?> paginar(List<Bloco> blocos, EstiloTexto e, Directory pasta, {bool Function()? cancelado}) async {
  final largura = e.coluna.width, altura = e.coluna.height;
  final colunas = <Coluna>[Coluna(blocos.first.ini)];
  final pintores = <TextPainter>[];
  final linhaBase = e.tamanho * e.espacamento;
  var y = 0.0;
  final relogio = Stopwatch()..start();

  void novaColuna(int ini) {
    colunas.last.fim = ini;
    colunas.add(Coluna(ini));
    y = 0;
  }

  for (final b in blocos) {
    if (relogio.elapsedMilliseconds > 8) {
      await Future<void>.delayed(Duration.zero);
      if (cancelado?.call() ?? false) {
        SecaoPaginada(colunas, pintores).descartar();
        return null;
      }
      relogio.reset();
    }
    final antes = y == 0
        ? 0.0
        : switch (b.tipo) {
            TipoBloco.titulo => e.tamanho * 1.4,
            TipoBloco.separador || TipoBloco.imagem => e.tamanho,
            TipoBloco.item => e.tamanho * 0.35,
            _ => e.tamanho * 0.6,
          };

    if (b.tipo == TipoBloco.imagem) {
      final f = [1.0, largura / b.largura, altura / b.altura].reduce(min);
      // Imagem grande só é reduzida; pequena fica no tamanho original.
      final w = b.largura * f, h = b.altura * f;
      if (y > 0 && y + antes + h > altura) {
        novaColuna(b.ini);
      } else {
        y += antes;
      }
      colunas.last.fatias.add(Fatia.imagem(File('${pasta.path}/${b.imagem}'), (largura - w) / 2, y, w, h));
      y += h;
      continue;
    }

    final recuo = switch (b.tipo) {
      TipoBloco.citacao || TipoBloco.item => min(b.nivel, 4) * e.tamanho * 1.1,
      _ => 0.0,
    };
    final titulo = b.tipo == TipoBloco.titulo;
    final tam = e.tamanho * (titulo ? _escalaTitulo[b.nivel.clamp(0, 6)] : b.escala);
    final entrelinha = titulo ? 1.3 : e.espacamento;
    final base = TextStyle(
      fontSize: tam,
      height: entrelinha,
      color: e.cor,
      fontFamily: b.tipo == TipoBloco.pre ? 'monospace' : 'serif',
      fontWeight: titulo ? FontWeight.w700 : FontWeight.w400,
      fontStyle: FontStyle.normal,
    );
    final pintor = TextPainter(
      text: TextSpan(style: base, children: _spans(b, tam)),
      textDirection: TextDirection.ltr,
      textAlign: switch (b.alinhamento) {
        Alinhamento.centro => TextAlign.center,
        Alinhamento.direita => TextAlign.right,
        Alinhamento.normal => titulo || b.tipo == TipoBloco.pre ? TextAlign.left : TextAlign.justify,
      },
      // Linhas todas da mesma altura, mesmo com sobrescrito ou emoji no meio.
      strutStyle: StrutStyle(fontSize: tam, height: entrelinha, fontFamily: 'serif', forceStrutHeight: true),
    )..layout(minWidth: largura - recuo, maxWidth: largura - recuo);
    pintores.add(pintor);

    // As linhas são todas iguais (strut forçado). A altura de computeLineMetrics vem arredondada e,
    // somada num parágrafo longo, cortaria o texto no meio de uma linha.
    final nLinhas = pintor.computeLineMetrics().length;
    final h = pintor.height / nLinhas;
    // Título não fica sozinho no pé da página.
    final reserva = titulo ? pintor.height + linhaBase * 2 : h;
    if (y > 0 && y + antes + reserva > altura) {
      novaColuna(b.ini);
    } else {
      y += antes;
    }

    var topo = 0.0; // começo da fatia atual
    var acumulado = 0.0;
    var iniFatia = 0;
    void fatiar(int fimTexto) {
      if (acumulado <= topo) return;
      colunas.last.fatias.add(Fatia.texto(b, pintor, recuo, y, topo, acumulado - topo, iniFatia, fimTexto));
      colunas.last.texto.writeln(b.texto.substring(iniFatia, fimTexto));
      y += acumulado - topo;
      topo = acumulado;
      iniFatia = fimTexto;
    }

    for (var n = 0; n < nLinhas; n++) {
      // 0,5 de folga: soma de alturas quebradas pode passar por um fio.
      if (acumulado > topo && y + (acumulado - topo) + h > altura + 0.5) {
        final p = pintor.getPositionForOffset(Offset(0, acumulado + h / 2));
        final corte = max(iniFatia, pintor.getLineBoundary(p).start);
        fatiar(corte);
        novaColuna(b.ini + corte);
      }
      acumulado = (n + 1) * h;
    }
    fatiar(b.texto.length);
  }
  colunas.last.fim = blocos.last.fim;
  return SecaoPaginada(colunas, pintores);
}

List<TextSpan> _spans(Bloco b, double tam) {
  final r = <TextSpan>[];
  var i = 0;
  for (final t in b.trechos) {
    if (t.ini > i) r.add(TextSpan(text: b.texto.substring(i, t.ini)));
    r.add(TextSpan(
      text: b.texto.substring(t.ini, t.fim),
      style: TextStyle(
        fontWeight: t.estilo & Trecho.negrito != 0 ? FontWeight.w700 : null,
        fontStyle: t.estilo & Trecho.italico != 0 ? FontStyle.italic : null,
        fontSize: t.estilo & Trecho.pequeno != 0 ? tam * 0.72 : null,
      ),
    ));
    i = t.fim;
  }
  if (i < b.texto.length) r.add(TextSpan(text: b.texto.substring(i)));
  return r;
}

/// Sublinhado das marcações: visível nos três papéis sem chamar atenção.
const corSublinhado = Color(0xB3E08A1E);

/// Desenha uma coluna já dividida.
class ColunaTexto extends StatelessWidget {
  const ColunaTexto(this.coluna, {super.key, this.selecao, this.corSelecao = Colors.transparent, this.marcacoes = const []});
  final Coluna coluna;

  /// Trecho marcado, em posições do livro.
  final (int, int)? selecao;
  final Color corSelecao;

  /// Trechos sublinhados, em posições do livro.
  final List<(int, int)> marcacoes;

  @override
  Widget build(BuildContext context) => Semantics(
        label: coluna.texto.toString(),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _PintorColuna(coluna, selecao, corSelecao, marcacoes))),
          for (final f in coluna.fatias)
            if (f.imagem != null)
              Positioned(
                left: f.x,
                top: f.y,
                width: f.largura,
                height: f.altura,
                child: Image.file(
                  f.imagem!,
                  fit: BoxFit.contain,
                  cacheWidth: max(1, (f.largura * MediaQuery.devicePixelRatioOf(context)).round()),
                  errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
        ]),
      );
}

class _PintorColuna extends CustomPainter {
  _PintorColuna(this.coluna, this.selecao, this.corSelecao, this.marcacoes);
  final Coluna coluna;
  final (int, int)? selecao;
  final Color corSelecao;
  final List<(int, int)> marcacoes;

  @override
  void paint(Canvas canvas, Size size) {
    final s = selecao;
    if (s != null) {
      final tinta = Paint()..color = corSelecao;
      for (final c in coluna.caixas(s.$1, s.$2)) {
        canvas.drawRect(c, tinta);
      }
    }
    for (final f in coluna.fatias) {
      final p = f.pintor;
      if (p == null) continue;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(-20, f.y, size.width + 40, f.altura));
      p.paint(canvas, Offset(f.x, f.y - f.topo));
      canvas.restore();
    }
    final traco = Paint()
      ..color = corSublinhado
      ..strokeWidth = 1.2;
    for (final m in marcacoes) {
      for (final (o, largura) in coluna.sublinhado(m.$1, m.$2)) {
        canvas.drawLine(o, o.translate(largura, 0), traco);
      }
    }
  }

  @override
  bool shouldRepaint(_PintorColuna o) => o.coluna != coluna || o.selecao != selecao || o.corSelecao != corSelecao || !listEquals(o.marcacoes, marcacoes);
}
