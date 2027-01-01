import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'css.dart';
import 'imagem.dart';
import 'modelo.dart';

class DadosEpub {
  const DadosEpub({required this.titulo, required this.autor, required this.capa, required this.total});
  final String titulo;
  final String autor;

  /// Nome do arquivo da capa dentro da pasta do livro.
  final String? capa;
  final int total;
}

/// Converte o EPUB uma vez, ao importar: grava em [pasta] o índice, um arquivo por seção e as imagens.
/// Depois o leitor só carrega a seção que está na tela. Roda fora da interface (Isolate).
DadosEpub converterEpub(String arquivo, String pasta) {
  final entrada = InputFileStream(arquivo);
  try {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeStream(entrada);
    } catch (_) {
      throw ErroLivro('Este arquivo está danificado ou não é um EPUB.');
    }
    return _Conversor(zip, Directory(pasta)..createSync(recursive: true)).converter();
  } on XmlException {
    throw ErroLivro('Este EPUB está danificado.');
  } finally {
    entrada.closeSync();
  }
}

/// Junta um caminho relativo ao arquivo em que ele aparece ("../img/a.jpg" em "OEBPS/texto/c1.xhtml").
String resolverCaminho(String base, String rel) {
  var r = rel;
  try {
    r = Uri.decodeFull(rel);
  } catch (_) {}
  final partes = r.startsWith('/') ? <String>[] : (base.split('/')..removeLast());
  for (final p in r.split('/')) {
    if (p == '..') {
      if (partes.isNotEmpty) partes.removeLast();
    } else if (p.isNotEmpty && p != '.') {
      partes.add(p);
    }
  }
  return partes.join('/');
}

String decodificar(List<int> b) {
  if (b.length >= 2 && ((b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF))) {
    final le = b[0] == 0xFF;
    return String.fromCharCodes([for (var i = 2; i + 1 < b.length; i += 2) le ? b[i] | b[i + 1] << 8 : b[i] << 8 | b[i + 1]]);
  }
  final ini = latin1.decode(b.sublist(0, b.length < 200 ? b.length : 200));
  final cod = RegExp('encoding=["\']([^"\']+)', caseSensitive: false).firstMatch(ini)?[1]?.toLowerCase();
  if (cod != null && (cod.contains('8859-1') || cod.contains('1252'))) return latin1.decode(b);
  final t = utf8.decode(b, allowMalformed: true);
  return t.startsWith('\uFEFF') ? t.substring(1) : t;
}

class _Conversor {
  _Conversor(Archive zip, this.pasta) {
    for (final f in zip.files) {
      if (!f.isFile) continue;
      _arquivos[f.name] = f;
      _minusculas[f.name.toLowerCase()] = f;
    }
  }

  final Directory pasta;
  final _arquivos = <String, ArchiveFile>{};
  final _minusculas = <String, ArchiveFile>{};
  final _imagens = <String, ({String nome, int w, int h})?>{};
  final _folhas = <String, String>{};

  /// Posição de cada arquivo e de cada "arquivo#id", para os links do sumário.
  final _posicoes = <String, int>{};
  final _blocos = <List<Bloco>>[];
  int _pos = 0;

  Uint8List? _ler(String caminho) => (_arquivos[caminho] ?? _minusculas[caminho.toLowerCase()])?.readBytes();

  static Iterable<XmlElement> _todos(XmlNode n, String nome) => n.descendants.whereType<XmlElement>().where((e) => e.name.local == nome);

