import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/epub/conversor.dart';
import 'package:leitura/epub/css.dart';
import 'package:leitura/epub/imagem.dart';
import 'package:leitura/epub/modelo.dart';

import 'apoio.dart';

late Directory tmp;

({DadosEpub dados, IndiceEpub indice, List<Bloco> blocos}) converter([Map<String, Object> mudar = const {}]) {
  final f = File('${tmp.path}/l.epub')..writeAsBytesSync(epub(mudar));
  final pasta = '${tmp.path}/saida';
  final d = converterEpub(f.path, pasta);
  final i = IndiceEpub.fromJson(jsonDecode(File('$pasta/indice.json').readAsStringSync()) as Map<String, dynamic>)!;
  final b = [
    for (var n = 0; n < i.secoes.length; n++)
      ...(jsonDecode(File('$pasta/s$n.json').readAsStringSync()) as List).map((x) => Bloco.fromJson(x as Map<String, dynamic>)),
  ];
  return (dados: d, indice: i, blocos: b);
}

Matcher erroCom(String t) => throwsA(isA<ErroLivro>().having((e) => e.mensagem, 'mensagem', contains(t)));

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('leitura'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('título, autor, capa e posições sem buraco', () {
    final r = converter();
    expect(r.dados.titulo, 'O Livro de Teste');
    expect(r.dados.autor, 'Ana Souza');
    expect(File('${tmp.path}/saida/${r.dados.capa}').readAsBytesSync(), png);
    var p = 0;
    for (final b in r.blocos) {
      expect(b.ini, p);
      p = b.fim;
    }
    expect(r.indice.total, p);
    expect(r.indice.secoes.map((s) => s.tamanho).reduce((a, b) => a + b), p);
  });

  test('formatação por tag e por classe, lista, imagem e texto escondido', () {
    final b = converter().blocos;
    expect(b[0].tipo, TipoBloco.titulo);
    expect(b[1].texto, 'Texto com negrito e itálico.1');
    String trecho(int e) => b[1].trechos.where((t) => t.estilo == e).map((t) => b[1].texto.substring(t.ini, t.fim)).join();
    expect(trecho(Trecho.negrito), 'negrito');
    expect(trecho(Trecho.italico), 'itálico');
    expect(trecho(Trecho.pequeno), '1');
    expect(b[2].alinhamento, Alinhamento.centro);
    expect(b[3].texto, '• Primeiro');
    expect(b[4].texto, '• Segundo');
    expect(b[4].tipo, TipoBloco.item);
    expect((b[5].tipo, b[5].largura, b[5].altura, b[5].tamanho), (TipoBloco.imagem, 2, 3, 1));
    expect(b[6].tipo, TipoBloco.paragrafo);
    expect(b.any((x) => x.texto.contains('Escondido')), isFalse);
  });

  test('sumário aponta para o lugar certo, inclusive no meio do capítulo', () {
    final r = converter();
    final s = r.indice.sumario;
    expect(s.map((x) => '${x.nivel} ${x.titulo}'), ['0 Capítulo um', '0 Capítulo dois', '1 O meio', '0 Capítulo três']);
    for (final x in s) {
      expect(r.blocos.firstWhere((b) => b.ini == x.pos).texto, x.titulo);
    }
    expect(r.indice.itemAtual(s[2].pos + 10), 2);
    expect(r.indice.secaoDe(s[1].pos), 1);
    expect(r.indice.secaoDe(s[1].pos - 1), 0);
  });

  test('EPUB 2: sumário NCX e capa por meta', () {
    final r = converter({
      'OEBPS/livro.opf': '''<package xmlns="http://www.idpf.org/2007/opf"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Antigo</dc:title><meta name="cover" content="img"/></metadata>
<manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/><item id="c2" href="texto/cap2.xhtml" media-type="application/xhtml+xml"/><item id="img" href="img/capa.png" media-type="image/png"/></manifest>
<spine toc="ncx"><itemref idref="c2"/></spine></package>''',
      'OEBPS/toc.ncx': '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint><navLabel><text>Dois</text></navLabel><content src="texto/cap2.xhtml"/>'
          '<navPoint><navLabel><text>Meio</text></navLabel><content src="texto/cap2.xhtml#meio"/></navPoint></navPoint></navMap></ncx>',
    });
    expect(r.indice.sumario.map((x) => '${x.nivel} ${x.titulo}'), ['0 Dois', '1 Meio']);
    expect(r.indice.sumario[1].pos, greaterThan(1000));
    expect(r.dados.capa, isNotNull);
  });

  test('sem sumário usa os títulos', () {
    final r = converter({'OEBPS/nav.xhtml': '<html/>'});
    expect(r.indice.sumario.map((x) => x.titulo), ['Capítulo um', 'Capítulo dois', 'O meio', 'Capítulo três']);
  });

  test('capítulo gigante é dividido sem perder texto', () {
    final antes = converter().indice;
    final r = converter({'OEBPS/texto/cap3.xhtml': pagina(paragrafos(0, 900))});
    expect(r.indice.secoes.length, greaterThan(antes.secoes.length + 3));
    expect(r.indice.secoes.every((s) => s.tamanho < 61000), isTrue);
    final t = r.blocos.map((b) => b.texto).join();
    expect([for (var i = 0; i < 900; i++) t.contains('número ${i + 2000} de')].every((x) => x), isTrue);
  });

  test('livro com DRM é recusado; fonte embaralhada não', () {
    String enc(String a) => '<encryption xmlns="urn:x"><EncryptedData><EncryptionMethod Algorithm="$a"/></EncryptedData></encryption>';
    expect(() => converter({'META-INF/encryption.xml': enc('http://www.w3.org/2001/04/xmlenc#aes128-cbc')}), erroCom('DRM'));
    expect(converter({'META-INF/encryption.xml': enc('http://www.idpf.org/2008/embedding')}).indice.total, greaterThan(0));
  });

  test('arquivo que não é EPUB explica o motivo', () {
    final f = File('${tmp.path}/x.epub')..writeAsStringSync('PK isto não é zip');
    expect(() => converterEpub(f.path, '${tmp.path}/s'), throwsA(isA<ErroLivro>()));
    expect(() => converter({'OEBPS/livro.opf': '<package'}), erroCom('danificado'));
  });

  test('caminhos, codificação, CSS e medidas', () {
    expect(resolverCaminho('OEBPS/texto/c1.xhtml', '../img/a%20b.jpg'), 'OEBPS/img/a b.jpg');
    expect(resolverCaminho('c1.xhtml', './c2.xhtml'), 'c2.xhtml');
    expect(decodificar([0xFF, 0xFE, 0xE9, 0x00]), 'é');
    expect(decodificar(latin1.encode('<?xml version="1.0" encoding="iso-8859-1"?>é')), endsWith('é'));
    final css = FolhaCss()..adicionar('@media x { .a { font-weight: bold } } .b{font-weight:700;font-size:150%} div .c{font-style:italic}');
    expect(css.estilo('p', ['b'], 'font-style: italic').negrito, isTrue);
    expect(css.estilo('p', ['b'], null).escala, 1.5);
    expect(css.estilo('p', ['c'], null).italico, isNull);
    final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC0, 0, 17, 8, 1, 0, 2, 0, 3, ...List.filled(20, 0)]);
    expect(medirImagem(jpg), (largura: 512, altura: 256, ext: 'jpg'));
    expect(medirImagem(png), (largura: 2, altura: 3, ext: 'png'));
  });
}
