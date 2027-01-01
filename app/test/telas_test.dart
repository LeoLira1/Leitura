import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leitura/dados/estante.dart';
import 'package:leitura/main.dart';
import 'package:leitura/ui/leitor_epub.dart';
import 'package:leitura/ui/leitor_pdf.dart';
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
  setUpAll(carregarFontes);
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('leitura');
    // O leitor de PDF pergunta ao Android onde fica a pasta temporária.
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => Directory.systemTemp.path,
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> abrirApp(WidgetTester t, {Size tela = a12, bool comPdf = false}) async {
    t.view
      ..physicalSize = tela
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      e = await Estante.abrir(pasta: tmp);
      livro = await e.importar('a.epub', emPedacos(epub()));
      if (comPdf) livro = await e.importar('Manual do PDF.pdf', emPedacos(pdf(12)));
    });
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: AppLeitura(estante: e)));
    await passar(t, 4);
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
    await t.runAsync(() async => e = await Estante.abrir(pasta: tmp));
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: AppLeitura(estante: e)));
    await passar(t, 4);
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

    await t.runAsync(() async => e = await Estante.abrir(pasta: tmp));
    livro = e.livros.firstWhere((l) => l.tipo == TipoLivro.pdf);
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: AppLeitura(estante: e)));
    await passar(t, 4);
    s = await abrir();
    expect(s.pagina, 7);
    for (var i = 0; i < 3; i++) {
      expect(livro.vistaPdf![i], closeTo(vista[i], 0.02));
    }
    await sair(t);
  });
}
