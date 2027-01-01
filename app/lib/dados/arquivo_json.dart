import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Um JSON no aparelho. Grava em arquivo temporário e troca: se o celular desligar no meio, o anterior continua inteiro.
class ArquivoJson {
  ArquivoJson(this.arquivo, this.conteudo);

  final File arquivo;

  /// O que gravar, lido na hora de gravar.
  final Object? Function() conteudo;
  Future<void> _fila = Future.value();
  Timer? _espera;

  /// Passa o conteúdo para [carregar]. Arquivo corrompido vira uma cópia à parte e o app segue do zero.
  Future<void> ler(void Function(Map<String, dynamic>) carregar) async {
    if (!await arquivo.exists()) return;
    try {
      carregar(jsonDecode(await arquivo.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      await arquivo.copy('${arquivo.path}.corrompido');
    }
  }

  /// Salva logo depois da última mudança, sem gravar a cada toque.
  void salvarEmBreve() {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 600), salvar);
  }

  Future<void> salvar() {
    _espera?.cancel();
    final proximo = _fila.then((_) async {
      final tmp = File('${arquivo.path}.tmp');
      await tmp.writeAsString(jsonEncode(conteudo()), flush: true);
      await tmp.rename(arquivo.path);
    });
    _fila = proximo.catchError((_) {});
    return proximo;
  }
}