  DadosEpub converter() {
    _conferirProtecao();
    final container = _ler('META-INF/container.xml');
    String? opfCaminho;
    if (container != null) {
      opfCaminho = _todos(XmlDocument.parse(decodificar(container)), 'rootfile').firstOrNull?.getAttribute('full-path');
    }
    opfCaminho ??= _arquivos.keys.where((k) => k.toLowerCase().endsWith('.opf')).firstOrNull;
    final opfBytes = opfCaminho == null ? null : _ler(opfCaminho);
    if (opfBytes == null) throw ErroLivro('Este arquivo não é um EPUB válido.');
    final opf = XmlDocument.parse(decodificar(opfBytes));

    String texto(String nome) => _todos(opf, nome).map((e) => e.innerText.replaceAll(RegExp(r'\s+'), ' ').trim()).where((t) => t.isNotEmpty).join(', ');
    final titulos = _todos(opf, 'title').map((e) => e.innerText.replaceAll(RegExp(r'\s+'), ' ').trim()).where((t) => t.isNotEmpty);

    final itens = <String, XmlElement>{};
    for (final e in _todos(opf, 'item')) {
      final id = e.getAttribute('id');
      if (id != null) itens[id] = e;
    }
    String caminhoDe(XmlElement item) => resolverCaminho(opfCaminho!, item.getAttribute('href') ?? '');

    for (final ref in _todos(opf, 'itemref')) {
      final item = itens[ref.getAttribute('idref')];
      if (item == null) continue;
      final caminho = caminhoDe(item);
      final bytes = _ler(caminho);
      _posicoes.putIfAbsent(caminho, () => _pos);
      if (bytes == null) continue;
      if ((item.getAttribute('media-type') ?? '').startsWith('image/')) {
        final img = _imagem(caminho);
        if (img != null) _blocos.add([Bloco(tipo: TipoBloco.imagem, ini: _pos++, imagem: img.nome, largura: img.w, altura: img.h)]);
        continue;
      }
      _capitulo(caminho, decodificar(bytes));
    }
    if (_pos == 0) throw ErroLivro('Não encontrei texto neste EPUB.');

    final secoes = <Secao>[];
    for (final blocos in _blocos) {
      for (final parte in _dividir(blocos)) {
        final s = Secao(parte.first.ini, parte.last.fim - parte.first.ini);
        File('${pasta.path}/s${secoes.length}.json').writeAsStringSync(jsonEncode(parte.map((b) => b.toJson()).toList()));
        secoes.add(s);
      }
    }
    final sumario = _sumario(opf, itens, caminhoDe);
    final capa = _capa(opf, itens, caminhoDe);
    File('${pasta.path}/indice.json').writeAsStringSync(jsonEncode(IndiceEpub(total: _pos, secoes: secoes, sumario: sumario).toJson()));
    return DadosEpub(titulo: titulos.firstOrNull ?? '', autor: texto('creator'), capa: capa, total: _pos);
  }

  /// Livro de loja (DRM) tem o conteúdo cifrado. Fonte embaralhada é comum e não impede a leitura.
  void _conferirProtecao() {
    final enc = _ler('META-INF/encryption.xml');
    if (enc == null) return;
    final doc = XmlDocument.parse(decodificar(enc));
    final cifrado = _todos(doc, 'EncryptedData').any((d) {
      final a = _todos(d, 'EncryptionMethod').firstOrNull?.getAttribute('Algorithm') ?? '';
      return a != 'http://www.idpf.org/2008/embedding' && a != 'http://ns.adobe.com/pdf/enc#RC';
    });
    if (cifrado) throw ErroLivro('Este livro tem proteção da loja (DRM) e não abre em outros leitores.');
  }

  ({String nome, int w, int h})? _imagem(String caminho) => _imagens.putIfAbsent(caminho, () {
        final b = _ler(caminho);
        final m = b == null ? null : medirImagem(b);
        if (m == null) return null;
        final nome = 'i${_imagens.length}.${m.ext}';
        File('${pasta.path}/$nome').writeAsBytesSync(b!);
        return (nome: nome, w: m.largura, h: m.altura);
      });

  static final _fechadas = RegExp(r'<(?!(?:area|base|br|col|embed|hr|img|image|input|link|meta|source|track|wbr)\b)([A-Za-z][\w:-]*)((?:\s+[^<>]*?)?)\s*/>');

  dom.Document _html(String fonte) =>
      // "<title/>" é válido em XHTML, mas em HTML engoliria o resto da página.
      html.parse(fonte.replaceFirst(RegExp(r'^\s*<\?xml[^>]*\?>'), '').replaceAllMapped(_fechadas, (m) => '<${m[1]}${m[2]}></${m[1]}>'));

  void _capitulo(String caminho, String fonte) {
    final doc = _html(fonte);
    final css = FolhaCss();
    for (final l in doc.querySelectorAll('link[href], style')) {
      if (l.localName == 'style') {
        css.adicionar(l.text);
      } else if ('${l.attributes['rel']}'.contains('stylesheet')) {
        final c = resolverCaminho(caminho, l.attributes['href']!);
        css.adicionar(_folhas.putIfAbsent(c, () {
          final b = _ler(c);
          return b == null ? '' : decodificar(b);
        }));
      }
    }
    final corpo = doc.body;
    if (corpo == null) return;
    final c = _Montador(css, _pos, (src) => _imagem(resolverCaminho(caminho, src)), (id, p) => _posicoes.putIfAbsent('$caminho#$id', () => p));
    c.percorrer(corpo, const _Contexto());
    c.fechar();
    if (c.blocos.isNotEmpty) _blocos.add(c.blocos);
    _pos = c.pos;
  }

