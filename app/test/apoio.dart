import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:leitura/dados/conta.dart';
import 'package:leitura/dados/registro.dart';

/// PNG de 1 ponto vermelho "esticado" só no cabeçalho não abre; este é um PNG 2x3 de verdade.
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAEklEQVR4nGP4z8AARAwQCsgHACv3BfvfVGZmAAAAAElFTkSuQmCC');

String frase(int n) => 'Esta é a frase número $n de um capítulo inventado para testar o leitor com acentos e pontuação. ';
String paragrafos(int de, int ate) => [for (var i = de; i < ate; i++) '<p>${frase(i)}${frase(i + 1000)}${frase(i + 2000)}</p>'].join('\n');

String pagina(String corpo, {String cabeca = ''}) => '<?xml version="1.0" encoding="utf-8"?>\n'
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title/>$cabeca</head><body>$corpo</body></html>';

/// EPUB 3 pequeno, com capa, CSS e sumário em dois níveis.
Map<String, Object> arquivosPadrao() => {
      'mimetype': 'application/epub+zip',
      'META-INF/container.xml': '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/livro.opf"/></rootfiles></container>',
      'OEBPS/livro.opf': '''<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>O Livro de Teste</dc:title><dc:creator>Ana Souza</dc:creator></metadata>
<manifest><item id="n" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
<item id="c1" href="texto/cap%201.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="texto/cap2.xhtml" media-type="application/xhtml+xml"/>
<item id="c3" href="texto/cap3.xhtml" media-type="application/xhtml+xml"/><item id="img" href="img/capa.png" media-type="image/png" properties="cover-image"/></manifest>
<spine><itemref idref="c1"/><itemref idref="c2"/><itemref idref="c3"/></spine></package>''',
      'OEBPS/nav.xhtml': pagina('<nav epub:type="toc"><ol><li><a href="texto/cap%201.xhtml">Capítulo um</a></li><li><a href="texto/cap2.xhtml">Capítulo dois</a>'
          '<ol><li><a href="texto/cap2.xhtml#meio">O meio</a></li></ol></li><li><a href="texto/cap3.xhtml">Capítulo três</a></li></ol></nav>'),
      'OEBPS/estilo.css': '/* x */ @import url(a.css); .it, .calibre2 { font-style: italic } p.centro{text-align:center} .some{display:none}',
      'OEBPS/texto/cap 1.xhtml': pagina(
        '<h1>Capítulo um</h1><p>Texto   com\n <b>negrito</b> e <span class="it">itálico</span>.<sup>1</sup></p><p class="centro">No centro</p>'
        '<p class="some">Escondido</p><ul><li><p>Primeiro</p></li><li>Segundo</li></ul><p><img src="../img/capa.png" alt=""/></p>${paragrafos(0, 40)}',
        cabeca: '<link rel="stylesheet" href="../estilo.css"/>',
      ),
      'OEBPS/texto/cap2.xhtml': pagina('<h1>Capítulo dois</h1>${paragrafos(100, 120)}<h2 id="meio">O meio</h2>${paragrafos(120, 140)}'),
      'OEBPS/texto/cap3.xhtml': pagina('<h1>Capítulo três</h1>${paragrafos(200, 230)}'),
      'OEBPS/img/capa.png': png,
    };

