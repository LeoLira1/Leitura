import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';

import '../epub/modelo.dart' show caracteresPorPagina;
import 'arquivo_json.dart';
import 'marcacao.dart';

/// Trechos lidos, [de, ate): caracteres no EPUB, páginas no PDF.
typedef Trechos = List<List<int>>;

/// Ordena e junta trechos que se tocam, sem mexer nos originais.
Trechos juntar(Iterable<List<int>> trechos) {
  final r = <List<int>>[];
  for (final t in trechos.where((t) => t[1] > t[0]).toList()..sort((a, b) => a[0].compareTo(b[0]))) {
    if (r.isNotEmpty && t[0] <= r.last[1]) {
      if (t[1] > r.last[1]) r.last[1] = t[1];
    } else {
      r.add([t[0], t[1]]);
    }
  }
  return r;
}

int tamanho(Trechos t) => t.fold(0, (s, x) => s + x[1] - x[0]);

Trechos _trechos(Object? j) => [for (final t in j as List? ?? const []) [(t as List)[0] as int, t[1] as int]];

/// Hora de Brasília, igual à do servidor, não importa o fuso do celular.
DateTime brasilia(DateTime d) => d.toUtc().subtract(const Duration(hours: 3));
String dataDe(DateTime b) => b.toIso8601String().substring(0, 10);
String quandoDe(DateTime b) => b.toIso8601String().substring(0, 19).replaceFirst('T', ' ');
DateTime diaDe(String data) => DateTime.parse('${data}T00:00:00Z');

