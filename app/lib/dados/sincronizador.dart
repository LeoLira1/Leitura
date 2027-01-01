import 'dart:async';

import 'conta.dart';
import 'estante.dart';

/// Envia o que falta e busca o que veio de outros aparelhos. Sem internet, fica para a próxima.
class Sincronizador {
  Sincronizador(this.conta, this.estante) : _token = conta.token! {
    estante.registro.pedirEnvio = () => unawaited(sincronizar());
  }

  final Conta conta;
  final Estante estante;
  final String _token;
  Future<bool>? _emCurso;
  bool _deNovo = false;

  /// true quando tudo foi enviado.
  Future<bool> sincronizar() {
    _deNovo = _emCurso != null;
    return _emCurso ??= _rodar().whenComplete(() => _emCurso = null);
  }

  Future<bool> _rodar() async {
    final r = estante.registro;
    try {
      // Cada volta esvazia uma parte da fila; o limite evita insistir para sempre.
      for (var i = 0; i < 50; i++) {
        _deNovo = false;
        final pacote = r.pacote();
        r.confirmar(pacote, await conta.api.enviar('sincronizar', pacote, token: _token));
        _receberTerminados();
        if (!_deNovo && !r.pendente) return true;
      }
    } on ErroApi catch (e) {
      if (e.status == 401 && conta.token == _token) await conta.sair(porque: e.mensagem);
    } catch (_) {
      // Resposta inesperada: nada foi marcado como enviado.
    }
    return false;
  }

  void _receberTerminados() {
    for (final l in estante.livros) {
      final t = estante.registro.terminadoNoServidor(l.id);
      if (t == null || l.terminadoEm != null || estante.registro.livroMudou(l.id)) continue;
      // Hora de Brasília -> hora do aparelho.
      l.terminadoEm = DateTime.parse('${t}Z').add(const Duration(hours: 3)).toLocal();
      estante
        ..salvarEmBreve()
        ..mudou();
    }
  }
}
