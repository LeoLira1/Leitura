import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/dados/conta.dart';
import 'package:leitura/dados/marcacao.dart';
import 'package:leitura/dados/registro.dart';
import 'package:leitura/dados/estante.dart';
import 'package:leitura/dados/sincronizador.dart';
import 'package:leitura/epub/modelo.dart';

import 'apoio.dart';

void main() {
  group('preparar', () {
    const t1 = 'O Sr. Bento saiu cedo. Viu os olhos de ressaca, oblíquos. Voltou para casa.';
    const t2 = '— Sério? — perguntou ela. — Muito sério! Acabou.';
    final blocos = [
      const Bloco(tipo: TipoBloco.titulo, ini: 0, texto: 'Capítulo um'),
      const Bloco(tipo: TipoBloco.paragrafo, ini: 11, texto: t1),
      const Bloco(tipo: TipoBloco.imagem, ini: 11 + t1.length),
      const Bloco(tipo: TipoBloco.paragrafo, ini: 12 + t1.length, texto: t2),
    ];
    Escolha de(String texto, {int mais = 0}) {
      final i = 11 + t1.indexOf(texto);
      return prepararMarcacao(blocos, i, i + texto.length + mais)!;
    }

    test('palavra: frase inteira como contexto e sem espaços nas pontas', () {
      final e = de('ressaca');
      expect((e.tipo, e.texto, e.contexto), ('palavra', 'ressaca', 'Viu os olhos de ressaca, oblíquos.'));
      final largo = prepararMarcacao(blocos, e.de - 1, e.ate)!;
      expect((largo.de, largo.ate, largo.texto), (e.de, e.ate, 'ressaca'));
      expect(prepararMarcacao(blocos, e.de - 1, e.de), isNull);
    });

    test('até 3 palavras é palavra; 4 já é trecho, com a frase de antes e a de depois', () {
      expect(de('olhos de ressaca').tipo, 'palavra');
      final e = de('os olhos de ressaca');
      expect(e.tipo, 'trecho');
      expect(e.contexto, 'O Sr. Bento saiu cedo. Viu […] , oblíquos. Voltou para casa.');
    });

    test('trecho entre parágrafos junta os dois e não pega o título como frase', () {
      final e = prepararMarcacao(blocos, 11, 12 + t1.length + t2.indexOf(' — Muito'))!;
      expect(e.texto, '$t1\n— Sério? — perguntou ela.');
      expect(e.contexto, '[…] — Muito sério!');
    });

    test('frases cobrem o parágrafo; abreviação e fala não quebram', () {
      String f(String t, int n) => t.substring(frases(t)[n].$1, frases(t)[n].$2);
      expect(frases(t1).length, 3);
      expect(f(t2, 0), '— Sério? — perguntou ela. ');
      expect(frases('J. K. Rowling escreveu. Fim').length, 2);
      expect(frases('sem ponto'), [(0, 9)]);
    });

    test('texto enorme é cortado, mas o lugar fica inteiro', () {
      final b = [Bloco(tipo: TipoBloco.paragrafo, ini: 0, texto: 'palavra ' * 5000)];
      final e = prepararMarcacao(b, 0, 40000)!;
      expect((e.texto.length, e.ate), (maxTextoMarcacao, 39999));
      expect(prepararMarcacao(b, 20000, 20007)!.contexto.length, lessThan(2100));
    });
  });

  group('sincronizar', () {
    late Directory tmp;
    late DateTime hora;
    late Estante e;
    late ApiFalsa api;
    late Conta conta;
    Registro r() => e.registro;

    Future<Conta> entrar(String p) {
      File('${tmp.path}/conta.json').writeAsStringSync('{"pessoa":"$p","nome":"$p","token":"token-$p"}');
      return Conta.abrir(tmp, api: api);
    }

    Future<Estante> abrir(String pasta) => Estante.abrir(Directory('${tmp.path}/$pasta'), relogio: () => hora);

    void marcar(int de, {Estante? em}) => (em ?? e).registro.marcar(
          livroId: 'L', livro: 'Livro', autor: 'Ana', capitulo: 'Um', pagina: 1, //
          escolha: (de: de, ate: de + 5, tipo: 'palavra', texto: 'texto', contexto: 'Um texto.'),
        );
    /// Começo de cada marcação: "10 20".
    String lugares([Estante? em]) => ([for (final m in (em ?? e).registro.marcacoesDe('L')) m.de]..sort()).join(' ');

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('marcacao');
      hora = DateTime.utc(2027, 1, 14, 2, 30); // 23:30 do dia 13 em Brasília
      api = ApiFalsa();
      e = await abrir('leo');
      conta = await entrar('leo');
    });
    tearDown(() async {
      await r().salvarAgora();
      await e.salvarAgora();
      tmp.deleteSync(recursive: true);
    });

    test('sem internet salva no aparelho; depois envia sem duplicar, mesmo se a resposta se perder', () async {
      api.online = false;
      marcar(10);
      marcar(10); // mesmo lugar
      final s = Sincronizador(conta, e);
      expect(await s.sincronizar(), isFalse);
      await r().salvarAgora();
      e = await abrir('leo'); // fechou e abriu o app
      expect((lugares(), r().pendente), ('10', true));

      api
        ..online = true
        ..perderResposta = true;
      final s2 = Sincronizador(conta, e);
      expect(await s2.sincronizar(), isFalse);
      api.perderResposta = false;
      expect(await s2.sincronizar(), isTrue);
      expect(await s2.sincronizar(), isTrue);
      expect((lugares(), r().pendente, api.marcacoes['leo']!.length), ('10', false, 1));
      final m = api.ativas('leo').single..remove('id');
      expect(m, {
        'livro_id': 'L', 'livro': 'Livro', 'autor': 'Ana', 'capitulo': 'Um', 'pagina': 1, 'inicio': 10, 'fim': 15, //
        'tipo': 'palavra', 'texto': 'texto', 'contexto': 'Um texto.', 'criada_em': '2027-01-13 23:30:00',
      });
      expect(api.sessoes['leo'], isEmpty);
    });

    test('remover sem internet sincroniza depois e pode marcar o mesmo lugar de novo', () async {
      final s = Sincronizador(conta, e);
      marcar(10);
      await s.sincronizar();
      api.online = false;
      r().desmarcar(r().marcacoesDe('L').single);
      expect(lugares(), '');
      await r().salvarAgora();
      e = await abrir('leo');
      expect((lugares(), r().pendente), ('', true));
      marcar(10);
      api.online = true;
      expect(await Sincronizador(conta, e).sincronizar(), isTrue);
      expect((lugares(), api.ativas('leo').length, api.marcacoes['leo']!.length), ('10', 1, 2));
    });

    test('marcar e remover enquanto o servidor responde não se perde', () async {
      final s = Sincronizador(conta, e);
      marcar(10);
      await s.sincronizar();
      marcar(20);
      await s.sincronizar();
      final espera = api.demora = Completer<void>();
      final envio = s.sincronizar();
      marcar(30);
      r().desmarcar(r().marcacoesDe('L').firstWhere((m) => m.de == 10));
      api.demora = null;
      espera.complete();
      expect(await envio, isTrue);
      expect((lugares(), r().pendente), ('20 30', false));
      expect({for (final m in api.ativas('leo')) m['inicio']}, {20, 30});
    });

    test('outro aparelho recebe e remove; mesmo lugar nos dois vira uma só', () async {
      final tablet = await abrir('tablet');
      marcar(10);
      marcar(10, em: tablet);
      marcar(20, em: tablet);
      await Sincronizador(conta, e).sincronizar();
      final st = Sincronizador(conta, tablet);
      await st.sincronizar();
      expect((lugares(tablet), api.ativas('leo').length), ('10 20', 2));
      tablet.registro.desmarcar(tablet.registro.marcacoesDe('L').firstWhere((m) => m.de == 10));
      await st.sincronizar();
      await Sincronizador(conta, e).sincronizar();
      expect(lugares(), '20');
      await tablet.registro.salvarAgora();
      await tablet.salvarAgora();
    });

    test('Leo e Fran separados', () async {
      marcar(10);
      await Sincronizador(conta, e).sincronizar();
      final f = await abrir('fran');
      final sf = Sincronizador(await entrar('fran'), f);
      await sf.sincronizar();
      expect(lugares(f), '');
      marcar(99, em: f);
      await sf.sincronizar();
      await Sincronizador(conta, e).sincronizar();
      expect((lugares(), lugares(f)), ('10', '99'));
      await f.registro.salvarAgora();
      await f.salvarAgora();
    });

    test('registro de versão antiga, sem marcações, abre com o histórico inteiro', () async {
      await r().salvarAgora();
      final arq = File('${tmp.path}/leo/registro.json');
      final j = jsonDecode(arq.readAsStringSync()) as Map<String, dynamic>
        ..remove('marcacoes')
        ..remove('marcacoes_removidas')
        ..['meta'] = 55;
      arq.writeAsStringSync(jsonEncode(j));
      e = await abrir('leo');
      expect((r().meta, lugares()), (55, ''));
    });
  });
}
