/// Conteúdo de um EPUB já convertido: blocos simples de texto e imagem.
///
/// Toda posição é um número de caracteres contado do começo do livro. Ela não depende da letra,
/// do espaçamento nem do tamanho da tela, por isso serve para reabrir no ponto certo e para contar páginas.
library;

/// 1 página de EPUB = 1.500 caracteres, em qualquer tamanho de letra.
const int caracteresPorPagina = 1500;

class ErroLivro implements Exception {
  ErroLivro(this.mensagem);
  final String mensagem;
  @override
  String toString() => mensagem;
}

enum TipoBloco { paragrafo, titulo, citacao, item, pre, separador, imagem }

enum Alinhamento { normal, centro, direita }

/// Trecho com formatação dentro do texto de um bloco.
class Trecho {
  const Trecho(this.ini, this.fim, this.estilo);
  final int ini;
  final int fim;
  final int estilo;

  static const negrito = 1;
  static const italico = 2;
  static const pequeno = 4; // sobrescrito/subscrito

  List<int> toJson() => [ini, fim, estilo];
  static Trecho fromJson(List<dynamic> j) => Trecho(j[0] as int, j[1] as int, j[2] as int);
}

class Bloco {
  const Bloco({
    required this.tipo,
    required this.ini,
    this.texto = '',
    this.trechos = const [],
    this.alinhamento = Alinhamento.normal,
    this.nivel = 0,
    this.escala = 1,
    this.imagem,
    this.largura = 0,
    this.altura = 0,
  });

  final TipoBloco tipo;

  /// Posição do primeiro caractere no livro.
  final int ini;
  final String texto;
  final List<Trecho> trechos;
  final Alinhamento alinhamento;

  /// Título: 1 a 6. Item e citação: recuo.
  final int nivel;
  final double escala;
  final String? imagem;
  final int largura;
  final int altura;

  /// Uma imagem vale 1 caractere, para também ter posição própria.
  int get tamanho => tipo == TipoBloco.imagem ? 1 : texto.length;
  int get fim => ini + tamanho;

  Map<String, dynamic> toJson() => {
        't': tipo.index,
        'o': ini,
        if (texto.isNotEmpty) 'x': texto,
        if (trechos.isNotEmpty) 's': trechos.map((t) => t.toJson()).toList(),
        if (alinhamento != Alinhamento.normal) 'a': alinhamento.index,
        if (nivel != 0) 'n': nivel,
        if (escala != 1) 'e': escala,
        if (imagem != null) ...{'i': imagem, 'w': largura, 'h': altura},
      };

  static Bloco fromJson(Map<String, dynamic> j) => Bloco(
        tipo: TipoBloco.values[j['t'] as int],
        ini: j['o'] as int,
        texto: j['x'] as String? ?? '',
        trechos: ((j['s'] as List?) ?? const []).map((e) => Trecho.fromJson(e as List)).toList(),
        alinhamento: Alinhamento.values[j['a'] as int? ?? 0],
        nivel: j['n'] as int? ?? 0,
        escala: (j['e'] as num?)?.toDouble() ?? 1,
        imagem: j['i'] as String?,
        largura: j['w'] as int? ?? 0,
        altura: j['h'] as int? ?? 0,
      );
}

/// Parte do livro carregada de uma vez (um capítulo, ou pedaço de um capítulo muito grande).
class Secao {
  const Secao(this.ini, this.tamanho);
  final int ini;
  final int tamanho;
  int get fim => ini + tamanho;
}

class ItemSumario {
  const ItemSumario(this.titulo, this.nivel, this.pos);
  final String titulo;
  final int nivel;
  final int pos;
}

class IndiceEpub {
  const IndiceEpub({required this.total, required this.secoes, required this.sumario});

  /// Muda quando a conversão muda: o livro é convertido de novo ao abrir.
  static const versaoAtual = 1;

  final int total;
  final List<Secao> secoes;
  final List<ItemSumario> sumario;

  int secaoDe(int pos) {
    var a = 0, b = secoes.length - 1;
    while (a < b) {
      final m = (a + b + 1) >> 1;
      if (secoes[m].ini <= pos) {
        a = m;
      } else {
        b = m - 1;
      }
    }
    return a;
  }

  /// Item do sumário em que a posição está (-1 = antes do primeiro).
  int itemAtual(int pos) {
    var r = -1;
    for (var i = 0; i < sumario.length; i++) {
      if (sumario[i].pos <= pos && (r < 0 || sumario[i].pos >= sumario[r].pos)) r = i;
    }
    return r;
  }

  Map<String, dynamic> toJson() => {
        'versao': versaoAtual,
        'total': total,
        'secoes': secoes.map((s) => [s.ini, s.tamanho]).toList(),
        'sumario': sumario.map((s) => [s.titulo, s.nivel, s.pos]).toList(),
      };

  static IndiceEpub? fromJson(Map<String, dynamic> j) {
    if (j['versao'] != versaoAtual) return null;
    return IndiceEpub(
      total: j['total'] as int,
      secoes: (j['secoes'] as List).map((e) => Secao((e as List)[0] as int, e[1] as int)).toList(),
      sumario: (j['sumario'] as List).map((e) => ItemSumario((e as List)[0] as String, e[1] as int, e[2] as int)).toList(),
    );
  }
}
