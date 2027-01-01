import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/dados/conta.dart';
import 'package:leitura/dados/estante.dart';
import 'package:leitura/dados/marcacao.dart';
import 'package:leitura/epub/paginador.dart';
import 'package:leitura/main.dart';
import 'package:leitura/ui/barra_texto.dart';
import 'package:leitura/ui/leitor_epub.dart';
import 'package:leitura/ui/leitor_pdf.dart';
import 'package:leitura/ui/tela_entrada.dart';
import 'package:leitura/ui/tela_estante.dart';
import 'package:material_ui/material_ui.dart';

import 'apoio.dart';

/// Galaxy A12: 720x1600 pontos físicos, 360x800 lógicos.
const a12 = Size(360, 800);
const tabletDeitado = Size(1280, 800);

Future<void> passar(WidgetTester t, [int vezes = 8]) async {
  for (var i = 0; i < vezes; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Espera algo aparecer: abrir e gravar arquivos leva várias idas ao disco.
Future<void> ate(WidgetTester t, Finder f) async {
  for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
    await passar(t, 1);
  }
  await passar(t, 4);
  expect(f, findsWidgets);
}

/// Com FOTOS=pasta, grava a tela em PNG para conferir o visual.
Future<void> foto(WidgetTester t, String nome) async {
  final pasta = Platform.environment['FOTOS'];
  if (pasta == null) return;
  final r = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('foto')));
  await t.runAsync(() async {
    final i = await r.toImage(pixelRatio: 1.5);
    final b = await i.toByteData(format: ui.ImageByteFormat.png);
    await File('$pasta/$nome.png').writeAsBytes(b!.buffer.asUint8List());
  });
}

