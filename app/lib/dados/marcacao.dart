import 'dart:math';

import '../epub/modelo.dart';

/// PDF: posição = página x 100.000 + letra dentro da página, para caber num número só, como no EPUB.
const int letrasPorPaginaPdf = 100000;

/// Maior texto guardado numa marcação; o servidor corta no mesmo ponto.
const int maxTextoMarcacao = 20000;

/// Maior pedaço de contexto de cada lado, para frases sem fim.
const int _maxLado = 1000;

/// Palavra ou trecho marcado num livro.
class Marcacao {
  const Marcacao({required this.id, required this.livroId, required this.de, required this.ate, this.dados});
  final String id;
  final String livroId;

  /// Lugar no livro, [de, ate).
  final int de;
  final int ate;

  /// O que falta enviar. Depois que o servidor confirma, aqui só fica o lugar.
  final Map<String, dynamic>? dados;
  bool get pendente => dados != null;

  Map<String, dynamic> toJson() => dados ?? {'id': id, 'livro_id': livroId, 'inicio': de, 'fim': ate};

  static Marcacao fromJson(Map<String, dynamic> j) => Marcacao(
        id: j['id'] as String,
        livroId: j['livro_id'] as String,
        de: j['inicio'] as int,
        ate: j['fim'] as int,
        dados: j.containsKey('texto') ? j : null,
      );

  @override
  bool operator ==(Object other) => other is Marcacao && other.id == id && other.livroId == livroId && other.de == de && other.ate == ate;
  @override
  int get hashCode => Object.hash(id, livroId, de, ate);
}

/// Trecho escolhido, sem espaços sobrando nas pontas, com as frases em volta.
typedef Escolha = ({int de, int ate, String tipo, String texto, String contexto});

final _branco = RegExp(r'\s+');
final _letra = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Prepara o trecho [de, ate) para salvar. Null se só tem espaço.
/// [blocos] são os parágrafos em ordem; os vizinhos servem para achar a frase de antes e a de depois.
Escolha? prepararMarcacao(List<Bloco> blocos, int de, int ate) {
  final uteis = blocos.where((b) => b.texto.trim().isNotEmpty).toList();
  int? a, z;
  int? primeiro;
  var ultimo = 0;
  final partes = <String>[];
  for (final (n, b) in uteis.indexed) {
    var x = max(de, b.ini) - b.ini, y = min(ate, b.fim) - b.ini;
    while (x < y && b.texto[x].trim().isEmpty) {
      x++;
    }
    while (y > x && b.texto[y - 1].trim().isEmpty) {
      y--;
    }
    if (x >= y) continue;
    a ??= b.ini + x;
    primeiro ??= n;
    z = b.ini + y;
    ultimo = n;
    partes.add(b.texto.substring(x, y));
  }
  if (a == null || z == null || primeiro == null) return null;
  final texto = partes.join('\n');
  final palavras = texto.split(_branco).where((p) => p.contains(_letra)).length;
  final trecho = palavras > 3;

  final ba = uteis[primeiro], bz = uteis[ultimo];
  final antes = frases(ba.texto), depois = frases(bz.texto);
  final i = antes.indexWhere((f) => a! - ba.ini < f.$2), j = depois.indexWhere((f) => z! - bz.ini <= f.$2);
  var inicio = ba.texto.substring(antes[i].$1, a - ba.ini);
  var fim = bz.texto.substring(z - bz.ini, depois[j].$2);
  if (trecho) {
    bool corrido(Bloco b) => b.tipo != TipoBloco.titulo && b.tipo != TipoBloco.separador;
    if (i > 0) {
      inicio = ba.texto.substring(antes[i - 1].$1, a - ba.ini);
    } else if (primeiro > 0 && corrido(uteis[primeiro - 1])) {
      final t = uteis[primeiro - 1].texto;
      inicio = '${t.substring(frases(t).last.$1).trim()}\n$inicio';
    }
    if (j + 1 < depois.length) {
      fim = bz.texto.substring(z - bz.ini, depois[j + 1].$2);
    } else if (ultimo + 1 < uteis.length && corrido(uteis[ultimo + 1])) {
      final t = uteis[ultimo + 1].texto;
      fim = '$fim\n${t.substring(0, frases(t).first.$2).trim()}';
    }
  }
  if (inicio.length > _maxLado) inicio = '…${inicio.substring(inicio.length - _maxLado)}';
  if (fim.length > _maxLado) fim = '${fim.substring(0, _maxLado)}…';
  final contexto = trecho ? '${inicio.trimRight()} […] ${fim.trimLeft()}' : '$inicio$texto$fim';
  String limpar(String t) => t.replaceAll(RegExp(r'[^\S\n]+'), ' ').trim();
  final limpo = limpar(texto);
  return (
    de: a,
    ate: z,
    tipo: trecho ? 'trecho' : 'palavra',
    texto: limpo.length > maxTextoMarcacao ? limpo.substring(0, maxTextoMarcacao) : limpo,
    contexto: limpar(contexto),
  );
}

final _fimDeFrase = RegExp('[.!?…]+["\'”’»)\\]]*\\s+');
final _abertura = RegExp('[\\s"\'“‘«(\\[—–-]*');

/// Ponto depois destas não termina a frase.
const _abreviacoes = {
  'sr', 'sra', 'srta', 'srs', 'dr', 'dra', 'drs', 'prof', 'profa', 'eng', 'exmo', 'exma', 'd', 'st', 'mr', 'mrs', 'ms', 'jr', //
  'cap', 'vol', 'pág', 'pag', 'p', 'pp', 'ed', 'fig', 'art', 'n', 'nº', 'av', 'ex', 'cf', 'vs', 'séc', 'gen', 'cel',
};

/// Começo e fim de cada frase de um parágrafo. Cobrem o parágrafo inteiro.
List<(int, int)> frases(String t) {
  final r = <(int, int)>[];
  var ini = 0;
  for (final m in _fimDeFrase.allMatches(t)) {
    if (m.start == 0 || m.end >= t.length) continue;
    // "Sério? — perguntou ela": continua em minúscula, é a mesma frase.
    final k = _abertura.matchAsPrefix(t, m.end)!.end;
    if (k < t.length && t[k] != t[k].toUpperCase()) continue;
    if (t[m.start] == '.' && m.start + 1 < t.length && t[m.start + 1].trim().isEmpty) {
      var w = m.start;
      while (w > 0 && _letra.hasMatch(t[w - 1])) {
        w--;
      }
      final palavra = t.substring(w, m.start);
      // Abreviação ou inicial de nome ("J. K. Rowling").
      if (_abreviacoes.contains(palavra.toLowerCase()) || (palavra.length == 1 && palavra != palavra.toLowerCase())) continue;
    }
    r.add((ini, m.end));
    ini = m.end;
  }
  r.add((ini, t.length));
  return r;
}
