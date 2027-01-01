import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/dados/conta.dart';
import 'package:leitura/dados/cronometro.dart';
import 'package:leitura/dados/estante.dart';
import 'package:leitura/dados/registro.dart';
import 'package:leitura/dados/sincronizador.dart';

import 'apoio.dart';

void main() {
  late Directory tmp;
  late DateTime hora;
  late Estante e;
  late Livro livro;
  late ApiFalsa api;
  late Conta conta;

  Livro novo(String id, {TipoLivro tipo = TipoLivro.epub, int total = 30000}) =>
      Livro(id: id, tipo: tipo, titulo: 'Livro $id', total: total, adicionadoEm: DateTime(2027))..abertoEm = DateTime(2027);

  Future<void> reabrir() async => e = await Estante.abrir(tmp, relogio: () => hora);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('registro');
    hora = DateTime.utc(2027, 1, 13, 15); // quarta, 12:00 em Brasília
    await reabrir();
    e.livros.add(livro = novo('L'));
    api = ApiFalsa();
    File('${tmp.path}/conta.json').writeAsStringSync('{"pessoa":"leo","nome":"Leo","token":"token-leo"}');
    conta = await Conta.abrir(tmp, api: api);
  });
  tearDown(() async {
    await e.registro.salvarAgora();
    await e.salvarAgora();
    tmp.deleteSync(recursive: true);
  });

  void passa({int min = 0, int seg = 0}) => hora = hora.add(Duration(minutes: min, seconds: seg));
  Dia hoje() => e.registro.resumo().hoje;

  /// Lê [n] páginas, um minuto cada, a partir da página [de].
  void ler(int n, {int de = 0, Livro? l}) {
    final c = Cronometro(e, l ?? livro);
    for (var i = de; i < de + n; i++) {
      c.mostrou(i * 1500, (i + 1) * 1500, i * 1500);
      passa(min: 1);
      c.tocou();
    }
    c.encerrar();
  }

  test('sessão guarda livro, horários, minutos e posições', () {
    ler(3);
    final s = e.registro.sessoes.single.paraServidor()..remove('id');
    expect(s, {
      'livro_id': 'L', 'inicio': '2027-01-13 12:00:00', 'fim': '2027-01-13 12:03:00', 'segundos': 180, //
      'pos_inicial': 0, 'pos_final': 3000, 'trechos': [[0, 4500]],
    });
  });

  test('pausa 3 min depois do último toque e continua ao tocar', () {
    final c = Cronometro(e, livro)..mostrou(0, 1500, 0);
    passa(min: 20);
    c.tocou();
    passa(min: 1);
    c.encerrar();
    expect(hoje().segundos, 4 * 60);
    expect(e.registro.sessoes.length, 1);
  });

  test('fora do app ou com a tela apagada não conta; volta depois de muito tempo é outra sessão', () {
    final c = Cronometro(e, livro);
    passa(min: 1);
    c.saiu();
    passa(min: 10);
    c.voltou();
    passa(min: 1);
    c.saiu();
    expect((hoje().segundos, e.registro.sessoes.length), (120, 1));
    passa(min: 45);
    c.voltou();
    passa(min: 1);
    c.encerrar();
    expect((hoje().segundos, e.registro.sessoes.length), (180, 2));
  });

  test('à meia-noite de Brasília a sessão é dividida entre os dois dias', () {
    hora = DateTime.utc(2027, 1, 14, 2, 59); // 23:59 do dia 13
    final c = Cronometro(e, livro)..mostrou(0, 1500, 0);
    passa(min: 2, seg: 30);
    c.encerrar();
    final d = e.registro.porDia;
    expect((d['2027-01-13']!.segundos, d['2027-01-14']!.segundos), (60, 90));
    expect(e.registro.sessoes.first.paraServidor()['fim'], '2027-01-14 00:00:00');
    expect(d['2027-01-13']!.paginas + d['2027-01-14']!.paginas, 1);
  });

  test('abrir e fechar não registra; reler soma minutos, não páginas', () {
    final c = Cronometro(e, livro)..mostrou(0, 1500, 0);
    passa(seg: 8);
    c.encerrar();
    expect(e.registro.sessoes, isEmpty);
    ler(2);
    ler(2);
    expect((hoje().minutos, hoje().paginas), (4, 2));
  });

  test('relógio do celular atrasado no meio da leitura não cria tempo negativo', () {
    final c = Cronometro(e, livro);
    passa(min: 1);
    c.tocou();
    hora = hora.subtract(const Duration(hours: 2));
    c.tocou();
    passa(min: 1);
    c.encerrar();
    expect(hoje().segundos, 120);
  });

  test('livro termina ao ler o fim; pular direto para o fim não termina', () {
    livro.progresso = 1;
    ler(1, de: 19);
    expect(livro.terminadoEm, isNull);
    ler(12);
    expect(livro.terminadoEm, isNull);
    ler(1, de: 19);
    expect(livro.terminadoEm, isNotNull);
    expect(e.registro.terminados.single, ('Livro L', '2027-01-13 12:14:00'));
  });

  test('sem internet guarda; depois sincroniza sem duplicar, mesmo se a resposta se perder', () async {
    api.online = false;
    ler(3);
    final s = Sincronizador(conta, e);
    expect(await s.sincronizar(), isFalse);
    await e.registro.salvarAgora();
    await reabrir();
    expect((hoje().segundos, hoje().paginas, e.registro.pendente), (180, 3, true));

    api
      ..online = true
      ..perderResposta = true;
    final s2 = Sincronizador(conta, e);
    expect(await s2.sincronizar(), isFalse);
    expect(await s2.sincronizar(), isFalse);
    expect((hoje().segundos, hoje().paginas), (180, 3));
    api.perderResposta = false;
    expect(await s2.sincronizar(), isTrue);
    expect(await s2.sincronizar(), isTrue);
    expect((hoje().segundos, hoje().paginas, e.registro.sessoes.length), (180, 3, 0));
    expect(api.sessoes['leo']!.length, 1);
  });

  test('sincronizar no meio da leitura: a sessão cresce sem contar duas vezes', () async {
    final s = Sincronizador(conta, e);
    final c = Cronometro(e, livro)..mostrou(0, 1500, 0);
    passa(min: 1);
    c.saiu();
    await s.sincronizar();
    c
      ..voltou()
      ..mostrou(1500, 3000, 1500);
    passa(min: 1);
    c.saiu();
    expect((hoje().segundos, hoje().paginas), (120, 2));
    // Cresce de novo enquanto o servidor ainda está respondendo.
    final espera = api.demora = Completer<void>();
    final envio = s.sincronizar();
    c
      ..voltou()
      ..mostrou(3000, 4500, 3000);
    passa(min: 1);
    c.encerrar();
    api.demora = null;
    espera.complete();
    expect(await envio, isTrue);
    expect((hoje().segundos, hoje().paginas, e.registro.pendente), (180, 3, false));
    expect(api.sessoes['leo']!.values.single['segundos'], 180);
  });

  test('dois aparelhos da mesma pessoa somam; páginas iguais contam uma vez', () async {
    ler(3);
    await Sincronizador(conta, e).sincronizar();
    final outra = Directory('${tmp.path}/tablet')..createSync();
    final celular = e;
    e = await Estante.abrir(outra, relogio: () => hora);
    e.livros.add(novo('L'));
    final s = Sincronizador(conta, e);
    await s.sincronizar();
    expect(hoje().segundos, 180);
    ler(4, l: e.livros.single);
    await s.sincronizar();
    expect((hoje().segundos, hoje().paginas), (420, 4));
    await e.registro.salvarAgora();
    await e.salvarAgora();
    e = celular;
    await Sincronizador(conta, e).sincronizar();
    expect((hoje().segundos, hoje().paginas), (420, 4));
  });

  test('meta mudada sem internet vale na hora e vai depois', () async {
    api.online = false;
    expect(e.registro.meta, 30);
    e.registro.definirMeta(45);
    await Sincronizador(conta, e).sincronizar();
    expect((e.registro.meta, api.metas['leo']), (45, 30));
    api.online = true;
    await Sincronizador(conta, e).sincronizar();
    expect((e.registro.meta, api.metas['leo'], api.metas['fran']), (45, 45, 30));
    api.metas['leo'] = 20; // mudou em outro aparelho
    await Sincronizador(conta, e).sincronizar();
    expect(e.registro.meta, 20);
  });

  test('dias seguidos: 1 minuto conta; hoje sem ler ainda não quebra', () async {
    void dia(String d, int seg) => api.sessoes['leo']![d] = {'inicio': '$d 10:00:00', 'segundos': seg, 'paginas': 0.0};
    dia('2027-01-09', 600);
    dia('2027-01-10', 59); // menos de 1 min: quebra aqui
    dia('2027-01-11', 60);
    dia('2027-01-12', 600);
    await Sincronizador(conta, e).sincronizar();
    expect(e.registro.resumo().seguidos, 2);
    ler(1);
    expect(e.registro.resumo().seguidos, 3);
    hora = hora.add(const Duration(days: 2));
    expect(e.registro.resumo().seguidos, 0);
  });
}