  /// Capítulo enorme (às vezes o livro inteiro num arquivo só) vira pedaços, para abrir rápido.
  static Iterable<List<Bloco>> _dividir(List<Bloco> blocos) sync* {
    const alvo = 40000;
    if (blocos.last.fim - blocos.first.ini <= alvo * 3 ~/ 2) {
      yield blocos;
      return;
    }
    var parte = <Bloco>[];
    for (final b in blocos) {
      final tam = parte.isEmpty ? 0 : parte.last.fim - parte.first.ini;
      if (tam >= alvo || (b.tipo == TipoBloco.titulo && tam >= alvo ~/ 3 && parte.last.tipo != TipoBloco.titulo)) {
        yield parte;
        parte = [];
      }
      parte.add(b);
    }
    if (parte.isNotEmpty) yield parte;
  }

  int? _posicaoDe(String base, String? href) {
    if (href == null || href.isEmpty) return null;
    final i = href.indexOf('#');
    final arq = i == 0 ? base : resolverCaminho(base, i < 0 ? href : href.substring(0, i));
    var frag = i < 0 ? '' : href.substring(i + 1);
    try {
      frag = Uri.decodeComponent(frag);
    } catch (_) {}
    return _posicoes['$arq#$frag'] ?? _posicoes[arq];
  }

  List<ItemSumario> _sumario(XmlDocument opf, Map<String, XmlElement> itens, String Function(XmlElement) caminhoDe) {
    var r = <ItemSumario>[];
    void add(String titulo, int nivel, int? pos) {
      final t = titulo.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty && pos != null) r.add(ItemSumario(t, nivel, pos.clamp(0, _pos - 1)));
    }

    try {
      final nav = itens.values.where((e) => (e.getAttribute('properties') ?? '').split(' ').contains('nav')).firstOrNull;
      final bytes = nav == null ? null : _ler(caminhoDe(nav));
      if (bytes != null) {
        final base = caminhoDe(nav!);
        final doc = _html(decodificar(bytes));
        final navs = doc.querySelectorAll('nav');
        final toc = navs.where((n) => '${n.attributes['epub:type']}'.contains('toc')).firstOrNull ?? navs.firstOrNull;
        void lista(dom.Element ol, int nivel) {
          for (final li in ol.children.where((e) => e.localName == 'li')) {
            final a = li.children.where((e) => e.localName == 'a' || e.localName == 'span').firstOrNull;
            if (a != null) add(a.text, nivel, _posicaoDe(base, a.attributes['href']));
            for (final sub in li.children.where((e) => e.localName == 'ol')) {
              lista(sub, nivel + 1);
            }
          }
        }

        final ol = toc?.querySelector('ol');
        if (ol != null) lista(ol, 0);
      }
    } catch (_) {
      r = [];
    }
    if (r.isEmpty) {
      try {
        final id = _todos(opf, 'spine').firstOrNull?.getAttribute('toc');
        final ncx = itens[id] ?? itens.values.where((e) => e.getAttribute('media-type') == 'application/x-dtbncx+xml').firstOrNull;
        final bytes = ncx == null ? null : _ler(caminhoDe(ncx));
        if (bytes != null) {
          final base = caminhoDe(ncx!);
          void pontos(XmlElement pai, int nivel) {
            for (final p in pai.childElements.where((e) => e.name.local == 'navPoint')) {
              final rotulo = p.childElements.where((e) => e.name.local == 'navLabel').firstOrNull?.innerText ?? '';
              final src = p.childElements.where((e) => e.name.local == 'content').firstOrNull?.getAttribute('src');
              add(rotulo, nivel, _posicaoDe(base, src));
              pontos(p, nivel + 1);
            }
          }

          final mapa = _todos(XmlDocument.parse(decodificar(bytes)), 'navMap').firstOrNull;
          if (mapa != null) pontos(mapa, 0);
        }
      } catch (_) {
        r = [];
      }
    }
    if (r.isNotEmpty) return r;
    // Livro sem sumário: usa os títulos; sem títulos, uma entrada por capítulo.
    for (final b in _blocos.expand((b) => b)) {
      if (b.tipo == TipoBloco.titulo) add(b.texto, b.nivel > 2 ? 1 : 0, b.ini);
    }
    if (r.isEmpty) {
      for (var i = 0; i < _blocos.length; i++) {
        add('Parte ${i + 1}', 0, _blocos[i].first.ini);
      }
    }
    return r;
  }

  String? _capa(XmlDocument opf, Map<String, XmlElement> itens, String Function(XmlElement) caminhoDe) {
    final porPropriedade = itens.values.where((e) => (e.getAttribute('properties') ?? '').split(' ').contains('cover-image')).firstOrNull;
    final meta = _todos(opf, 'meta').where((e) => e.getAttribute('name') == 'cover').firstOrNull?.getAttribute('content');
    for (final item in [porPropriedade, itens[meta]]) {
      final img = item == null ? null : _imagem(caminhoDe(item));
      if (img != null) return img.nome;
    }
    // Sem capa declarada: a primeira imagem, se vier logo no começo.
    return _blocos.expand((b) => b).takeWhile((b) => b.ini < 3000).where((b) => b.tipo == TipoBloco.imagem && b.altura >= 300).firstOrNull?.imagem;
  }
}

