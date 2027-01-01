import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/dados/estante.dart';
import 'package:leitura/epub/modelo.dart';

import 'apoio.dart';

void main() {
  late Directory tmp;
  final arquivo = epub();
  setUp(() => tmp = Directory.systemTemp.createTempSync('leitura'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('importa, guarda e reabre no mesmo ponto', () async {
    var e = await Estante.abrir(pasta: tmp);
    final l = await e.importar('arquivo.epub', emPedacos(arquivo));
    expect((l.titulo, l.autor, l.tipo), ('O Livro de Teste', 'Ana Souza', TipoLivro.epub));
    expect(e.arquivoDe(l).readAsBytesSync(), arquivo);
    l
      ..pos = 4321
      ..progresso = 0.4;
    e.ajustes
      ..tamanho = 25
      ..tema = TemaLeitura.escuro;
    await e.salvar();

    e = await Estante.abrir(pasta: tmp);
    expect((e.livros.single.pos, e.livros.single.progresso), (4321, 0.4));
    expect((e.ajustes.tamanho, e.ajustes.tema), (25, TemaLeitura.escuro));
  });

  test('mesmo arquivo não entra duas vezes e arquivo ruim não deixa restos', () async {
    final e = await Estante.abrir(pasta: tmp);
    await e.importar('a.epub', emPedacos(arquivo));
    await expectLater(e.importar('b.epub', emPedacos(arquivo)), throwsA(isA<ErroLivro>()));
    await expectLater(e.importar('foto.jpg', emPedacos(png)), throwsA(isA<ErroLivro>()));
    expect(e.livros.length, 1);
    expect(Directory('${tmp.path}/livros').listSync().length, 1);
    await e.remover(e.livros.single);
    expect(Directory('${tmp.path}/livros').listSync(), isEmpty);
  });

  test('índice de versão antiga é refeito', () async {
    final e = await Estante.abrir(pasta: tmp);
    final l = await e.importar('a.epub', emPedacos(arquivo));
    File('${e.pastaDe(l.id).path}/indice.json').writeAsStringSync('{"versao":0}');
    expect((await e.indiceDe(l)).total, l.total);
  });
}
