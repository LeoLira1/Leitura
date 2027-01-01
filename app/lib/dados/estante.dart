import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import '../epub/conversor.dart';
import '../epub/modelo.dart';
import 'arquivo_json.dart';
import 'cronometro.dart';
import 'registro.dart';

enum TipoLivro { epub, pdf }

class Livro {
  Livro({required this.id, required this.tipo, required this.titulo, this.autor = '', this.capa, required this.total, required this.adicionadoEm});

  /// Impressão digital do arquivo (SHA-256): o mesmo arquivo tem o mesmo id em qualquer aparelho.
  final String id;
  final TipoLivro tipo;
  String titulo;
  String autor;
  String? capa;

  /// EPUB: caracteres. PDF: páginas.
  int total;
  final DateTime adicionadoEm;
  DateTime? abertoEm;
  DateTime? terminadoEm;

  /// EPUB: caractere em que a leitura parou. PDF: página (começa em 1).
  int pos = 0;
  double progresso = 0;

  /// PDF: centro da tela dentro da página (0 a 1) e zoom em relação à largura da tela.
  List<double>? vistaPdf;

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo.name,
        'titulo': titulo,
        'autor': autor,
        'capa': capa,
        'total': total,
        'adicionado_em': adicionadoEm.toIso8601String(),
        'aberto_em': abertoEm?.toIso8601String(),
        'terminado_em': terminadoEm?.toIso8601String(),
        'pos': pos,
        'progresso': progresso,
        'vista_pdf': vistaPdf,
      };

  /// O que o registro de leitura guarda do livro. O arquivo nunca sai do aparelho.
  Map<String, dynamic> paraServidor() => {
        'id': id,
        'titulo': titulo.trim().isEmpty ? 'Sem título' : titulo,
        'autor': autor,
        'tipo': tipo.name,
        'total': total,
        'pos': pos,
        'progresso': progresso.clamp(0.0, 1.0),
        'aberto_em': abertoEm == null ? null : quandoDe(brasilia(abertoEm!)),
        'terminado_em': terminadoEm == null ? null : quandoDe(brasilia(terminadoEm!)),
      };

  static Livro fromJson(Map<String, dynamic> j) => Livro(
        id: j['id'] as String,
        tipo: TipoLivro.values.byName(j['tipo'] as String),
        titulo: j['titulo'] as String,
        autor: j['autor'] as String? ?? '',
        capa: j['capa'] as String?,
        total: j['total'] as int,
        adicionadoEm: DateTime.parse(j['adicionado_em'] as String),
      )
        ..abertoEm = DateTime.tryParse('${j['aberto_em']}')
        ..terminadoEm = DateTime.tryParse('${j['terminado_em']}')
        ..pos = j['pos'] as int? ?? 0
        ..progresso = (j['progresso'] as num?)?.toDouble() ?? 0
        ..vistaPdf = (j['vista_pdf'] as List?)?.map((e) => (e as num).toDouble()).toList();
}

enum TemaLeitura { claro, sepia, escuro }

class AjustesLeitura {
  double tamanho = 19;
  double espacamento = 1.5;
  TemaLeitura tema = TemaLeitura.sepia;

  static const tamanhoMin = 13.0, tamanhoMax = 34.0;
  static const espacamentoMin = 1.2, espacamentoMax = 2.2;

  Map<String, dynamic> toJson() => {'tamanho': tamanho, 'espacamento': espacamento, 'tema': tema.name};
  void carregar(Map<String, dynamic>? j) {
    if (j == null) return;
    tamanho = ((j['tamanho'] as num?)?.toDouble() ?? tamanho).clamp(tamanhoMin, tamanhoMax);
    espacamento = ((j['espacamento'] as num?)?.toDouble() ?? espacamento).clamp(espacamentoMin, espacamentoMax);
    tema = TemaLeitura.values.asNameMap()[j['tema']] ?? tema;
  }
}

/// Livros e ajustes guardados só no aparelho: um JSON e uma pasta por livro.
class Estante extends ChangeNotifier {
  Estante._(this.raiz, this.registro);

  final Directory raiz;
  final Registro registro;

  /// Medindo o livro aberto agora.
  Cronometro? cronometro;
  final livros = <Livro>[];
  final ajustes = AjustesLeitura();

  late final _arquivo = ArquivoJson(
    File('${raiz.path}/estante.json'),
    () => {'livros': livros.map((l) => l.toJson()).toList(), 'ajustes': ajustes.toJson()},
  );
  Directory pastaDe(String id) => Directory('${raiz.path}/livros/$id');
  File arquivoDe(Livro l) => File('${pastaDe(l.id).path}/livro.${l.tipo.name}');
  File? capaDe(Livro l) => l.capa == null ? null : File('${pastaDe(l.id).path}/${l.capa}');

  static Future<Estante> abrir(Directory pasta, {DateTime Function()? relogio}) async {
    await Directory('${pasta.path}/livros').create(recursive: true);
    final e = Estante._(pasta, await Registro.abrir(pasta, relogio: relogio));
    await e._arquivo.ler((j) {
      e.livros.addAll((j['livros'] as List).map((x) => Livro.fromJson(x as Map<String, dynamic>)));
      e.ajustes.carregar(j['ajustes'] as Map<String, dynamic>?);
    });
    // Restos de uma importação interrompida.
    await for (final d in Directory('${e.raiz.path}/livros').list()) {
      if (d.path.endsWith('.tmp')) await d.delete(recursive: true);
    }
    return e;
  }