Uint8List epub([Map<String, Object> mudar = const {}]) {
  final a = Archive();
  for (final e in {...arquivosPadrao(), ...mudar}.entries) {
    final v = e.value;
    a.addFile(ArchiveFile.bytes(e.key, v is String ? utf8.encode(v) : v as List<int>));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

/// PDF mínimo com [n] páginas, cada uma com seu número escrito.
Uint8List pdf(int n) {
  final b = StringBuffer('%PDF-1.4\n');
  final pos = <int>[];
  void obj(String s) {
    pos.add(b.length);
    b.write('${pos.length} 0 obj\n$s\nendobj\n');
  }

  obj('<< /Type /Catalog /Pages 2 0 R >>');
  obj('<< /Type /Pages /Count $n /Kids [${[for (var i = 0; i < n; i++) '${4 + i * 2} 0 R'].join(' ')}] >>');
  obj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (var i = 0; i < n; i++) {
    obj('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Contents ${5 + i * 2} 0 R /Resources << /Font << /F1 3 0 R >> >> >>');
    final t = 'BT /F1 60 Tf 60 300 Td (Pagina ${i + 1}) Tj ET';
    obj('<< /Length ${t.length} >>\nstream\n$t\nendstream');
  }
  final x = b.length;
  b.write('xref\n0 ${pos.length + 1}\n0000000000 65535 f \n');
  for (final p in pos) {
    b.write('${'$p'.padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer << /Size ${pos.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF');
  return Uint8List.fromList(latin1.encode(b.toString()));
}

Stream<List<int>> emPedacos(Uint8List b, [int tam = 1000]) async* {
  for (var i = 0; i < b.length; i += tam) {
    yield b.sublist(i, i + tam > b.length ? b.length : i + tam);
  }
}

/// Fontes de verdade nos testes de tela (a fonte padrão de teste desenha só quadrados).
Future<void> carregarFontes() async {
  final raiz = Platform.environment['FLUTTER_ROOT'] ?? '/opt/fl/flutter';
  final mat = '$raiz/bin/cache/artifacts/material_fonts';
  Future<void> fonte(String familia, List<String> arquivos) async {
    final l = FontLoader(familia);
    for (final a in arquivos) {
      final f = File(a);
      if (f.existsSync()) l.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await l.load();
  }

  final roboto = ['$mat/Roboto-Regular.ttf', '$mat/Roboto-Bold.ttf', '$mat/Roboto-Medium.ttf', '$mat/Roboto-Italic.ttf'];
  await fonte('Roboto', roboto);
  const dv = '/usr/share/fonts/truetype/liberation';
  final serif = ['$dv/LiberationSerif-Regular.ttf', '$dv/LiberationSerif-Bold.ttf', '$dv/LiberationSerif-Italic.ttf'];
  await fonte('serif', File(serif.first).existsSync() ? serif : roboto);
  await fonte('MaterialIcons', ['$mat/MaterialIcons-Regular.otf']);
}

/// Servidor de mentira com as mesmas regras do verdadeiro (worker/src/leitura.ts, no repositório Saúde).
class ApiFalsa extends Api {
  ApiFalsa() : super('http://teste');

  bool online = true;

  /// Recebe e grava, mas a resposta se perde no caminho.
  bool perderResposta = false;
  final pins = {'leo': '1234', 'fran': '5678'};
  final convites = <String, String>{};
  final tokens = <String, String>{'token-leo': 'leo', 'token-fran': 'fran'};
  final metas = {'leo': 30, 'fran': 30};
  final livros = <String, Map<String, Map<String, dynamic>>>{'leo': {}, 'fran': {}};
  final sessoes = <String, Map<String, Map<String, dynamic>>>{'leo': {}, 'fran': {}};
  final chamadas = <String>[];

  /// Inclusive as removidas, que ficam com 'removida'.
  final marcacoes = <String, Map<String, Map<String, dynamic>>>{'leo': {}, 'fran': {}};
  List<Map<String, dynamic>> ativas(String p) => [for (final m in marcacoes[p]!.values) if (m['removida'] != true) m];

  /// Enquanto existir, o servidor espera antes de responder.
  Completer<void>? demora;

  Map<String, dynamic> _login(String p) {
    final t = 'token-$p-${tokens.length}';
    tokens[t] = p;
    return {'token': t, 'pessoa': p, 'nome': p == 'leo' ? 'Leo' : 'Fran'};
  }

  @override
  Future<Map<String, dynamic>> enviar(String rota, Map<String, dynamic> corpo, {String? token}) async {
    chamadas.add(rota);
    if (!online) throw ErroApi('Não consegui falar com o servidor. Confira a internet e tente de novo.');
    final j = jsonDecode(jsonEncode(corpo)) as Map<String, dynamic>;
    await demora?.future;
    final r = _responder(rota, j, token);
    if (perderResposta) throw ErroApi('Não consegui falar com o servidor. Confira a internet e tente de novo.');
    return jsonDecode(jsonEncode(r)) as Map<String, dynamic>;
  }

  Map<String, dynamic> _responder(String rota, Map<String, dynamic> j, String? token) {
    final p = j['pessoa'] as String? ?? '';
    if (rota == 'entrar') return pins[p] == j['pin'] ? _login(p) : throw ErroApi('PIN errado. Restam 4 tentativas.', 401);
    if (rota == 'primeiro-acesso') {
      if (convites[p] != (j['codigo'] as String).toUpperCase()) throw ErroApi('Código inválido, vencido ou já usado.', 401);
      convites.remove(p);
      pins[p] = j['pin'] as String;
      tokens.removeWhere((_, d) => d == p);
      return _login(p);
    }
    final dono = tokens[token];
    if (dono == null) throw ErroApi('Este aparelho saiu da conta. Entre de novo com o PIN.', 401);
    if (rota == 'sair') {
      tokens.remove(token);
      return {'ok': true};
    }
    if (rota == 'trocar-pin') {
      if (pins[dono] != j['pin_atual']) throw ErroApi('PIN errado. Restam 4 tentativas.', 401);
      pins[dono] = j['pin_novo'] as String;
      return {'ok': true};
    }
    for (final l in (j['livros'] as List).cast<Map<String, dynamic>>()) {
      livros[dono]![l['id'] as String] = {...l, 'lido': livros[dono]![l['id']]?['lido'] ?? <dynamic>[]};
    }
    List<List<int>> trechos(Object? t) => [for (final x in t as List) (x as List).cast<int>()];
    for (final s in (j['sessoes'] as List).cast<Map<String, dynamic>>()) {
      final l = livros[dono]![s['livro_id']]!;
      final antes = trechos(l['lido']), depois = juntar([...antes, ...trechos(s['trechos'])]);
      final velha = sessoes[dono]![s['id']];
      final paginas = (tamanho(depois) - tamanho(antes)) / (l['tipo'] == 'epub' ? 1500 : 1);
      sessoes[dono]![s['id'] as String] = {
        ...s,
        'segundos': max(s['segundos'] as int, velha?['segundos'] as int? ?? 0),
        'paginas': paginas + (velha?['paginas'] as double? ?? 0),
      };
      l['lido'] = depois;
    }
    for (final id in j['marcacoes_removidas'] as List) {
      marcacoes[dono]![id]?['removida'] = true;
    }
    for (final m in (j['marcacoes'] as List).cast<Map<String, dynamic>>()) {
      final lugar = (m['livro_id'], m['inicio'], m['fim']);
      if (ativas(dono).any((x) => (x['livro_id'], x['inicio'], x['fim']) == lugar)) continue;
      marcacoes[dono]!.putIfAbsent(m['id'] as String, () => m);
    }
    metas[dono] = j['meta_min'] as int? ?? metas[dono]!;
    final dias = <String, Dia>{};
    for (final s in sessoes[dono]!.values) {
      dias.update((s['inicio'] as String).substring(0, 10), (d) => d + Dia(s['segundos'] as int, s['paginas'] as double),
          ifAbsent: () => Dia(s['segundos'] as int, s['paginas'] as double));
    }
    return {
      'meta_min': metas[dono],
      'dias': [for (final d in dias.entries) {'data': d.key, 'segundos': d.value.segundos, 'paginas': d.value.paginas}],
      'livros': livros[dono]!.values.toList(),
      'recusadas': <dynamic>[],
      'marcacoes': [for (final m in ativas(dono)) {for (final c in ['id', 'livro_id', 'inicio', 'fim']) c: m[c]}],
    };
  }
}
