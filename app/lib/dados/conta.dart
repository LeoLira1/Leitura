import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'arquivo_json.dart';

class ErroApi implements Exception {
  ErroApi(this.mensagem, [this.status = 0]);
  final String mensagem;

  /// 0 = não chegou ao servidor.
  final int status;
  @override
  String toString() => mensagem;
}

/// Conversa com o servidor. Nenhuma senha vai dentro do app: cada aparelho recebe o próprio acesso depois do PIN.
class Api {
  const Api([this.base = 'https://saude.dividendos03.workers.dev/leitura']);
  final String base;

  Future<Map<String, dynamic>> enviar(String rota, Map<String, dynamic> corpo, {String? token}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      return await _enviar(c, rota, corpo, token).timeout(const Duration(seconds: 40));
    } on ErroApi {
      rethrow;
    } catch (_) {
      throw ErroApi('Não consegui falar com o servidor. Confira a internet e tente de novo.');
    } finally {
      c.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _enviar(HttpClient c, String rota, Map<String, dynamic> corpo, String? token) async {
    final r = await c.postUrl(Uri.parse('$base/$rota'));
    r.followRedirects = false;
    r.headers.contentType = ContentType.json;
    if (token != null) r.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    r.add(utf8.encode(jsonEncode(corpo)));
    final resposta = await r.close();
    // Wi-Fi que pede login responde outra coisa no lugar do servidor: sem JSON, conta como "sem internet".
    final j = jsonDecode(await resposta.transform(utf8.decoder).join()) as Map<String, dynamic>;
    if (resposta.statusCode != 200) throw ErroApi(j['erro'] as String, resposta.statusCode);
    return j;
  }
}

/// Quem está usando o aparelho. Fica logado até sair.
class Conta extends ChangeNotifier {
  Conta._(this.raiz, this.api);

  final Directory raiz;
  final Api api;
  String? pessoa;
  String nome = '';
  String? token;

  /// Explicação para a tela de entrada, quando o acesso caiu sozinho.
  String? aviso;

  late final _arquivo = ArquivoJson(File('${raiz.path}/conta.json'), () => {'pessoa': pessoa, 'nome': nome, 'token': token});

  static Future<Conta> abrir(Directory raiz, {Api api = const Api()}) async {
    final c = Conta._(raiz, api);
    await c._arquivo.ler((j) {
      final p = j['pessoa'] as String?, t = j['token'] as String?, n = j['nome'] as String?;
      if (p == null || t == null) return;
      c
        ..pessoa = p
        ..token = t
        ..nome = n ?? p;
    });
    return c;
  }

  Directory pastaDe(String pessoa) => Directory('${raiz.path}/pessoas/$pessoa');

  Future<void> entrar(String pessoa, String pin) async => _entrou(await api.enviar('entrar', {'pessoa': pessoa, 'pin': pin}));

  Future<void> primeiroAcesso(String pessoa, String codigo, String pin) async =>
      _entrou(await api.enviar('primeiro-acesso', {'pessoa': pessoa, 'codigo': codigo, 'pin': pin}));

  Future<void> _entrou(Map<String, dynamic> r) async {
    final p = r['pessoa'] as String;
    await _adotarLivros(pastaDe(p));
    pessoa = p;
    nome = r['nome'] as String;
    token = r['token'] as String;
    aviso = null;
    await _arquivo.salvar();
    notifyListeners();
  }

  /// Livros importados antes de existir login ficam com a primeira pessoa que entrar.
  Future<void> _adotarLivros(Directory destino) async {
    await destino.create(recursive: true);
    for (final n in ['livros', 'estante.json']) {
      final velho = '${raiz.path}/$n', novo = '${destino.path}/$n';
      if (await FileSystemEntity.type(velho) == FileSystemEntityType.notFound) continue;
      if (await FileSystemEntity.type(novo) != FileSystemEntityType.notFound) continue;
      await (n == 'livros' ? Directory(velho).rename(novo) : File(velho).rename(novo));
    }
  }

  Future<void> trocarPin(String atual, String novo) => api.enviar('trocar-pin', {'pin_atual': atual, 'pin_novo': novo}, token: token);

  /// Sai neste aparelho, mesmo sem internet. Livros e registros da pessoa continuam guardados aqui.
  Future<void> sair({String? porque}) async {
    final t = token;
    pessoa = token = null;
    aviso = porque;
    if (t != null && porque == null) unawaited(api.enviar('sair', const {}, token: t).then((_) {}, onError: (_) {}));
    await _arquivo.salvar();
    notifyListeners();
  }
}