class _Contexto {
  const _Contexto({
    this.estilo = 0,
    this.tipo = TipoBloco.paragrafo,
    this.nivel = 0,
    this.alinhamento = Alinhamento.normal,
    this.escala = 1,
  });
  final int estilo;
  final TipoBloco tipo;
  final int nivel;
  final Alinhamento alinhamento;
  final double escala;
}

class _Montador {
  _Montador(this.css, this.pos, this.imagem, this.marcarId);

  final FolhaCss css;
  final ({String nome, int w, int h})? Function(String src) imagem;
  final void Function(String id, int pos) marcarId;
  final blocos = <Bloco>[];
  int pos;

  final _texto = StringBuffer();
  final _trechos = <Trecho>[];
  _Contexto _ctx = const _Contexto();
  bool _espaco = true; // o texto do bloco está vazio ou termina em espaço
  String _marcador = ''; // "• " ou "1. ", escrito junto com o primeiro texto do item

  static const _deBloco = {
    'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'ul', 'ol', 'dl', 'dt', 'dd', 'blockquote', 'pre', 'section', 'article', //
    'aside', 'header', 'footer', 'main', 'nav', 'figure', 'figcaption', 'table', 'tr', 'caption', 'address', 'center', 'hgroup',
  };
  static const _ignorar = {'script', 'style', 'head', 'title', 'template', 'rt', 'rp', 'audio', 'video', 'math', 'object', 'iframe'};

  void _escrever(String t, _Contexto c) {
    if (t.isEmpty) return;
    final estilo = c.estilo;
    if (_texto.isEmpty) {
      _ctx = c;
      _texto.write(_marcador);
      _marcador = '';
    }
    final ini = _texto.length;
    _texto.write(t);
    if (estilo == 0) return;
    final u = _trechos.lastOrNull;
    if (u != null && u.fim == ini && u.estilo == estilo) {
      _trechos.last = Trecho(u.ini, _texto.length, estilo);
    } else {
      _trechos.add(Trecho(ini, _texto.length, estilo));
    }
  }

  void _textoNo(String t, _Contexto c) {
    if (c.tipo == TipoBloco.pre) {
      _escrever(t, c);
      return;
    }
    // Junta espaços e quebras de linha do arquivo; o espaço que não quebra (U+00A0) fica.
    var s = t.replaceAll(RegExp(r'[ \t\r\n\f]+'), ' ').replaceAll('\u00AD', '');
    if (_espaco && s.startsWith(' ')) s = s.substring(1);
    if (s.isEmpty) return;
    _escrever(s, c);
    _espaco = s.endsWith(' ');
  }

  void fechar() {
    final bruto = _texto.toString();
    final t = bruto.trimRight();
    if (t.replaceAll('\u00A0', '').trim().isNotEmpty) {
      blocos.add(Bloco(
        tipo: _ctx.tipo,
        ini: pos,
        texto: t,
        trechos: [for (final s in _trechos) if (s.ini < t.length) Trecho(s.ini, s.fim > t.length ? t.length : s.fim, s.estilo)],
        alinhamento: _ctx.alinhamento,
        nivel: _ctx.nivel,
        escala: _ctx.escala,
      ));
      pos += t.length;
    }
    _texto.clear();
    _trechos.clear();
    _espaco = true;
  }