void main() {
  late Directory tmp;
  late Estante e;
  late Livro livro;
  late ApiFalsa api;

  /// Relógio do registro: nos testes, o tempo de tela não é o tempo de verdade.
  late DateTime hora;
  setUpAll(carregarFontes);
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('leitura');
    api = ApiFalsa();
    hora = DateTime.utc(2027, 1, 13, 15); // quarta, 12:00 em Brasília
    // O leitor de PDF pergunta ao Android onde fica a pasta temporária.
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Abre o app a partir do que está gravado.
  Future<void> reabrir(WidgetTester t) async {
    final c = await t.runAsync(() => Conta.abrir(tmp, api: api));
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: AppLeitura(key: UniqueKey(), conta: c!, relogio: () => hora)));
    await ate(t, find.byType(c.token == null ? TelaEntrada : TelaEstante));
    if (c.token == null) return;
    e = t.widget<TelaEstante>(find.byType(TelaEstante)).estante;
    livro = e.livros.last;
  }

  Future<void> abrirApp(WidgetTester t, {Size tela = a12, bool comPdf = false}) async {
    t.view
      ..physicalSize = tela
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      e = await Estante.abrir(Directory('${tmp.path}/pessoas/leo'));
      livro = await e.importar('a.epub', emPedacos(epub()));
      if (comPdf) livro = await e.importar('Manual do PDF.pdf', emPedacos(pdf(12)));
    });
    File('${tmp.path}/conta.json').writeAsStringSync('{"pessoa":"leo","nome":"Leo","token":"token-leo"}');
    await reabrir(t);
  }

  Future<LeitorEpubState> abrirLivro(WidgetTester t) async {
    await t.tap(find.text('O Livro de Teste').last);
    await passar(t, 12);
    return t.state<LeitorEpubState>(find.byType(LeitorEpub));
  }

  /// Fecha tudo, para não sobrar temporizador.
  Future<void> sair(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await passar(t, 3);
    await t.pump(const Duration(seconds: 1));
    await passar(t, 2);
  }

  testWidgets('vira páginas, troca a letra e reabre no mesmo ponto', (t) async {
    await abrirApp(t);
    expect(find.text('Ana Souza'), findsOneWidget);
    await foto(t, 'estante');
    var s = await abrirLivro(t);
    expect(s.posicao, 0);
    await foto(t, 'epub');
    for (var i = 0; i < 5; i++) {
      await t.tapAt(const Offset(340, 400));
      await passar(t, 2);
    }
    final p = s.posicao;
    expect(p, greaterThan(1000));

    // Trocar a letra várias vezes não muda a posição.
    await t.tapAt(const Offset(180, 400));
    await passar(t, 3);
    await foto(t, 'barras');
    await t.tap(find.byTooltip('Letra e cores'));
    await passar(t, 4);
    for (var i = 0; i < 6; i++) {
      await t.tap(find.byTooltip('Aumentar tamanho da letra'));
      await passar(t, 2);
    }
    await t.tap(find.text('Escuro'));
    await passar(t, 3);
    expect((e.ajustes.tamanho, e.ajustes.tema), (25, TemaLeitura.escuro));
    expect(s.posicao, p);
    await foto(t, 'aparencia');
    await t.tapAt(const Offset(180, 100));
    await passar(t, 4);

    // Fecha o app e abre de novo a partir do que foi gravado.
    await sair(t);
    await reabrir(t);
    s = await abrirLivro(t);
    expect(s.posicao, p);
    await sair(t);
  });

  testWidgets('ir até o fim e voltar passa pelas mesmas páginas; fim = 100%', (t) async {
    await abrirApp(t);
    final s = await abrirLivro(t);
    final ida = <int>[s.posicao];
    while (true) {
      await t.tapAt(const Offset(340, 400));
      await passar(t, 2);
      if (s.posicao == ida.last) break;
      ida.add(s.posicao);
    }
    expect(ida.length, greaterThan(10));
    expect(e.livros.single.progresso, 1);
    final volta = <int>[s.posicao];
    while (s.posicao > 0) {
      await t.tapAt(const Offset(10, 400));
      await passar(t, 2);
      volta.add(s.posicao);
      if (volta.length > 200) break;
    }
    expect(volta.reversed, ida);
    await sair(t);
  });

  testWidgets('sumário pula para o capítulo', (t) async {
    await abrirApp(t);
    final s = await abrirLivro(t);
    await t.tapAt(const Offset(180, 400));
    await passar(t, 3);
    await t.tap(find.byTooltip('Sumário'));
    await passar(t, 6);
    await foto(t, 'sumario');
    await t.tap(find.text('O meio'));
    await passar(t, 8);
    final i = await t.runAsync(() => e.indiceDe(livro));
    expect(s.posicao, i!.sumario[2].pos);
    await sair(t);
  });

  testWidgets('tablet deitado mostra duas colunas e gira sem perder o lugar', (t) async {
    await abrirApp(t, tela: tabletDeitado);
    final s = await abrirLivro(t);
    for (var i = 0; i < 3; i++) {
      await t.tapAt(const Offset(1250, 400));
      await passar(t, 3);
    }
    await foto(t, 'tablet');
    final p = s.posicao;
    t.view.physicalSize = const Size(800, 1280);
    await passar(t, 10);
    expect(s.posicao, p);
    await foto(t, 'tablet_em_pe');
    await sair(t);
  });

  testWidgets('selecionar texto: palavra, arrastar, alça, traduzir e copiar', (t) async {
    final enviados = <MethodCall>[];
    final msg = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    for (final c in [const MethodChannel('br.leolira.leitura/tela'), SystemChannels.platform]) {
      msg.setMockMethodCallHandler(c, (m) async {
        enviados.add(m);
        return m.method == 'traduzir' ? true : null;
      });
      addTearDown(() => msg.setMockMethodCallHandler(c, null));
    }
    await abrirApp(t);
    final s = await abrirLivro(t);

    // Segurar em cima de "negrito" marca a palavra, sem virar a página.
    await t.longPressAt(const Offset(125, 82));
    await passar(t, 3);
    expect(s.textoSelecionado, 'negrito');
    expect(s.posicao, 0);

    // A alça do fim estende letra por letra.
    await t.drag(find.byKey(const ValueKey('alca_fim')), const Offset(70, 0), touchSlopX: 0, touchSlopY: 0);
    await passar(t, 3);
    expect(s.textoSelecionado, startsWith('negrito e i'));

    // Tocar fora só limpa.
    await t.tapAt(const Offset(340, 600));
    await passar(t, 2);
    expect(s.textoSelecionado, '');
    expect(s.posicao, 0);

    // Segurar e arrastar pega palavras inteiras, passando de um parágrafo para outro.
    final g = await t.startGesture(const Offset(32, 236));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(const Offset(200, 264));
    await t.pump();
    await g.moveTo(const Offset(200, 320));
    await t.pump();
    await g.up();
    await passar(t, 3);
    final marcado = s.textoSelecionado;
    expect(marcado, startsWith('Esta é a frase número 0 de um capítulo inventado'));
    await foto(t, 'selecao');
    await t.tap(find.text('Traduzir'));
    await passar(t, 2);
    expect(enviados.where((m) => m.method == 'traduzir').single.arguments, marcado);
    await t.tap(find.text('Copiar'));
    await passar(t, 2);
    expect((enviados.where((m) => m.method == 'Clipboard.setData').single.arguments as Map)['text'], marcado);
    expect(s.textoSelecionado, '');
    await sair(t);
  });

  group('marcações', () {
    final vibrou = <String>[];
    setUp(() {
      vibrou.clear();
      final msg = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
      msg.setMockMethodCallHandler(SystemChannels.platform, (m) async {
        if (m.method == 'HapticFeedback.vibrate') vibrou.add('${m.arguments}');
        return null;
      });
      addTearDown(() => msg.setMockMethodCallHandler(SystemChannels.platform, null));
    });
    List<Marcacao> marcadas() => e.registro.marcacoesDe(livro.id);
    Map<String, dynamic> salva(int n) => api.marcacoes['leo']!.values.elementAt(n);
    final salvar = find.byTooltip('Salvar marcação');

    /// Texto por cima do sublinhado, lido da tela.
    String sublinhado(WidgetTester t) {
      final c = t.widgetList<ColunaTexto>(find.byType(ColunaTexto)).first;
      final (de, ate) = c.marcacoes.single;
      expect(c.coluna.sublinhado(de, ate), isNotEmpty);
      return textoEntre([c.coluna], de, ate);
    }

    Offset meio(WidgetTester t) {
      final f = find.byType(ColunaTexto).first;
      final c = t.widget<ColunaTexto>(f);
      final (de, ate) = c.marcacoes.single;
      return t.getTopLeft(f) + c.coluna.caixas(de, ate).first.center;
    }

    testWidgets('palavra: um toque salva e sublinha; repete sem duplicar; segue a letra; reabre; remove', (t) async {
      await abrirApp(t);
      var s = await abrirLivro(t);
      await t.longPressAt(const Offset(125, 82));
      await passar(t, 3);
      // Barra inteira na tela de 720 px, numa linha só.
      final barra = t.getRect(find.byType(BarraTexto));
      expect((barra.height, barra.left >= 8, barra.right <= 352), (52, true, true));
      expect(t.getSemantics(salvar).tooltip, 'Salvar marcação');
      await foto(t, 'barra');
      vibrou.clear();
      await t.tap(salvar);
      await passar(t, 3);
      expect(vibrou, ['HapticFeedbackType.lightImpact']);
      expect((s.textoSelecionado, find.byType(BarraTexto).evaluate().length, find.byType(AlertDialog).evaluate().length), ('', 0, 0));
      expect(sublinhado(t), 'negrito');
      await foto(t, 'marcado');
      final m = {...salva(0)}..removeWhere((k, _) => k == 'id' || k == 'livro_id' || k == 'inicio' || k == 'fim');
      expect(m, {
        'livro': 'O Livro de Teste', 'autor': 'Ana Souza', 'capitulo': 'Capítulo um', 'pagina': 1, 'tipo': 'palavra', //
        'texto': 'negrito', 'contexto': 'Texto com negrito e itálico.1', 'criada_em': '2027-01-13 12:00:00',
      });

      await t.longPressAt(const Offset(125, 82));
      await passar(t, 3);
      await t.tap(salvar);
      await passar(t, 3);
      expect((marcadas().length, api.marcacoes['leo']!.length), (1, 1));

      // Letra maior: continua na mesma palavra.
      await t.tapAt(const Offset(180, 600));
      await passar(t, 3);
      await t.tap(find.byTooltip('Letra e cores'));
      await passar(t, 4);
      for (var i = 0; i < 7; i++) {
        await t.tap(find.byTooltip('Aumentar tamanho da letra'));
        await passar(t, 2);
      }
      await t.tapAt(const Offset(180, 20));
      await passar(t, 6);
      expect(sublinhado(t), 'negrito');
      await foto(t, 'marcado_letra_grande');
      await sair(t);
      await reabrir(t);
      s = await abrirLivro(t);
      expect(sublinhado(t), 'negrito');

      // Tocar no sublinhado mostra só Remover.
      await t.tapAt(meio(t));
      await passar(t, 3);
      expect(find.byType(BarraTexto), findsOneWidget);
      expect((find.text('Remover').evaluate().length, find.text('Traduzir').evaluate().length, s.posicao), (1, 0, 0));
      await foto(t, 'remover');
      await t.tapAt(const Offset(180, 650)); // fora: só fecha
      await passar(t, 2);
      expect((find.text('Remover').evaluate().length, marcadas().length), (0, 1));
      await t.tapAt(meio(t));
      await passar(t, 3);
      await t.tap(find.text('Remover'));
      await passar(t, 4);
      expect((marcadas().length, api.ativas('leo').length, find.byType(BarraTexto).evaluate().length), (0, 0, 0));
      await sair(t);
    });

    testWidgets('letra do celular aumentada não quebra a barra', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await abrirApp(t);
      await abrirLivro(t);
      await t.longPressAt(const Offset(125, 82));
      await passar(t, 3);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(BarraTexto)), const Size(284, 52));
      expect(t.getRect(find.text('Traduzir')).height, lessThan(52));
      await foto(t, 'barra_letra_dobro');
      await sair(t);
    });

    testWidgets('trecho entre parágrafos e sem internet; envia quando a conexão volta', (t) async {
      await abrirApp(t);
      final s = await abrirLivro(t);
      api.online = false;
      final g = await t.startGesture(const Offset(32, 236));
      await t.pump(const Duration(milliseconds: 700));
      await g.moveTo(const Offset(200, 264));
      await t.pump();
      await g.moveTo(const Offset(200, 420));
      await t.pump();
      await g.up();
      await passar(t, 3);
      final texto = s.textoSelecionado;
      await t.tap(salvar);
      await passar(t, 3);
      expect((marcadas().length, e.registro.pendente, api.marcacoes['leo']!.length), (1, true, 0));
      expect(sublinhado(t), texto);
      await foto(t, 'trecho');
      api.online = true;
      // O aviso de volta ao app é o mesmo que envia as leituras.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await passar(t, 6);
      expect((api.marcacoes['leo']!.length, salva(0)['tipo'], salva(0)['texto']), (1, 'trecho', texto));
      await sair(t);
    });

    testWidgets('arrastar a alça além do fim vira a página e o trecho continua', (t) async {
      await abrirApp(t);
      final s = await abrirLivro(t);
      await t.longPressAt(const Offset(60, 700));
      await passar(t, 3);
      final inicio = s.textoSelecionado;
      expect(inicio, isNotEmpty);
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('alca_fim'))));
      await g.moveBy(const Offset(5, 5));
      await t.pump();
      await g.moveTo(const Offset(200, 798));
      await t.pump();
      for (var i = 0; i < 12 && s.posicao == 0; i++) {
        await passar(t, 1);
      }
      await passar(t, 3);
      final segunda = s.posicao;
      expect(segunda, greaterThan(0));
      // Parado no fim não sai virando o livro inteiro.
      await passar(t, 12);
      expect(s.posicao, segunda);
      await g.moveTo(const Offset(200, 200));
      await t.pump();
      await g.up();
      await passar(t, 3);
      final texto = s.textoSelecionado;
      expect(texto, startsWith(inicio));
      expect(find.byKey(const ValueKey('alca_inicio')), findsNothing);
      await foto(t, 'duas_paginas');
      await t.tap(salvar);
      await passar(t, 3);
      final m = marcadas().single;
      expect((m.de < segunda, m.ate > segunda, salva(0)['texto']), (true, true, texto));
      // Sublinhado nas duas páginas.
      for (final p in [0, 1]) {
        final c = t.widget<ColunaTexto>(find.byType(ColunaTexto).first);
        expect(c.coluna.sublinhado(m.de, m.ate), isNotEmpty, reason: 'página $p');
        await s.virar(-1);
        await passar(t, 3);
      }
      await sair(t);
    });

    testWidgets('PDF: salva, sublinha, reabre e remove', (t) async {
      await abrirApp(t, comPdf: true);
      Future<void> abrir() async {
        await t.tap(find.text('Manual do PDF').last);
        await passar(t, 25);
      }

      await abrir();
      await t.longPressAt(const Offset(120, 255));
      await passar(t, 10);
      expect((find.text('Traduzir').evaluate().length, find.text('Copiar').evaluate().length), (1, 1));
      final icone = t.getRect(salvar), copiar = t.getRect(find.text('Copiar'));
      expect((icone.left > copiar.right, icone.right <= 360, (icone.center.dy - copiar.center.dy).abs() < 3), (true, true, true));
      await foto(t, 'pdf_barra');
      await t.tap(salvar);
      await passar(t, 10);
      expect(salvar, findsNothing);
      expect((salva(0)['texto'], salva(0)['pagina'], salva(0)['tipo']), ('Pagina', 1, 'palavra'));
      expect(salva(0)['contexto'], 'Pagina 1');
      await foto(t, 'pdf_marcado');
      await sair(t);
      await reabrir(t);
      await abrir();
      await t.tapAt(const Offset(120, 255));
      await passar(t, 8);
      await foto(t, 'pdf_remover');
      await t.tap(find.text('Remover'));
      await passar(t, 8);
      expect((marcadas().length, api.ativas('leo').length, find.text('Remover').evaluate().length), (0, 0, 0));
      await sair(t);
    });
  });

  testWidgets('PDF: capa, ir para a página, zoom e reabrir no mesmo trecho', (t) async {
    await abrirApp(t, comPdf: true);
    expect((livro.total, livro.capa), (12, 'capa.png'));
    await foto(t, 'estante_pdf');

    Future<LeitorPdfState> abrir() async {
      await t.tap(find.text('Manual do PDF').last);
      await passar(t, 25);
      return t.state<LeitorPdfState>(find.byType(LeitorPdf));
    }

    var s = await abrir();
    expect(s.pagina, 1);
    await t.tapAt(const Offset(180, 400));
    await passar(t, 8);
    await foto(t, 'pdf');
    await t.tapAt(const Offset(180, 400));
    await passar(t, 8);
    await t.longPressAt(const Offset(120, 255));
    await passar(t, 10);
    await foto(t, 'pdf_selecao');
    expect(find.text('Traduzir'), findsOneWidget);
    await t.tap(find.text('Copiar'));
    await passar(t, 55); // espera o aviso "Texto copiado" sair
    await t.tapAt(const Offset(180, 600));
    await passar(t, 8);
    await t.tap(find.text('Ir para a página'));
    await passar(t, 5);
    await t.enterText(find.byType(TextField), '99');
    await t.tap(find.text('Ir'));
    await passar(t, 2);
    expect(find.text('Digite um número de 1 a 12'), findsOneWidget);
    await t.enterText(find.byType(TextField), '7');
    await t.tap(find.text('Ir'));
    await passar(t, 8);
    expect(s.pagina, 7);
    await t.runAsync(() => s.controle.setZoom(s.controle.centerPosition, s.controle.currentZoom * 2, duration: Duration.zero));
    await passar(t, 8);
    final vista = livro.vistaPdf!;
    await foto(t, 'pdf_zoom');
    await sair(t);

    await reabrir(t);
    await passar(t, 4);
    s = await abrir();
    expect(s.pagina, 7);
    for (var i = 0; i < 3; i++) {
      expect(livro.vistaPdf![i], closeTo(vista[i], 0.02));
    }
    await sair(t);
  });

  Future<void> digitar(WidgetTester t, String pin) async {
    for (final n in pin.split('')) {
      await t.tap(find.widgetWithText(TextButton, n));
      await t.pump();
    }
    await passar(t, 6);
  }

  testWidgets('primeiro acesso, PIN errado, sair e separação entre Leo e Fran', (t) async {
    t.view
      ..physicalSize = a12
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Livro importado na versão sem login: fica com quem entrar primeiro.
    await t.runAsync(() async {
      final velha = await Estante.abrir(tmp);
      await velha.importar('a.epub', emPedacos(epub()));
    });
    api.convites['leo'] = 'AB23-CD45';
    await reabrir(t);
    await foto(t, 'entrada');
    await t.tap(find.text('Leo'));
    await passar(t, 6);
    await t.tap(find.text('Primeiro acesso ou esqueci o PIN'));
    await passar(t, 6);
    await t.enterText(find.byType(TextField), 'ab23');
    await t.tap(find.text('Continuar'));
    await passar(t, 2);
    expect(find.text('O código tem 8 letras e números.'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'ab23-cd45');
    await foto(t, 'convite');
    await t.tap(find.text('Continuar'));
    await passar(t, 4);
    await digitar(t, '4321');
    await digitar(t, '4320');
    expect(find.textContaining('não são iguais'), findsOneWidget);
    await digitar(t, '4321');
    await digitar(t, '4321');
    await ate(t, find.text('O Livro de Teste'));
    await foto(t, 'estante_logada');

    // Sair e entrar como Fran: estante vazia, sem nada do Leo.
    Future<void> sairDaConta(String nome) async {
      await t.tap(find.byTooltip('Conta de $nome'));
      await passar(t, 5);
      await t.tap(find.text('Sair'));
      await passar(t, 5);
      await t.tap(find.widgetWithText(FilledButton, 'Sair'));
      await ate(t, find.text('Quem vai ler?'));
    }

    await sairDaConta('Leo');
    await t.tap(find.text('Fran'));
    await passar(t, 6);
    await digitar(t, '0000');
    expect(find.text('PIN errado. Restam 4 tentativas.'), findsOneWidget);
    await foto(t, 'pin_errado');
    api.online = false;
    await digitar(t, '5678');
    expect(find.textContaining('Confira a internet'), findsOneWidget);
    api.online = true;
    await digitar(t, '5678');
    await ate(t, find.text('Sua estante está vazia'));
    await sairDaConta('Fran');
    await t.tap(find.text('Leo'));
    await passar(t, 6);
    await digitar(t, '4321');
    await ate(t, find.text('O Livro de Teste'));
    await sair(t);
  });

  testWidgets('trocar o PIN; acesso cancelado volta para a entrada sem perder nada', (t) async {
    await abrirApp(t);
    Future<void> abrirTroca() async {
      await t.tap(find.byTooltip('Conta de Leo'));
      await passar(t, 5);
      await t.tap(find.text('Trocar PIN'));
      await passar(t, 6);
    }

    await abrirTroca();
    await digitar(t, '9999');
    await digitar(t, '2222');
    await digitar(t, '2222');
    expect(find.text('PIN errado. Restam 4 tentativas.'), findsOneWidget);
    await digitar(t, '1234');
    await digitar(t, '2222');
    await digitar(t, '2222');
    await passar(t, 4);
    expect(api.pins['leo'], '2222');
    expect(find.textContaining('PIN trocado'), findsOneWidget);

    // O PIN foi redefinido em outro lugar enquanto a pessoa lia.
    await abrirLivro(t);
    api.tokens.clear();
    hora = hora.add(const Duration(minutes: 2));
    await t.tapAt(const Offset(180, 400));
    await passar(t, 4);
    await t.tap(find.byTooltip('Voltar à estante'));
    await ate(t, find.text('Quem vai ler?'));
    expect(find.textContaining('Entre de novo'), findsOneWidget);
    await t.tap(find.text('Leo'));
    await passar(t, 6);
    await digitar(t, '2222');
    await ate(t, find.byType(TelaEstante));
    expect(api.sessoes['leo']!.values.single['segundos'], 120);
    await sair(t);
  });

  testWidgets('ler registra minutos e páginas; pulo e folheada não contam; progresso mostra', (t) async {
    await abrirApp(t);
    api.online = false;
    final s = await abrirLivro(t);
    // Lê 3 telas, 1 minuto em cada.
    var fimLido = 0;
    for (var i = 0; i < 3; i++) {
      hora = hora.add(const Duration(minutes: 1));
      await t.tapAt(const Offset(340, 400));
      await passar(t, 2);
      fimLido = s.posicao;
    }
    // Folheia 2 telas depressa.
    for (var i = 0; i < 2; i++) {
      hora = hora.add(const Duration(seconds: 1));
      await t.tapAt(const Offset(340, 400));
      await passar(t, 2);
    }
    // Pula pelo sumário e lê 2 minutos lá.
    await t.tapAt(const Offset(180, 400));
    await passar(t, 3);
    await t.tap(find.byTooltip('Sumário'));
    await passar(t, 6);
    await t.tap(find.text('Capítulo três'));
    await passar(t, 8);
    final cap3 = s.posicao;
    hora = hora.add(const Duration(minutes: 2));

    // Troca a letra: a posição e o que já foi lido não mudam.
    e.ajustes.tamanho = 26;
    await t.tapAt(const Offset(180, 400));
    await passar(t, 8);
    await t.tap(find.byTooltip('Voltar à estante'));
    await passar(t, 8);

    final lido = e.registro.lidoDe(livro.id);
    expect(lido.first, [0, fimLido]);
    expect(lido.length, 2);
    expect(lido.last.first, cap3);
    final hoje = e.registro.resumo().hoje;
    expect(hoje.segundos, 5 * 60 + 2);
    expect(hoje.paginas, closeTo((fimLido + lido.last[1] - cap3) / 1500, 0.001));
    expect(livro.terminadoEm, isNull);

    // Sem internet tudo aparece; com internet, sincroniza sem mudar os números.
    expect(find.textContaining('de 30 min hoje'), findsOneWidget);
    await t.tap(find.textContaining('de 30 min hoje'));
    await passar(t, 8);
    expect(find.text('Guardado no aparelho, falta sincronizar', skipOffstage: false), findsOneWidget);
    expect(find.text('Faltam 25 min  ·  ${hoje.paginas.round()} páginas'), findsOneWidget);
    api.online = true;
    await t.tap(find.text('Mudar meta'));
    await passar(t, 5);
    await t.tap(find.text('45'));
    await t.pump();
    await foto(t, 'meta');
    await t.tap(find.text('Salvar'));
    await passar(t, 8);
    expect(api.metas['leo'], 45);
    expect(e.registro.pendente, isFalse);
    expect(e.registro.resumo().hoje.segundos, 302);
    expect(e.registro.resumo().hoje.paginas, closeTo(hoje.paginas, 0.001));
    await foto(t, 'progresso_vazio');
    await sair(t);
  });

  testWidgets('tela de progresso com semana cheia', (t) async {
    api.livros['leo'] = {
      'x': {'id': 'x', 'titulo': 'Neuromancer', 'autor': 'William Gibson', 'tipo': 'epub', 'lido': <dynamic>[], 'terminado_em': '2027-01-11 21:10:00'},
      'y': {'id': 'y', 'titulo': 'Androides sonham com ovelhas elétricas?', 'autor': 'Philip K. Dick', 'tipo': 'epub', 'lido': <dynamic>[], 'terminado_em': '2026-12-20 08:00:00'},
    };
    void dia(String d, int min, double pag) => api.sessoes['leo']![d] = {'inicio': '$d 10:00:00', 'segundos': min * 60, 'paginas': pag};
    dia('2027-01-04', 90, 60);
    dia('2027-01-11', 34, 21);
    dia('2027-01-12', 48, 30);
    dia('2027-01-13', 22, 14);
    await abrirApp(t);
    await foto(t, 'estante_semana');
    await t.tap(find.textContaining('de 30 min hoje'));
    await passar(t, 8);
    expect(find.text('3 dias'), findsOneWidget);
    expect(find.text('Faltam 8 min  ·  14 páginas'), findsOneWidget);
    expect(find.text('1 h 44  ·  65 páginas'), findsOneWidget);
    expect(find.text('3 h 14'), findsOneWidget);
    await foto(t, 'progresso');
    await t.drag(find.byType(ListView), const Offset(0, -400));
    await passar(t, 4);
    await foto(t, 'progresso_fim');
    await sair(t);
  });

  testWidgets('livro aberto aparece no servidor na hora e os minutos sobem durante a leitura', (t) async {
    await abrirApp(t);
    expect(api.livros['leo'], isEmpty);
    await abrirLivro(t);
    expect(api.livros['leo']!.values.single['titulo'], 'O Livro de Teste');
    expect(api.sessoes['leo'], isEmpty);
    hora = hora.add(const Duration(minutes: 2));
    await t.pump(const Duration(minutes: 2));
    await passar(t, 4);
    expect(api.sessoes['leo']!.values.single['segundos'], 120);
    await sair(t);
  });

  testWidgets('cartão do Saúde abre o livro pedido uma vez só', (t) async {
    String? pedido;
    const canal = MethodChannel('br.leolira.leitura/tela');
    final msg = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    msg.setMockMethodCallHandler(canal, (m) async {
      if (m.method != 'livroPedido') return null;
      final p = pedido;
      pedido = null;
      return p;
    });
    addTearDown(() => msg.setMockMethodCallHandler(canal, null));
    Future<void> voltarAoApp(String? id) async {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      pedido = id;
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await passar(t, 12);
    }

    await abrirApp(t, comPdf: true);
    expect(find.byType(LeitorEpub), findsNothing);
    final epubId = e.livros.first.id, pdfId = e.livros.last.id;
    await voltarAoApp(epubId);
    final aberto = t.state(find.byType(LeitorEpub));
    // O mesmo livro continua como está; outro livro troca; livro que não está aqui mostra a estante.
    await voltarAoApp(epubId);
    expect(t.state(find.byType(LeitorEpub)), same(aberto));
    await voltarAoApp(null);
    expect(t.state(find.byType(LeitorEpub)), same(aberto));
    await voltarAoApp(pdfId);
    expect(find.byType(LeitorEpub), findsNothing);
    expect(find.byType(LeitorPdf), findsOneWidget);
    await voltarAoApp('papel-1');
    expect(find.byType(LeitorPdf), findsNothing);
    await sair(t);

    // App fechado: abre direto no livro.
    pedido = epubId;
    await reabrir(t);
    await ate(t, find.byType(LeitorEpub));
    await sair(t);
  });

  testWidgets('marcar como terminado pela estante', (t) async {
    await abrirApp(t);
    Future<void> escolher(String o) async {
      await t.longPress(find.text('O Livro de Teste').last);
      await passar(t, 5);
      await t.tap(find.text(o));
      await passar(t, 6);
    }

    await escolher('Marcar como terminado');
    expect(find.text('Terminado'), findsOneWidget);
    expect(api.livros['leo']![livro.id]!['terminado_em'], isNotNull);
    await escolher('Desmarcar como terminado');
    expect(livro.terminadoEm, isNull);
    expect(api.livros['leo']![livro.id]!['terminado_em'], isNull);
    await sair(t);
  });
}