  void salvarEmBreve() => _arquivo.salvarEmBreve();
  Future<void> salvarAgora() => _arquivo.salvar();

  void mudou() => notifyListeners();

  List<Livro> get ordenados => livros.toList()..sort((a, b) => (b.abertoEm ?? b.adicionadoEm).compareTo(a.abertoEm ?? a.adicionadoEm));

  /// Copia o arquivo para o app e prepara para leitura. Lança [ErroLivro] com a explicação se não der.
  Future<Livro> importar(String nome, Stream<List<int>> dados) async {
    final tmp = await Directory('${raiz.path}/livros').createTemp('novo');
    // createTemp não aceita sufixo; o nome ".tmp" permite limpar restos na próxima abertura.
    final pasta = await tmp.rename('${tmp.path}.tmp');
    try {
      final bruto = File('${pasta.path}/bruto');
      final saida = bruto.openWrite();
      Digest? digest;
      final hash = sha256.startChunkedConversion(ChunkedConversionSink<Digest>.withCallback((d) => digest = d.single));
      final cabecalho = <int>[];
      try {
        await for (final p in dados) {
          if (cabecalho.length < 1024) cabecalho.addAll(p.take(1024 - cabecalho.length));
          hash.add(p);
          saida.add(p);
          await saida.flush();
        }
      } finally {
        await saida.close();
      }
      hash.close();
      final id = '$digest'.substring(0, 32);
      final existente = livros.where((l) => l.id == id).firstOrNull;
      if (existente != null) throw ErroLivro('"${existente.titulo}" já está na estante.');

      final TipoLivro tipo;
      if (String.fromCharCodes(cabecalho).contains('%PDF-')) {
        tipo = TipoLivro.pdf;
      } else if (cabecalho.length > 4 && cabecalho[0] == 0x50 && cabecalho[1] == 0x4B) {
        tipo = TipoLivro.epub;
      } else {
        throw ErroLivro('Só abro EPUB e PDF.');
      }
      final arquivo = await bruto.rename('${pasta.path}/livro.${tipo.name}');
      final semExtensao = nome.replaceFirst(RegExp(r'\.(epub|pdf)$', caseSensitive: false), '').replaceAll('_', ' ').trim();

      final Livro livro;
      if (tipo == TipoLivro.epub) {
        final d = await _converter(arquivo.path, pasta.path);
        livro = Livro(id: id, tipo: tipo, titulo: d.titulo.isEmpty ? semExtensao : d.titulo, autor: d.autor, capa: d.capa, total: d.total, adicionadoEm: DateTime.now());
      } else {
        final (paginas, capa) = await _prepararPdf(arquivo.path, pasta.path);
        livro = Livro(id: id, tipo: tipo, titulo: semExtensao, capa: capa, total: paginas, adicionadoEm: DateTime.now())..pos = 1;
      }
      final destino = pastaDe(id);
      if (await destino.exists()) await destino.delete(recursive: true);
      await pasta.rename(destino.path);
      livros.add(livro);
      await salvarAgora();
      notifyListeners();
      return livro;
    } catch (_) {
      if (await pasta.exists()) await pasta.delete(recursive: true);
      rethrow;
    }
  }

  static Future<DadosEpub> _converter(String arquivo, String pasta) => Isolate.run(() => converterEpub(arquivo, pasta));

  static Future<(int, String?)> _prepararPdf(String arquivo, String pasta) async {
    await pdfrxFlutterInitialize();
    final PdfDocument doc;
    try {
      doc = await PdfDocument.openFile(arquivo);
    } on PdfPasswordException {
      throw ErroLivro('Este PDF pede senha e não pode ser aberto.');
    } catch (e) {
      debugPrint('PDF: $e');
      throw ErroLivro('Este PDF está danificado ou não é compatível.');
    }
    try {
      if (doc.pages.isEmpty) throw ErroLivro('Este PDF não tem páginas.');
      String? capa;
      try {
        final p = doc.pages.first;
        final w = 400.0, h = w * p.height / p.width;
        final img = await p.render(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF);
        if (img != null) {
          final png = await _png(img);
          await File('$pasta/capa.png').writeAsBytes(png);
          capa = 'capa.png';
        }
      } catch (_) {
        // Sem capa: a estante mostra o título.
      }
      return (doc.pages.length, capa);
    } finally {
      await doc.dispose();
    }
  }

  static Future<Uint8List> _png(PdfImage img) async {
    final imagem = await img.createImage();
    img.dispose();
    final b = await imagem.toByteData(format: ui.ImageByteFormat.png);
    imagem.dispose();
    return b!.buffer.asUint8List();
  }

  Future<void> remover(Livro l) async {
    livros.remove(l);
    await salvarAgora();
    notifyListeners();
    final d = pastaDe(l.id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Índice do EPUB. Converte de novo se foi feito por uma versão antiga do app.
  Future<IndiceEpub> indiceDe(Livro l) async {
    final f = File('${pastaDe(l.id).path}/indice.json');
    IndiceEpub? i;
    try {
      i = IndiceEpub.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {}
    if (i != null) return i;
    final d = await _converter(arquivoDe(l).path, pastaDe(l.id).path);
    l
      ..total = d.total
      ..capa = d.capa;
    return IndiceEpub.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>)!;
  }

  Future<List<Bloco>> secaoDe(Livro l, int n) async {
    final t = await File('${pastaDe(l.id).path}/s$n.json').readAsString();
    return (jsonDecode(t) as List).map((b) => Bloco.fromJson(b as Map<String, dynamic>)).toList();
  }
}