/// Id único criado no aparelho: reenviar não duplica.
String novoId() {
  final sorte = Random.secure();
  return [for (var i = 0; i < 16; i++) sorte.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

class Sessao {
  Sessao({required this.id, required this.livroId, required this.inicio, required this.posInicial})
      : fim = inicio,
        posFinal = posInicial;

  final String id;
  final String livroId;

  /// Hora de Brasília.
  final DateTime inicio;
  DateTime fim;
  Duration ativo = Duration.zero;
  final int posInicial;
  int posFinal;
  Trechos trechos = [];

  /// O que o servidor já confirmou.
  int segundosEnviados = 0;
  int trechosEnviados = 0;

  int get segundos => ativo.inSeconds;
  bool get pendente => segundos > segundosEnviados || tamanho(trechos) > trechosEnviados;

  Map<String, dynamic> paraServidor() => {
        'id': id,
        'livro_id': livroId,
        'inicio': quandoDe(inicio),
        'fim': quandoDe(fim),
        'segundos': segundos,
        'pos_inicial': posInicial,
        'pos_final': posFinal,
        'trechos': [for (final t in trechos) [...t]],
      };

  Map<String, dynamic> toJson() => {...paraServidor(), 'segundos_enviados': segundosEnviados, 'trechos_enviados': trechosEnviados};

  static Sessao fromJson(Map<String, dynamic> j) => Sessao(
        id: j['id'] as String,
        livroId: j['livro_id'] as String,
        inicio: DateTime.parse('${j['inicio']}Z'),
        posInicial: j['pos_inicial'] as int,
      )
        ..fim = DateTime.parse('${j['fim']}Z')
        ..ativo = Duration(seconds: j['segundos'] as int)
        ..posFinal = j['pos_final'] as int
        ..trechos = _trechos(j['trechos'])
        ..segundosEnviados = j['segundos_enviados'] as int? ?? 0
        ..trechosEnviados = j['trechos_enviados'] as int? ?? 0;
}

class Dia {
  const Dia(this.segundos, this.paginas);
  final int segundos;
  final double paginas;
  int get minutos => segundos ~/ 60;
  Dia operator +(Dia o) => Dia(segundos + o.segundos, paginas + o.paginas);
}

class Resumo {
  const Resumo({required this.hoje, required this.semana, required this.mes, required this.dias, required this.seguidos});
  final Dia hoje;
  final Dia semana;
  final Dia mes;

  /// Segunda a domingo da semana atual.
  final List<Dia> dias;
  final int seguidos;
}

/// Registro de leitura de uma pessoa neste aparelho: o que o servidor já sabe e o que falta enviar.
/// As contas juntam os dois, então a tela de progresso funciona sem internet.
class Registro extends ChangeNotifier {
  Registro._(Directory pasta, this.relogio) : _pasta = pasta;

  final Directory _pasta;

  /// Trocado nos testes.
  final DateTime Function() relogio;
  DateTime agora() => brasilia(relogio());

  static const metaPadrao = 30, metaMin = 5, metaMax = 600;

  int meta = metaPadrao;
  bool metaPendente = false;

  /// Pede para sincronizar sem esperar o livro fechar.
  void Function()? pedirEnvio;

  /// Ainda não confirmadas por inteiro pelo servidor.
  final sessoes = <Sessao>[];

  /// Sessão em andamento: fica na lista mesmo depois de enviada, porque ainda cresce.
  String? aberta;

  /// Dados de cada livro já aberto, como vão para o servidor. Ficam mesmo se o livro sair da estante.
  final livros = <String, Map<String, dynamic>>{};
  final _enviados = <String, String>{};

  /// Palavras e trechos marcados, de todos os livros. As pendentes ainda não chegaram ao servidor.
  var _marcacoes = <Marcacao>[];

  /// Ids removidos aqui que o servidor ainda não sabe.
  final _removidas = <String>[];

  var _diasServidor = <String, Dia>{};
  var _livrosServidor = <String, Map<String, dynamic>>{};
  DateTime? sincronizadoEm;

  late final _arquivo = ArquivoJson(File('${_pasta.path}/registro.json'), () => {
        'meta': meta,
        'meta_pendente': metaPendente,
        'sessoes': sessoes.map((s) => s.toJson()).toList(),
        'livros': livros,
        'enviados': _enviados,
        'marcacoes': [for (final m in _marcacoes) m.toJson()],
        'marcacoes_removidas': _removidas,
        'dias': {for (final d in _diasServidor.entries) d.key: [d.value.segundos, d.value.paginas]},
        'livros_servidor': _livrosServidor,
        'sincronizado_em': sincronizadoEm?.toIso8601String(),
      });

  static Future<Registro> abrir(Directory pasta, {DateTime Function()? relogio}) async {
    final r = Registro._(pasta, relogio ?? DateTime.now);
    await r._arquivo.ler((j) {
      r.meta = j['meta'] as int;
      r.metaPendente = j['meta_pendente'] as bool;
      r.sessoes.addAll((j['sessoes'] as List).map((s) => Sessao.fromJson(s as Map<String, dynamic>)));
      (j['livros'] as Map).forEach((k, v) => r.livros[k as String] = v as Map<String, dynamic>);
      r._enviados.addAll((j['enviados'] as Map).cast());
      // Não existem em registros de versões antigas.
      r._marcacoes = [for (final m in j['marcacoes'] as List? ?? const []) Marcacao.fromJson(m as Map<String, dynamic>)];
      r._removidas.addAll((j['marcacoes_removidas'] as List? ?? const []).cast());
      r._diasServidor = {for (final d in (j['dias'] as Map).entries) d.key as String: Dia((d.value as List)[0] as int, (d.value[1] as num).toDouble())};
      r._livrosServidor = {for (final l in (j['livros_servidor'] as Map).entries) l.key as String: l.value as Map<String, dynamic>};
      r.sincronizadoEm = DateTime.tryParse('${j['sincronizado_em']}');
    });
    return r;
  }

  void salvarEmBreve() => _arquivo.salvarEmBreve();
  Future<void> salvarAgora() => _arquivo.salvar();

  void guardar(Sessao s) {
    if (!sessoes.contains(s)) sessoes.add(s);
    notifyListeners();
  }

  void anotarLivro(Map<String, dynamic> dados) {
    livros[dados['id'] as String] = dados;
    salvarEmBreve();
    notifyListeners();
  }

  void definirMeta(int minutos) {
    meta = minutos.clamp(metaMin, metaMax);
    metaPendente = true;
    salvarEmBreve();
    notifyListeners();
  }

  // ── Marcações ────────────────────────────────────────────────────────────

  List<Marcacao> marcacoesDe(String livro) => [for (final m in _marcacoes) if (m.livroId == livro) m];

  /// Salva no aparelho e pede o envio. O mesmo lugar do livro não é salvo duas vezes.
  void marcar({required String livroId, required String livro, required String autor, required String capitulo, required int pagina, required Escolha escolha}) {
    final e = escolha;
    if (_marcacoes.any((m) => m.livroId == livroId && m.de == e.de && m.ate == e.ate)) return;
    String curto(String t) => t.length > 300 ? t.substring(0, 300) : t;
    _marcacoes.add(Marcacao.fromJson({
      'id': novoId(),
      'livro_id': livroId,
      'livro': livro.trim().isEmpty ? 'Sem título' : curto(livro),
      'autor': curto(autor),
      'capitulo': curto(capitulo),
      'pagina': pagina,
      'inicio': e.de,
      'fim': e.ate,
      'tipo': e.tipo,
      'texto': e.texto,
      'contexto': e.contexto,
      'criada_em': quandoDe(agora()),
    }));
    _marcacoesMudaram();
  }

  void desmarcar(Marcacao m) {
    _marcacoes.removeWhere((x) => x.id == m.id);
    // Mesmo sem confirmação, ela pode ter chegado ao servidor e a resposta se perdido.
    _removidas.add(m.id);
    _marcacoesMudaram();
  }

  void _marcacoesMudaram() {
    unawaited(salvarAgora());
    notifyListeners();
    pedirEnvio?.call();
  }

  Trechos _confirmado(String livro) => _trechos(_livrosServidor[livro]?['lido']);

  /// Tudo que já foi lido do livro, inclusive em outro aparelho.
  Trechos lidoDe(String livro) => juntar([
        ..._confirmado(livro),
        for (final s in sessoes)
          if (s.livroId == livro) ...s.trechos,
      ]);

  // ── Contas ───────────────────────────────────────────────────────────────

  Map<String, Dia> get porDia {
    final r = {..._diasServidor};
    final lidos = <String, Trechos>{};
    for (final s in sessoes.toList()..sort((a, b) => a.inicio.compareTo(b.inicio))) {
      final antes = lidos[s.livroId] ??= juntar(_confirmado(s.livroId));
      final depois = lidos[s.livroId] = juntar([...antes, ...s.trechos]);
      final epub = (livros[s.livroId] ?? _livrosServidor[s.livroId])?['tipo'] == 'epub';
      final novo = Dia(
        s.segundos > s.segundosEnviados ? s.segundos - s.segundosEnviados : 0,
        (tamanho(depois) - tamanho(antes)) / (epub ? caracteresPorPagina : 1),
      );
      r.update(dataDe(s.inicio), (d) => d + novo, ifAbsent: () => novo);
    }
    return r;
  }

  Resumo resumo() {
    final dias = porDia;
    final hoje = diaDe(dataDe(agora()));
    Dia de(DateTime d) => dias[dataDe(d)] ?? const Dia(0, 0);
    Dia somar(Iterable<Dia> l) => l.fold(const Dia(0, 0), (a, b) => a + b);
    final segunda = hoje.subtract(Duration(days: hoje.weekday - 1));
    final semana = [for (var i = 0; i < 7; i++) de(segunda.add(Duration(days: i)))];
    final mes = dataDe(hoje).substring(0, 7);

    // Dia com pelo menos 1 minuto conta. O de hoje só quebra a sequência amanhã.
    var d = de(hoje).segundos >= 60 ? hoje : hoje.subtract(const Duration(days: 1));
    var seguidos = 0;
    while (de(d).segundos >= 60) {
      seguidos++;
      d = d.subtract(const Duration(days: 1));
    }
    return Resumo(
      hoje: de(hoje),
      semana: somar(semana),
      mes: somar([for (final e in dias.entries) if (e.key.startsWith(mes)) e.value]),
      dias: semana,
      seguidos: seguidos,
    );
  }

  /// Livros terminados, do mais recente para o mais antigo: (título, data).
  List<(String, String)> get terminados => [
        for (final l in {..._livrosServidor, ...livros}.values)
          if (l['terminado_em'] != null) (l['titulo'] as String, l['terminado_em'] as String),
      ]..sort((a, b) => b.$2.compareTo(a.$2));

  // ── Envio ────────────────────────────────────────────────────────────────

  bool livroMudou(String id) => livros[id] != null && _enviados[id] != '${livros[id]}';
  bool get pendente => metaPendente || _removidas.isNotEmpty || _marcacoes.any((m) => m.pendente) || sessoes.any((s) => s.pendente) || livros.keys.any(livroMudou);

  /// Próximo pacote, com até [limite] sessões. Os livros delas vão junto.
  Map<String, dynamic> pacote({int limite = 100}) {
    final s = sessoes.where((s) => s.pendente).take(limite).toList();
    final ids = {...livros.keys.where(livroMudou).take(limite), ...s.map((s) => s.livroId)};
    return {
      'livros': [for (final id in ids) ?livros[id]],
      'sessoes': [for (final x in s) x.paraServidor()],
      'marcacoes': [for (final m in _marcacoes.where((m) => m.pendente).take(limite)) m.toJson()],
      'marcacoes_removidas': _removidas.take(limite).toList(),
      if (metaPendente) 'meta_min': meta,
    };
  }

  /// Guarda a resposta do servidor. O que mudou durante o envio continua pendente.
  void confirmar(Map<String, dynamic> enviado, Map<String, dynamic> r) {
    final dias = {for (final d in r['dias'] as List) d['data'] as String: Dia(d['segundos'] as int, (d['paginas'] as num).toDouble())};
    final doServidor = {for (final l in r['livros'] as List) l['id'] as String: l as Map<String, dynamic>};
    final metaServidor = r['meta_min'] as int;
    final marcadas = [for (final m in r['marcacoes'] as List) Marcacao.fromJson(m as Map<String, dynamic>)];
    _diasServidor = dias;
    _livrosServidor = doServidor;
    if (enviado['meta_min'] == null ? !metaPendente : enviado['meta_min'] == meta) {
      meta = metaServidor;
      metaPendente = false;
    }
    for (final l in enviado['livros'] as List) {
      _enviados[l['id'] as String] = '$l';
    }
    // Recusada pelo servidor (dado com defeito) também sai da fila: tentar de novo não adiantaria.
    for (final e in enviado['sessoes'] as List) {
      final s = sessoes.where((s) => s.id == e['id']).firstOrNull;
      s
        ?..segundosEnviados = e['segundos'] as int
        ..trechosEnviados = tamanho(_trechos(e['trechos']));
    }
    // Vale a lista do servidor (inclui outros aparelhos), menos o que foi removido e mais o que foi marcado aqui durante o envio.
    _removidas.removeWhere((enviado['marcacoes_removidas'] as List).contains);
    final foram = {for (final m in enviado['marcacoes'] as List) m['id']};
    final aqui = _marcacoes.where((m) => m.pendente && !foram.contains(m.id)).toList();
    final ids = {..._removidas, ...aqui.map((m) => m.id)};
    _marcacoes = [...marcadas.where((m) => !ids.contains(m.id)), ...aqui];
    sessoes.removeWhere((s) => !s.pendente && s.id != aberta);
    sincronizadoEm = relogio();
    salvarEmBreve();
    notifyListeners();
  }

  String? terminadoNoServidor(String id) => _livrosServidor[id]?['terminado_em'] as String?;
}
