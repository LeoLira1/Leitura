import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/epub/modelo.dart';
import 'package:leitura/epub/paginador.dart';
import 'package:material_ui/material_ui.dart';

import 'apoio.dart';

void main() {
  setUpAll(carregarFontes);

  final blocos = <Bloco>[];
  var p = 0;
  for (var i = 0; i < 60; i++) {
    final t = i % 15 == 0 ? 'Título $i' : (frase(i) * (1 + i % 9)).trimRight();
    blocos.add(Bloco(tipo: i % 15 == 0 ? TipoBloco.titulo : TipoBloco.paragrafo, nivel: i % 15 == 0 ? 1 : 0, ini: p, texto: t));
    p += t.length;
  }
  EstiloTexto estilo(double tam, double esp, [Size c = const Size(340, 620)]) => EstiloTexto(tamanho: tam, espacamento: esp, cor: Colors.black, coluna: c);

  test('todo o texto aparece uma vez só, em qualquer letra, espaçamento e tela', () async {
    for (final e in [estilo(13, 1.2), estilo(19, 1.5), estilo(34, 2.2), estilo(20, 1.6, const Size(500, 900)), estilo(34, 2.2, const Size(300, 130))]) {
      final s = (await paginar(blocos, e, Directory.systemTemp))!;
      var fim = 0;
      for (final c in s.colunas) {
        expect(c.ini, fim);
        expect(c.fim, greaterThan(c.ini));
        fim = c.fim;
        for (final f in c.fatias) {
          expect(f.y + f.altura, lessThanOrEqualTo(e.coluna.height + 1));
          // Cada fatia começa e termina exatamente entre duas linhas do texto desenhado.
          final h = f.pintor!.height / f.pintor!.computeLineMetrics().length;
          for (final v in [f.topo / h, (f.topo + f.altura) / h]) {
            expect(v, closeTo(v.roundToDouble(), 0.001));
          }
        }
      }
      expect(fim, p);
      expect(s.colunas.map((c) => c.texto.toString().replaceAll('\n', '')).join(), blocos.map((b) => b.texto).join());
      s.descartar();
    }
  });

  test('a mesma posição é achada depois de trocar a letra', () async {
    const pos = 5432;
    for (final t in [13.0, 19.0, 34.0]) {
      final s = (await paginar(blocos, estilo(t, 1.5), Directory.systemTemp))!;
      final c = s.colunas[s.colunaDe(pos)];
      expect(pos, inInclusiveRange(c.ini, c.fim - 1));
      s.descartar();
    }
  });

  test('título não fica sozinho no fim da página', () async {
    for (var t = 14.0; t < 30; t++) {
      final s = (await paginar(blocos, estilo(t, 1.5), Directory.systemTemp))!;
      for (final c in s.colunas) {
        expect(c.texto.toString().trim().split('\n').last, isNot(startsWith('Título')), reason: 'letra $t');
      }
      s.descartar();
    }
  });
}