  void percorrer(dom.Node no, _Contexto c) {
    if (no is dom.Text) {
      _textoNo(no.data, c);
      return;
    }
    if (no is! dom.Element) return;
    final tag = no.localName ?? '';
    if (_ignorar.contains(tag)) return;
    final e = css.estilo(tag, no.classes, no.attributes['style']);
    if (e.oculto == true) return;

    final bloco = _deBloco.contains(tag);
    if (bloco) fechar();
    for (final id in [no.id, if (tag == 'a') no.attributes['name'] ?? '']) {
      if (id.isNotEmpty) marcarId(id, pos + _texto.length);
    }

    switch (tag) {
      case 'br':
        if (_texto.isNotEmpty) _escrever('\n', c);
        _espaco = true;
        return;
      case 'hr':
        fechar();
        blocos.add(Bloco(tipo: TipoBloco.separador, ini: pos, texto: '* * *', alinhamento: Alinhamento.centro));
        pos += 5;
        return;
      case 'img' || 'image':
        final src = no.attributes['src'] ?? no.attributes['href'] ?? no.attributes.entries.where((a) => '${a.key}'.endsWith('href')).firstOrNull?.value;
        final img = src == null || src.startsWith('data:') ? null : imagem(src);
        if (img == null) {
          _textoNo(no.attributes['alt'] ?? '', c);
          return;
        }
        fechar();
        blocos.add(Bloco(tipo: TipoBloco.imagem, ini: pos, imagem: img.nome, largura: img.w, altura: img.h));
        pos++;
        return;
      case 'td' || 'th':
        if (_texto.isNotEmpty) {
          _escrever(_espaco ? '· ' : ' · ', c);
          _espaco = true;
        }
    }

    var estilo = c.estilo;
    void marca(int bit, bool? v) {
      if (v == true) estilo |= bit;
      if (v == false) estilo &= ~bit;
    }

    final titulo = tag.length == 2 && tag[0] == 'h' ? int.tryParse(tag[1]) : null;
    if (const {'b', 'strong', 'th', 'dt'}.contains(tag)) estilo |= Trecho.negrito;
    if (const {'i', 'em', 'cite', 'dfn', 'var'}.contains(tag)) estilo |= Trecho.italico;
    if (tag == 'sup' || tag == 'sub') estilo |= Trecho.pequeno;
    // O título já é negrito; "font-weight: normal" da página inteira não deve apagar <b>.
    if (tag != 'body') {
      marca(Trecho.negrito, e.negrito);
      marca(Trecho.italico, e.italico);
    }

    var tipo = c.tipo;
    var nivel = c.nivel;
    var escala = c.escala;
    if (titulo != null) {
      tipo = TipoBloco.titulo;
      nivel = titulo;
    } else if (tag == 'blockquote') {
      tipo = TipoBloco.citacao;
      nivel = c.tipo == TipoBloco.citacao ? c.nivel + 1 : 1;
    } else if (tag == 'pre') {
      tipo = TipoBloco.pre;
    } else if (tag == 'li' || tag == 'dd') {
      tipo = TipoBloco.item;
      nivel = c.tipo == TipoBloco.item ? c.nivel + 1 : 1;
    }
    if (bloco && titulo == null && e.escala != null) escala = (escala * e.escala!).clamp(0.8, 1.8);
    final alinhamento = switch (bloco || tag == 'body' ? e.alinhamento : null) {
      'center' => Alinhamento.centro,
      'right' || 'end' => Alinhamento.direita,
      'left' || 'justify' || 'start' => Alinhamento.normal,
      _ => tag == 'center' ? Alinhamento.centro : c.alinhamento,
    };
    final novo = _Contexto(estilo: estilo, tipo: tipo, nivel: nivel, alinhamento: alinhamento, escala: escala);

    if (tag == 'li') {
      final pai = no.parent;
      _marcador = '• ';
      if (pai?.localName == 'ol') {
        final n = (int.tryParse(pai!.attributes['start'] ?? '') ?? 1) + pai.children.where((x) => x.localName == 'li').toList().indexOf(no);
        _marcador = '$n. ';
      }
    }
    for (final f in no.nodes) {
      percorrer(f, novo);
    }
    if (bloco) fechar();
    if (tag == 'li') _marcador = '';
  }
}
